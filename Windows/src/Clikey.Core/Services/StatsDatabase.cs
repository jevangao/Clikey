using System.Globalization;
using System.Text;
using System.Text.Json;
using Clikey.Core.Models;
using Microsoft.Data.Sqlite;

namespace Clikey.Core.Services;

/// <summary>
/// 本地 SQLite 聚合存储（Schema v2 与 macOS 版 clikey.sqlite 100% 幂等互通）。
/// - 本机写入 device_key_stats / device_mouse_distance，并同步维护兼容汇总表 key_stats / mouse_distance。
/// - 外部 SQLite 导入与共享目录 clikey-device-*.json 同步均采用按设备 ID 的 MAX 幂等合并，重复同步绝不翻倍。
/// </summary>
public sealed class StatsDatabase : IDisposable
{
    private static readonly JsonSerializerOptions SyncJsonOptions = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true
    };

    public string DatabasePath { get; }
    private readonly object _dbLock = new();
    private SqliteConnection? _connection;
    private bool _disposed;
    private string _localDeviceId = string.Empty;
    private string _localDeviceName = string.Empty;

    public string LocalDeviceId
    {
        get { lock (_dbLock) return _localDeviceId; }
    }

    public string LocalDeviceName
    {
        get { lock (_dbLock) return _localDeviceName; }
    }

    public StatsDatabase(string? customPath = null, string? deviceIdOverride = null, string? deviceNameOverride = null)
    {
        if (!string.IsNullOrWhiteSpace(customPath))
        {
            var dir = Path.GetDirectoryName(customPath);
            if (!string.IsNullOrWhiteSpace(dir))
            {
                Directory.CreateDirectory(dir);
            }
            DatabasePath = customPath;
        }
        else
        {
            var localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var dir = Path.Combine(localAppData, "Clikey");
            Directory.CreateDirectory(dir);
            DatabasePath = Path.Combine(dir, "clikey.sqlite");
        }

        lock (_dbLock)
        {
            OpenAndMigrate(deviceIdOverride, deviceNameOverride);
        }
    }

    public void Dispose()
    {
        lock (_dbLock)
        {
            if (_disposed) return;
            _disposed = true;
            _connection?.Close();
            _connection?.Dispose();
            _connection = null;
        }
    }

    // ------------------------------------------------------------------
    // 写入增量
    // ------------------------------------------------------------------

    public Task ApplyAsync(MonitorDeltaSnapshot delta)
    {
        if (delta.IsEmpty) return Task.CompletedTask;
        return Task.Run(() => ApplySync(delta));
    }

    public void ApplySync(MonitorDeltaSnapshot delta)
    {
        if (delta.IsEmpty) return;

        lock (_dbLock)
        {
            if (_connection is null) return;
            using var tx = _connection.BeginTransaction();

            if (delta.KeyDeltas.Count > 0)
            {
                using var devCmd = _connection.CreateCommand();
                devCmd.Transaction = tx;
                devCmd.CommandText = """
                    INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
                    VALUES ($devId, $date, $slot, $keyCode, $count)
                    ON CONFLICT(device_id, date, slot, key_code)
                    DO UPDATE SET count = count + excluded.count;
                    """;
                var pDevId = devCmd.Parameters.Add("$devId", SqliteType.Text);
                var pDevDate = devCmd.Parameters.Add("$date", SqliteType.Text);
                var pDevSlot = devCmd.Parameters.Add("$slot", SqliteType.Integer);
                var pDevKey = devCmd.Parameters.Add("$keyCode", SqliteType.Text);
                var pDevCount = devCmd.Parameters.Add("$count", SqliteType.Integer);

                using var legCmd = _connection.CreateCommand();
                legCmd.Transaction = tx;
                legCmd.CommandText = """
                    INSERT INTO key_stats (date, slot, key_code, count)
                    VALUES ($date, $slot, $keyCode, $count)
                    ON CONFLICT(date, slot, key_code)
                    DO UPDATE SET count = count + excluded.count;
                    """;
                var pDate = legCmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = legCmd.Parameters.Add("$slot", SqliteType.Integer);
                var pKey = legCmd.Parameters.Add("$keyCode", SqliteType.Text);
                var pCount = legCmd.Parameters.Add("$count", SqliteType.Integer);

                pDevId.Value = _localDeviceId;
                foreach (var (bucket, count) in delta.KeyDeltas)
                {
                    if (count <= 0) continue;
                    pDevDate.Value = bucket.Date;
                    pDevSlot.Value = bucket.Slot;
                    pDevKey.Value = bucket.KeyCode;
                    pDevCount.Value = count;
                    devCmd.ExecuteNonQuery();

                    pDate.Value = bucket.Date;
                    pSlot.Value = bucket.Slot;
                    pKey.Value = bucket.KeyCode;
                    pCount.Value = count;
                    legCmd.ExecuteNonQuery();
                }
            }

            if (delta.DistanceDeltas.Count > 0)
            {
                using var devCmd = _connection.CreateCommand();
                devCmd.Transaction = tx;
                devCmd.CommandText = """
                    INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
                    VALUES ($devId, $date, $slot, $pixels)
                    ON CONFLICT(device_id, date, slot)
                    DO UPDATE SET pixels = pixels + excluded.pixels;
                    """;
                var pDevId = devCmd.Parameters.Add("$devId", SqliteType.Text);
                var pDevDate = devCmd.Parameters.Add("$date", SqliteType.Text);
                var pDevSlot = devCmd.Parameters.Add("$slot", SqliteType.Integer);
                var pDevPx = devCmd.Parameters.Add("$pixels", SqliteType.Real);

                using var legCmd = _connection.CreateCommand();
                legCmd.Transaction = tx;
                legCmd.CommandText = """
                    INSERT INTO mouse_distance (date, slot, pixels)
                    VALUES ($date, $slot, $pixels)
                    ON CONFLICT(date, slot)
                    DO UPDATE SET pixels = pixels + excluded.pixels;
                    """;
                var pDate = legCmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = legCmd.Parameters.Add("$slot", SqliteType.Integer);
                var pPixels = legCmd.Parameters.Add("$pixels", SqliteType.Real);

                pDevId.Value = _localDeviceId;
                foreach (var (bucket, pixels) in delta.DistanceDeltas)
                {
                    if (pixels <= 0) continue;
                    pDevDate.Value = bucket.Date;
                    pDevSlot.Value = bucket.Slot;
                    pDevPx.Value = pixels;
                    devCmd.ExecuteNonQuery();

                    pDate.Value = bucket.Date;
                    pSlot.Value = bucket.Slot;
                    pPixels.Value = pixels;
                    legCmd.ExecuteNonQuery();
                }
            }

            UpsertSyncedDeviceLocked(_localDeviceId, _localDeviceName, "windows", IsoNow(), tx);
            tx.Commit();
        }
    }

    // ------------------------------------------------------------------
    // 查询汇总
    // ------------------------------------------------------------------

    public Task<UsageSummary> FetchSummaryAsync(IReadOnlyList<string>? dates) =>
        Task.Run(() => FetchSummaryInternal(dates));

    public Task<IReadOnlyList<string>> FetchAvailableDatesAsync() =>
        Task.Run(FetchAvailableDatesInternal);

    public Task<IReadOnlyList<DailyTotalStat>> FetchDailyTotalsAsync(string? sinceDate = null) =>
        Task.Run(() => FetchDailyTotalsInternal(sinceDate));

    public Task<IReadOnlyList<SyncedDeviceInfo>> FetchSyncedDevicesAsync() =>
        Task.Run(FetchSyncedDevicesInternal);

    public Task UpdateLocalDeviceNameAsync(string newName) =>
        Task.Run(() =>
        {
            var trimmed = (newName ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(trimmed)) return;
            lock (_dbLock)
            {
                if (_connection is null) return;
                _localDeviceName = trimmed;
                SetMetaLocked("device_name", trimmed);
                UpsertSyncedDeviceLocked(_localDeviceId, _localDeviceName, "windows", IsoNow(), null);
            }
        });

    // ------------------------------------------------------------------
    // 导出、幂等跨端合并、零服务器目录同步与清理
    // ------------------------------------------------------------------

    public Task<string> ExportCsvAsync(IReadOnlyList<string>? dates) =>
        Task.Run(() => ExportCsvInternal(dates));

    public Task<string> ExportJsonAsync(IReadOnlyList<string>? dates) =>
        Task.Run(() => ExportJsonInternal(dates));

    /// <summary>
    /// 从另一份 clikey.sqlite（macOS / Windows，v1 / v2 均兼容）幂等合并导入历史统计
    /// </summary>
    public async Task<(int KeyRows, int DistanceRows)> MergeFromSqliteAsync(string sourceSqlitePath)
    {
        var report = await MergeFromSqliteDetailedAsync(sourceSqlitePath);
        return (report.MergedKeyRows, report.MergedDistanceRows);
    }

    public Task<CrossDeviceSyncReport> MergeFromSqliteDetailedAsync(string sourceSqlitePath) =>
        Task.Run(() => MergeFromSqliteInternal(sourceSqlitePath));

    /// <summary>
    /// 与共享云盘目录（OneDrive / iCloud Drive / Dropbox / Syncthing）执行零冲突双向幂等同步
    /// </summary>
    public Task<CrossDeviceSyncReport> SyncWithDirectoryAsync(string directoryPath) =>
        Task.Run(() => SyncWithDirectoryInternal(directoryPath));

    public Task ClearAllDataAsync() =>
        Task.Run(() =>
        {
            lock (_dbLock)
            {
                if (_connection is null) return;
                ExecuteNonQuery("""
                    DELETE FROM key_stats;
                    DELETE FROM mouse_distance;
                    DELETE FROM device_key_stats;
                    DELETE FROM device_mouse_distance;
                    DELETE FROM synced_devices;
                    VACUUM;
                    """);
                UpsertSyncedDeviceLocked(_localDeviceId, _localDeviceName, "windows", IsoNow(), null);
            }
        });

    public Task ClearDataForDateAsync(string date) =>
        Task.Run(() =>
        {
            lock (_dbLock)
            {
                if (_connection is null) return;
                foreach (var sql in new[]
                         {
                             "DELETE FROM key_stats WHERE date = $date;",
                             "DELETE FROM mouse_distance WHERE date = $date;",
                             "DELETE FROM device_key_stats WHERE date = $date;",
                             "DELETE FROM device_mouse_distance WHERE date = $date;"
                         })
                {
                    using var cmd = _connection.CreateCommand();
                    cmd.CommandText = sql;
                    cmd.Parameters.AddWithValue("$date", date);
                    cmd.ExecuteNonQuery();
                }
            }
        });

    // ------------------------------------------------------------------
    // 内部 SQLite 实现
    // ------------------------------------------------------------------

    private void OpenAndMigrate(string? deviceIdOverride, string? deviceNameOverride)
    {
        var csb = new SqliteConnectionStringBuilder
        {
            DataSource = DatabasePath,
            Mode = SqliteOpenMode.ReadWriteCreate,
            Cache = SqliteCacheMode.Shared
        };
        _connection = new SqliteConnection(csb.ToString());
        _connection.Open();

        ExecuteNonQuery("""
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA busy_timeout = 3000;

            CREATE TABLE IF NOT EXISTS key_stats (
                date TEXT NOT NULL,
                slot INTEGER NOT NULL,
                key_code TEXT NOT NULL,
                count INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (date, slot, key_code)
            );
            CREATE INDEX IF NOT EXISTS idx_key_stats_date ON key_stats(date);

            CREATE TABLE IF NOT EXISTS mouse_distance (
                date TEXT NOT NULL,
                slot INTEGER NOT NULL,
                pixels REAL NOT NULL DEFAULT 0,
                PRIMARY KEY (date, slot)
            );

            CREATE TABLE IF NOT EXISTS device_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS synced_devices (
                device_id TEXT PRIMARY KEY,
                device_name TEXT NOT NULL,
                platform TEXT NOT NULL,
                last_synced_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS device_key_stats (
                device_id TEXT NOT NULL,
                date TEXT NOT NULL,
                slot INTEGER NOT NULL,
                key_code TEXT NOT NULL,
                count INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (device_id, date, slot, key_code)
            );
            CREATE INDEX IF NOT EXISTS idx_device_key_stats_date ON device_key_stats(date);

            CREATE TABLE IF NOT EXISTS device_mouse_distance (
                device_id TEXT NOT NULL,
                date TEXT NOT NULL,
                slot INTEGER NOT NULL,
                pixels REAL NOT NULL DEFAULT 0,
                PRIMARY KEY (device_id, date, slot)
            );
            CREATE INDEX IF NOT EXISTS idx_device_mouse_distance_date ON device_mouse_distance(date);
            """);

        var existingId = GetMetaLocked("device_id");
        if (!string.IsNullOrWhiteSpace(deviceIdOverride))
        {
            _localDeviceId = deviceIdOverride.Trim();
            SetMetaLocked("device_id", _localDeviceId);
        }
        else if (!string.IsNullOrWhiteSpace(existingId))
        {
            _localDeviceId = existingId;
        }
        else
        {
            _localDeviceId = Guid.NewGuid().ToString("D").ToLowerInvariant();
            SetMetaLocked("device_id", _localDeviceId);
        }

        var existingName = GetMetaLocked("device_name");
        if (!string.IsNullOrWhiteSpace(deviceNameOverride))
        {
            _localDeviceName = deviceNameOverride.Trim();
            SetMetaLocked("device_name", _localDeviceName);
        }
        else if (!string.IsNullOrWhiteSpace(existingName))
        {
            _localDeviceName = existingName;
        }
        else
        {
            _localDeviceName = Environment.MachineName;
            SetMetaLocked("device_name", _localDeviceName);
        }

        SetMetaLocked("platform", "windows");

        if (GetMetaLocked("migrated_v2") != "1")
        {
            MigrateV1ToV2Locked(_localDeviceId);
            SetMetaLocked("migrated_v2", "1");
            SetMetaLocked("schema_version", "2");
        }

        UpsertSyncedDeviceLocked(_localDeviceId, _localDeviceName, "windows", IsoNow(), null);
    }

    private void MigrateV1ToV2Locked(string localDeviceId)
    {
        if (_connection is null) return;
        using var tx = _connection.BeginTransaction();

        using (var cmd = _connection.CreateCommand())
        {
            cmd.Transaction = tx;
            cmd.CommandText = """
                INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
                SELECT $devId, date, slot, key_code, count FROM key_stats WHERE count > 0
                ON CONFLICT(device_id, date, slot, key_code)
                DO UPDATE SET count = MAX(count, excluded.count);
                """;
            cmd.Parameters.AddWithValue("$devId", localDeviceId);
            cmd.ExecuteNonQuery();
        }

        using (var cmd = _connection.CreateCommand())
        {
            cmd.Transaction = tx;
            cmd.CommandText = """
                INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
                SELECT $devId, date, slot, pixels FROM mouse_distance WHERE pixels > 0
                ON CONFLICT(device_id, date, slot)
                DO UPDATE SET pixels = MAX(pixels, excluded.pixels);
                """;
            cmd.Parameters.AddWithValue("$devId", localDeviceId);
            cmd.ExecuteNonQuery();
        }

        tx.Commit();
    }

    private string? GetMetaLocked(string key)
    {
        if (_connection is null) return null;
        using var cmd = _connection.CreateCommand();
        cmd.CommandText = "SELECT value FROM device_meta WHERE key = $k;";
        cmd.Parameters.AddWithValue("$k", key);
        return cmd.ExecuteScalar() as string;
    }

    private void SetMetaLocked(string key, string value)
    {
        if (_connection is null) return;
        using var cmd = _connection.CreateCommand();
        cmd.CommandText = """
            INSERT INTO device_meta (key, value) VALUES ($k, $v)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value;
            """;
        cmd.Parameters.AddWithValue("$k", key);
        cmd.Parameters.AddWithValue("$v", value);
        cmd.ExecuteNonQuery();
    }

    private void UpsertSyncedDeviceLocked(string deviceId, string deviceName, string platform, string syncedAt, SqliteTransaction? tx)
    {
        if (_connection is null) return;
        using var cmd = _connection.CreateCommand();
        cmd.Transaction = tx;
        cmd.CommandText = """
            INSERT INTO synced_devices (device_id, device_name, platform, last_synced_at)
            VALUES ($id, $name, $plat, $ts)
            ON CONFLICT(device_id) DO UPDATE SET
                device_name = excluded.device_name,
                platform = excluded.platform,
                last_synced_at = excluded.last_synced_at;
            """;
        cmd.Parameters.AddWithValue("$id", deviceId);
        cmd.Parameters.AddWithValue("$name", deviceName);
        cmd.Parameters.AddWithValue("$plat", platform);
        cmd.Parameters.AddWithValue("$ts", syncedAt);
        cmd.ExecuteNonQuery();
    }

    private void ExecuteNonQuery(string sql)
    {
        if (_connection is null) return;
        using var cmd = _connection.CreateCommand();
        cmd.CommandText = sql;
        cmd.ExecuteNonQuery();
    }

    private UsageSummary FetchSummaryInternal(IReadOnlyList<string>? dates)
    {
        lock (_dbLock)
        {
            if (_connection is null) return UsageSummary.Empty;
            if (dates is not null && dates.Count == 0) return UsageSummary.Empty;

            var keyCounts = new Dictionary<string, int>(StringComparer.Ordinal);
            var mouseLeft = 0;
            var mouseRight = 0;
            var mouseMiddle = 0;
            var mouseOther = 0;
            var mouseScroll = 0;
            var slotKeyboard = new int[48];
            var slotMouse = new int[48];
            var slotPixels = new double[48];
            var keySlotCounts = new Dictionary<string, Dictionary<int, int>>(StringComparer.Ordinal);

            // 1. 跨设备聚合查询 device_key_stats
            using (var keyCmd = _connection.CreateCommand())
            {
                if (dates is not null)
                {
                    var placeholders = BindDateParameters(keyCmd, dates);
                    keyCmd.CommandText = $"SELECT slot, key_code, SUM(count) FROM device_key_stats WHERE date IN ({placeholders}) GROUP BY slot, key_code;";
                }
                else
                {
                    keyCmd.CommandText = "SELECT slot, key_code, SUM(count) FROM device_key_stats GROUP BY slot, key_code;";
                }

                using var reader = keyCmd.ExecuteReader();
                while (reader.Read())
                {
                    var slot = reader.GetInt32(0);
                    var keyCode = reader.GetString(1);
                    var count = (int)reader.GetInt64(2);
                    if (count <= 0 || slot < 0 || slot >= 48) continue;

                    if (EventKey.IsMouseKey(keyCode))
                    {
                        slotMouse[slot] += count;
                        switch (keyCode)
                        {
                            case EventKey.LeftClick: mouseLeft += count; break;
                            case EventKey.RightClick: mouseRight += count; break;
                            case EventKey.MiddleClick: mouseMiddle += count; break;
                            case EventKey.OtherClick: mouseOther += count; break;
                            case EventKey.Scroll: mouseScroll += count; break;
                        }
                    }
                    else
                    {
                        slotKeyboard[slot] += count;
                        keyCounts[keyCode] = keyCounts.TryGetValue(keyCode, out var cur) ? cur + count : count;

                        if (!keySlotCounts.TryGetValue(keyCode, out var slotsMap))
                        {
                            slotsMap = new Dictionary<int, int>();
                            keySlotCounts[keyCode] = slotsMap;
                        }
                        slotsMap[slot] = slotsMap.TryGetValue(slot, out var sc) ? sc + count : count;
                    }
                }
            }

            // 2. 跨设备聚合查询 device_mouse_distance
            var totalPixels = 0.0;
            using (var distCmd = _connection.CreateCommand())
            {
                if (dates is not null)
                {
                    var placeholders = BindDateParameters(distCmd, dates);
                    distCmd.CommandText = $"SELECT slot, SUM(pixels) FROM device_mouse_distance WHERE date IN ({placeholders}) GROUP BY slot;";
                }
                else
                {
                    distCmd.CommandText = "SELECT slot, SUM(pixels) FROM device_mouse_distance GROUP BY slot;";
                }

                using var reader = distCmd.ExecuteReader();
                while (reader.Read())
                {
                    var slot = reader.GetInt32(0);
                    var px = reader.GetDouble(1);
                    if (slot is >= 0 and < 48 && px > 0)
                    {
                        slotPixels[slot] += px;
                        totalPixels += px;
                    }
                }
            }

            var buckets = new TimeBucketStat[48];
            for (var slot = 0; slot < 48; slot++)
            {
                buckets[slot] = new TimeBucketStat(
                    slot,
                    DateSlotHelper.HalfHourLabel(slot),
                    slotKeyboard[slot],
                    slotMouse[slot],
                    slotPixels[slot]);
            }

            var readonlySlotMap = keySlotCounts.ToDictionary(
                kv => kv.Key,
                kv => (IReadOnlyDictionary<int, int>)kv.Value,
                StringComparer.Ordinal);

            return new UsageSummary(
                keyCounts,
                mouseLeft,
                mouseRight,
                mouseMiddle,
                mouseOther,
                mouseScroll,
                totalPixels,
                buckets,
                readonlySlotMap);
        }
    }

    private IReadOnlyList<string> FetchAvailableDatesInternal()
    {
        lock (_dbLock)
        {
            if (_connection is null) return [];
            var dates = new List<string>();
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "SELECT DISTINCT date FROM device_key_stats ORDER BY date DESC;";
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                dates.Add(reader.GetString(0));
            }
            return dates;
        }
    }

    private IReadOnlyList<DailyTotalStat> FetchDailyTotalsInternal(string? sinceDate)
    {
        lock (_dbLock)
        {
            if (_connection is null) return [];
            var kbByDate = new Dictionary<string, int>(StringComparer.Ordinal);
            var msByDate = new Dictionary<string, int>(StringComparer.Ordinal);
            var pxByDate = new Dictionary<string, double>(StringComparer.Ordinal);

            using (var cmd = _connection.CreateCommand())
            {
                if (!string.IsNullOrWhiteSpace(sinceDate))
                {
                    cmd.CommandText = "SELECT date, key_code, SUM(count) FROM device_key_stats WHERE date >= $since GROUP BY date, key_code;";
                    cmd.Parameters.AddWithValue("$since", sinceDate);
                }
                else
                {
                    cmd.CommandText = "SELECT date, key_code, SUM(count) FROM device_key_stats GROUP BY date, key_code;";
                }

                using var reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    var date = reader.GetString(0);
                    var keyCode = reader.GetString(1);
                    var count = (int)reader.GetInt64(2);
                    if (count <= 0) continue;
                    if (EventKey.IsMouseKey(keyCode))
                        msByDate[date] = msByDate.TryGetValue(date, out var cur) ? cur + count : count;
                    else
                        kbByDate[date] = kbByDate.TryGetValue(date, out var cur) ? cur + count : count;
                }
            }

            using (var cmd = _connection.CreateCommand())
            {
                if (!string.IsNullOrWhiteSpace(sinceDate))
                {
                    cmd.CommandText = "SELECT date, SUM(pixels) FROM device_mouse_distance WHERE date >= $since GROUP BY date;";
                    cmd.Parameters.AddWithValue("$since", sinceDate);
                }
                else
                {
                    cmd.CommandText = "SELECT date, SUM(pixels) FROM device_mouse_distance GROUP BY date;";
                }

                using var reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    var date = reader.GetString(0);
                    var px = reader.GetDouble(1);
                    if (px > 0) pxByDate[date] = px;
                }
            }

            var allDates = new HashSet<string>(kbByDate.Keys, StringComparer.Ordinal);
            allDates.UnionWith(msByDate.Keys);
            allDates.UnionWith(pxByDate.Keys);

            return allDates
                .OrderBy(d => d, StringComparer.Ordinal)
                .Select(d => new DailyTotalStat(
                    d,
                    kbByDate.GetValueOrDefault(d),
                    msByDate.GetValueOrDefault(d),
                    pxByDate.GetValueOrDefault(d)))
                .ToArray();
        }
    }

    private IReadOnlyList<SyncedDeviceInfo> FetchSyncedDevicesInternal()
    {
        lock (_dbLock)
        {
            if (_connection is null) return [];
            var result = new List<SyncedDeviceInfo>();
            using var cmd = _connection.CreateCommand();
            cmd.CommandText = "SELECT device_id, device_name, platform, last_synced_at FROM synced_devices ORDER BY last_synced_at DESC;";
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                result.Add(new SyncedDeviceInfo(
                    reader.GetString(0),
                    reader.GetString(1),
                    reader.GetString(2),
                    reader.GetString(3)));
            }
            return result;
        }
    }

    private string ExportCsvInternal(IReadOnlyList<string>? dates)
    {
        lock (_dbLock)
        {
            if (_connection is null) return string.Empty;
            var sb = new StringBuilder();
            sb.AppendLine("date,time_slot,key_code,display_name,category,count");

            using var cmd = _connection.CreateCommand();
            if (dates is not null && dates.Count > 0)
            {
                var placeholders = BindDateParameters(cmd, dates);
                cmd.CommandText = $"SELECT date, slot, key_code, SUM(count) AS total FROM device_key_stats WHERE date IN ({placeholders}) GROUP BY date, slot, key_code ORDER BY date DESC, slot ASC, total DESC;";
            }
            else
            {
                cmd.CommandText = "SELECT date, slot, key_code, SUM(count) AS total FROM device_key_stats GROUP BY date, slot, key_code ORDER BY date DESC, slot ASC, total DESC;";
            }

            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                var date = reader.GetString(0);
                var slot = reader.GetInt32(1);
                var keyCode = reader.GetString(2);
                var count = reader.GetInt64(3);
                var display = EventKey.DisplayName(keyCode).Replace("\"", "\"\"");
                var category = EventKey.CategoryRawValue(keyCode);
                sb.Append(date).Append(',')
                    .Append(DateSlotHelper.HalfHourLabel(slot)).Append(',')
                    .Append(keyCode).Append(",\"")
                    .Append(display).Append("\",")
                    .Append(category).Append(',')
                    .AppendLine(count.ToString(CultureInfo.InvariantCulture));
            }

            return sb.ToString();
        }
    }

    private string ExportJsonInternal(IReadOnlyList<string>? dates)
    {
        var summary = FetchSummaryInternal(dates);
        var devices = FetchSyncedDevicesInternal();
        var payload = new Dictionary<string, object?>
        {
            ["dates_filter"] = dates ?? (IReadOnlyList<string>)["ALL"],
            ["devices"] = devices.Select(d => new Dictionary<string, object>
            {
                ["device_id"] = d.DeviceId,
                ["device_name"] = d.DeviceName,
                ["platform"] = d.Platform,
                ["last_synced_at"] = d.LastSyncedAt
            }).ToArray(),
            ["exported_at"] = IsoNow(),
            ["hourly_distribution"] = summary.HourlyBuckets.Select(b => new Dictionary<string, object>
            {
                ["hour"] = b.Label,
                ["keyboard"] = b.KeyboardCount,
                ["mouse"] = b.MouseCount,
                ["mouse_pixels"] = Math.Round(b.MousePixels * 10.0) / 10.0
            }).ToArray(),
            ["key_counts"] = new SortedDictionary<string, int>(
                summary.KeyCounts.ToDictionary(kv => kv.Key, kv => kv.Value, StringComparer.Ordinal),
                StringComparer.Ordinal),
            ["totals"] = new Dictionary<string, object>
            {
                ["keyboard_keystrokes"] = summary.TotalKeystrokes,
                ["mouse_clicks"] = summary.TotalMouseClicks,
                ["mouse_distance_pixels"] = Math.Round(summary.MouseDistancePixels * 10.0) / 10.0,
                ["mouse_left_clicks"] = summary.MouseLeftClicks,
                ["mouse_middle_clicks"] = summary.MouseMiddleClicks,
                ["mouse_other_clicks"] = summary.MouseOtherClicks,
                ["mouse_right_clicks"] = summary.MouseRightClicks,
                ["mouse_scrolls"] = summary.MouseScrolls
            }
        };

        return JsonSerializer.Serialize(payload, new JsonSerializerOptions { WriteIndented = true });
    }

    // ------------------------------------------------------------------
    // 幂等合并外部 SQLite 与共享目录零冲突同步
    // ------------------------------------------------------------------

    private CrossDeviceSyncReport MergeFromSqliteInternal(string sourceSqlitePath)
    {
        var csb = new SqliteConnectionStringBuilder
        {
            DataSource = sourceSqlitePath,
            Mode = SqliteOpenMode.ReadOnly
        };

        var keyRows = new List<(string DeviceId, string Date, int Slot, string KeyCode, int Count)>();
        var distRows = new List<(string DeviceId, string Date, int Slot, double Pixels)>();
        var metaMap = new Dictionary<string, (string Name, string Platform)>(StringComparer.Ordinal);

        using (var src = new SqliteConnection(csb.ToString()))
        {
            src.Open();
            var hasV2 = TableExists(src, "device_key_stats");
            if (hasV2)
            {
                if (TableExists(src, "synced_devices"))
                {
                    using var cmd = src.CreateCommand();
                    cmd.CommandText = "SELECT device_id, device_name, platform FROM synced_devices;";
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                    {
                        metaMap[r.GetString(0)] = (r.GetString(1), r.GetString(2));
                    }
                }

                using (var cmd = src.CreateCommand())
                {
                    cmd.CommandText = "SELECT device_id, date, slot, key_code, count FROM device_key_stats WHERE count > 0;";
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                    {
                        var slot = r.GetInt32(2);
                        var count = (int)r.GetInt64(4);
                        if (count > 0 && slot is >= 0 and < 48)
                        {
                            keyRows.Add((r.GetString(0), r.GetString(1), slot, r.GetString(3), count));
                        }
                    }
                }

                if (TableExists(src, "device_mouse_distance"))
                {
                    using var cmd = src.CreateCommand();
                    cmd.CommandText = "SELECT device_id, date, slot, pixels FROM device_mouse_distance WHERE pixels > 0;";
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                    {
                        var slot = r.GetInt32(2);
                        var px = r.GetDouble(3);
                        if (px > 0 && slot is >= 0 and < 48)
                        {
                            distRows.Add((r.GetString(0), r.GetString(1), slot, px));
                        }
                    }
                }
            }
            else
            {
                // 外部 v1 旧版库：生成稳定确定性 legacy device_id，避免重复导入翻倍
                var legacyId = DeriveStableLegacyDeviceId(sourceSqlitePath, src);
                metaMap[legacyId] = (Path.GetFileNameWithoutExtension(sourceSqlitePath), "external");

                using (var cmd = src.CreateCommand())
                {
                    cmd.CommandText = "SELECT date, slot, key_code, count FROM key_stats WHERE count > 0;";
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                    {
                        var slot = r.GetInt32(1);
                        var count = (int)r.GetInt64(3);
                        if (count > 0 && slot is >= 0 and < 48)
                        {
                            keyRows.Add((legacyId, r.GetString(0), slot, r.GetString(2), count));
                        }
                    }
                }

                if (TableExists(src, "mouse_distance"))
                {
                    using var cmd = src.CreateCommand();
                    cmd.CommandText = "SELECT date, slot, pixels FROM mouse_distance WHERE pixels > 0;";
                    using var r = cmd.ExecuteReader();
                    while (r.Read())
                    {
                        var slot = r.GetInt32(1);
                        var px = r.GetDouble(2);
                        if (px > 0 && slot is >= 0 and < 48)
                        {
                            distRows.Add((legacyId, r.GetString(0), slot, px));
                        }
                    }
                }
            }
        }

        lock (_dbLock)
        {
            if (_connection is null)
            {
                return new CrossDeviceSyncReport(0, 0, 0, false);
            }

            using var tx = _connection.BeginTransaction();
            var affectedDates = new HashSet<string>(StringComparer.Ordinal);
            var importedDevices = new HashSet<string>(StringComparer.Ordinal);

            if (keyRows.Count > 0)
            {
                using var cmd = _connection.CreateCommand();
                cmd.Transaction = tx;
                cmd.CommandText = """
                    INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
                    VALUES ($devId, $date, $slot, $keyCode, $count)
                    ON CONFLICT(device_id, date, slot, key_code)
                    DO UPDATE SET count = MAX(count, excluded.count);
                    """;
                var pDev = cmd.Parameters.Add("$devId", SqliteType.Text);
                var pDate = cmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = cmd.Parameters.Add("$slot", SqliteType.Integer);
                var pKey = cmd.Parameters.Add("$keyCode", SqliteType.Text);
                var pCount = cmd.Parameters.Add("$count", SqliteType.Integer);

                foreach (var row in keyRows)
                {
                    pDev.Value = row.DeviceId;
                    pDate.Value = row.Date;
                    pSlot.Value = row.Slot;
                    pKey.Value = row.KeyCode;
                    pCount.Value = row.Count;
                    cmd.ExecuteNonQuery();
                    affectedDates.Add(row.Date);
                    importedDevices.Add(row.DeviceId);
                }
            }

            if (distRows.Count > 0)
            {
                using var cmd = _connection.CreateCommand();
                cmd.Transaction = tx;
                cmd.CommandText = """
                    INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
                    VALUES ($devId, $date, $slot, $pixels)
                    ON CONFLICT(device_id, date, slot)
                    DO UPDATE SET pixels = MAX(pixels, excluded.pixels);
                    """;
                var pDev = cmd.Parameters.Add("$devId", SqliteType.Text);
                var pDate = cmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = cmd.Parameters.Add("$slot", SqliteType.Integer);
                var pPx = cmd.Parameters.Add("$pixels", SqliteType.Real);

                foreach (var row in distRows)
                {
                    pDev.Value = row.DeviceId;
                    pDate.Value = row.Date;
                    pSlot.Value = row.Slot;
                    pPx.Value = row.Pixels;
                    cmd.ExecuteNonQuery();
                    affectedDates.Add(row.Date);
                    importedDevices.Add(row.DeviceId);
                }
            }

            var nowIso = IsoNow();
            foreach (var devId in importedDevices)
            {
                if (devId == _localDeviceId) continue;
                var info = metaMap.TryGetValue(devId, out var m)
                    ? m
                    : ($"外部设备 ({devId[..Math.Min(6, devId.Length)]})", "unknown");
                UpsertSyncedDeviceLocked(devId, info.Item1, info.Item2, nowIso, tx);
            }

            RebuildLegacyAggregatesLocked(affectedDates, tx);
            tx.Commit();

            var remoteCount = importedDevices.Count(id => !string.Equals(id, _localDeviceId, StringComparison.Ordinal));
            return new CrossDeviceSyncReport(
                ImportedDevices: Math.Max(remoteCount, importedDevices.Count > 0 ? 1 : 0),
                MergedKeyRows: keyRows.Count,
                MergedDistanceRows: distRows.Count,
                ExportedOwnSnapshot: false);
        }
    }

    private CrossDeviceSyncReport SyncWithDirectoryInternal(string directoryPath)
    {
        Directory.CreateDirectory(directoryPath);

        // 1. 导出本机专属快照（仅含本机 device_id 的记录）并原子替换写入
        DeviceSyncSnapshot ownSnap;
        string ownId;
        lock (_dbLock)
        {
            ownSnap = BuildLocalDeviceSnapshotLocked();
            ownId = _localDeviceId;
        }

        var ownFile = Path.Combine(directoryPath, $"clikey-device-{ownId}.json");
        var tmpFile = Path.Combine(directoryPath, $".clikey-device-{ownId}.tmp");
        var json = JsonSerializer.Serialize(ownSnap, SyncJsonOptions);
        File.WriteAllText(tmpFile, json, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        File.Move(tmpFile, ownFile, overwrite: true);

        // 2. 扫描目录内其他设备的快照文件并幂等合并
        var importedDevices = 0;
        var totalKeyRows = 0;
        var totalDistRows = 0;

        foreach (var file in Directory.EnumerateFiles(directoryPath, "clikey-device-*.json"))
        {
            try
            {
                var content = File.ReadAllText(file, Encoding.UTF8);
                var snap = JsonSerializer.Deserialize<DeviceSyncSnapshot>(content, SyncJsonOptions);
                if (snap is null || string.IsNullOrWhiteSpace(snap.DeviceId)) continue;
                if (string.Equals(snap.DeviceId, ownId, StringComparison.Ordinal)) continue;

                var (kRows, dRows) = ImportDeviceSnapshotInternal(snap);
                importedDevices++;
                totalKeyRows += kRows;
                totalDistRows += dRows;
            }
            catch
            {
                // 跳过损坏或正在由云盘写入中的外部文件
            }
        }

        return new CrossDeviceSyncReport(importedDevices, totalKeyRows, totalDistRows, ExportedOwnSnapshot: true);
    }

    private DeviceSyncSnapshot BuildLocalDeviceSnapshotLocked()
    {
        var snap = new DeviceSyncSnapshot
        {
            FormatVersion = 1,
            DeviceId = _localDeviceId,
            DeviceName = _localDeviceName,
            Platform = "windows",
            ExportedAt = IsoNow()
        };
        if (_connection is null) return snap;

        using (var cmd = _connection.CreateCommand())
        {
            cmd.CommandText = "SELECT date, slot, key_code, count FROM device_key_stats WHERE device_id = $devId AND count > 0 ORDER BY date ASC, slot ASC, key_code ASC;";
            cmd.Parameters.AddWithValue("$devId", _localDeviceId);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                snap.KeyStats.Add(new DeviceKeyRecord
                {
                    Date = r.GetString(0),
                    Slot = r.GetInt32(1),
                    KeyCode = r.GetString(2),
                    Count = (int)r.GetInt64(3)
                });
            }
        }

        using (var cmd = _connection.CreateCommand())
        {
            cmd.CommandText = "SELECT date, slot, pixels FROM device_mouse_distance WHERE device_id = $devId AND pixels > 0 ORDER BY date ASC, slot ASC;";
            cmd.Parameters.AddWithValue("$devId", _localDeviceId);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                snap.MouseDistance.Add(new DeviceDistanceRecord
                {
                    Date = r.GetString(0),
                    Slot = r.GetInt32(1),
                    Pixels = r.GetDouble(2)
                });
            }
        }

        return snap;
    }

    private (int KeyRows, int DistRows) ImportDeviceSnapshotInternal(DeviceSyncSnapshot snapshot)
    {
        lock (_dbLock)
        {
            if (_connection is null || string.IsNullOrWhiteSpace(snapshot.DeviceId)) return (0, 0);

            using var tx = _connection.BeginTransaction();
            var affectedDates = new HashSet<string>(StringComparer.Ordinal);
            var keyRows = 0;
            var distRows = 0;

            if (snapshot.KeyStats.Count > 0)
            {
                using var cmd = _connection.CreateCommand();
                cmd.Transaction = tx;
                cmd.CommandText = """
                    INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
                    VALUES ($devId, $date, $slot, $keyCode, $count)
                    ON CONFLICT(device_id, date, slot, key_code)
                    DO UPDATE SET count = MAX(count, excluded.count);
                    """;
                var pDev = cmd.Parameters.Add("$devId", SqliteType.Text);
                var pDate = cmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = cmd.Parameters.Add("$slot", SqliteType.Integer);
                var pKey = cmd.Parameters.Add("$keyCode", SqliteType.Text);
                var pCount = cmd.Parameters.Add("$count", SqliteType.Integer);
                pDev.Value = snapshot.DeviceId;

                foreach (var rec in snapshot.KeyStats)
                {
                    if (rec.Count <= 0 || rec.Slot is < 0 or >= 48 || string.IsNullOrWhiteSpace(rec.Date)) continue;
                    pDate.Value = rec.Date;
                    pSlot.Value = rec.Slot;
                    pKey.Value = rec.KeyCode;
                    pCount.Value = rec.Count;
                    cmd.ExecuteNonQuery();
                    affectedDates.Add(rec.Date);
                    keyRows++;
                }
            }

            if (snapshot.MouseDistance.Count > 0)
            {
                using var cmd = _connection.CreateCommand();
                cmd.Transaction = tx;
                cmd.CommandText = """
                    INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
                    VALUES ($devId, $date, $slot, $pixels)
                    ON CONFLICT(device_id, date, slot)
                    DO UPDATE SET pixels = MAX(pixels, excluded.pixels);
                    """;
                var pDev = cmd.Parameters.Add("$devId", SqliteType.Text);
                var pDate = cmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = cmd.Parameters.Add("$slot", SqliteType.Integer);
                var pPx = cmd.Parameters.Add("$pixels", SqliteType.Real);
                pDev.Value = snapshot.DeviceId;

                foreach (var rec in snapshot.MouseDistance)
                {
                    if (rec.Pixels <= 0 || rec.Slot is < 0 or >= 48 || string.IsNullOrWhiteSpace(rec.Date)) continue;
                    pDate.Value = rec.Date;
                    pSlot.Value = rec.Slot;
                    pPx.Value = rec.Pixels;
                    cmd.ExecuteNonQuery();
                    affectedDates.Add(rec.Date);
                    distRows++;
                }
            }

            UpsertSyncedDeviceLocked(
                snapshot.DeviceId,
                string.IsNullOrWhiteSpace(snapshot.DeviceName) ? "外部设备" : snapshot.DeviceName,
                string.IsNullOrWhiteSpace(snapshot.Platform) ? "unknown" : snapshot.Platform,
                IsoNow(),
                tx);

            RebuildLegacyAggregatesLocked(affectedDates, tx);
            tx.Commit();
            return (keyRows, distRows);
        }
    }

    private void RebuildLegacyAggregatesLocked(HashSet<string> dates, SqliteTransaction tx)
    {
        if (_connection is null || dates.Count == 0) return;

        using var delKey = _connection.CreateCommand();
        delKey.Transaction = tx;
        delKey.CommandText = "DELETE FROM key_stats WHERE date = $date;";
        var pDelKey = delKey.Parameters.Add("$date", SqliteType.Text);

        using var insKey = _connection.CreateCommand();
        insKey.Transaction = tx;
        insKey.CommandText = """
            INSERT INTO key_stats (date, slot, key_code, count)
            SELECT date, slot, key_code, SUM(count)
            FROM device_key_stats
            WHERE date = $date
            GROUP BY date, slot, key_code;
            """;
        var pInsKey = insKey.Parameters.Add("$date", SqliteType.Text);

        using var delDist = _connection.CreateCommand();
        delDist.Transaction = tx;
        delDist.CommandText = "DELETE FROM mouse_distance WHERE date = $date;";
        var pDelDist = delDist.Parameters.Add("$date", SqliteType.Text);

        using var insDist = _connection.CreateCommand();
        insDist.Transaction = tx;
        insDist.CommandText = """
            INSERT INTO mouse_distance (date, slot, pixels)
            SELECT date, slot, SUM(pixels)
            FROM device_mouse_distance
            WHERE date = $date
            GROUP BY date, slot;
            """;
        var pInsDist = insDist.Parameters.Add("$date", SqliteType.Text);

        foreach (var d in dates)
        {
            pDelKey.Value = d; delKey.ExecuteNonQuery();
            pInsKey.Value = d; insKey.ExecuteNonQuery();
            pDelDist.Value = d; delDist.ExecuteNonQuery();
            pInsDist.Value = d; insDist.ExecuteNonQuery();
        }
    }

    private static bool TableExists(SqliteConnection conn, string tableName)
    {
        using var cmd = conn.CreateCommand();
        cmd.CommandText = "SELECT COUNT(1) FROM sqlite_master WHERE type='table' AND name=$name;";
        cmd.Parameters.AddWithValue("$name", tableName);
        return Convert.ToInt64(cmd.ExecuteScalar()) > 0;
    }

    private static string DeriveStableLegacyDeviceId(string path, SqliteConnection src)
    {
        var firstDate = "unknown";
        using (var cmd = src.CreateCommand())
        {
            cmd.CommandText = "SELECT MIN(date) FROM key_stats;";
            if (cmd.ExecuteScalar() is string s && !string.IsNullOrEmpty(s))
                firstDate = s;
        }

        var seed = $"{Path.GetFileName(path)}|{firstDate}";
        ulong hash = 14695981039346656037UL;
        foreach (var b in Encoding.UTF8.GetBytes(seed))
        {
            hash ^= b;
            hash *= 1099511628211UL;
        }
        return $"legacy-{hash:x16}";
    }

    private static string IsoNow() =>
        DateTimeOffset.UtcNow.ToString("O", CultureInfo.InvariantCulture);

    private static string BindDateParameters(SqliteCommand cmd, IReadOnlyList<string> dates)
    {
        var names = new string[dates.Count];
        for (var i = 0; i < dates.Count; i++)
        {
            var paramName = $"$d{i}";
            names[i] = paramName;
            cmd.Parameters.AddWithValue(paramName, dates[i]);
        }
        return string.Join(",", names);
    }
}
