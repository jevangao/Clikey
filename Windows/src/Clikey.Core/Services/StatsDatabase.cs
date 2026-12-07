using System.Globalization;
using System.Text;
using System.Text.Json;
using Clikey.Core.Models;
using Microsoft.Data.Sqlite;

namespace Clikey.Core.Services;

/// <summary>
/// 本地 SQLite 聚合存储（表结构、字段命名与 macOS 版 clikey.sqlite 100% 互通）。
/// 仅保存按「日期 + 30 分钟槽位 + 键位」聚合后的累计次数与可选鼠标移动像素，
/// 绝不存储按键顺序、明文或时间戳流。
/// </summary>
public sealed class StatsDatabase : IDisposable
{
    public string DatabasePath { get; }
    private readonly object _dbLock = new();
    private SqliteConnection? _connection;
    private bool _disposed;

    public StatsDatabase(string? customPath = null)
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
            OpenAndMigrate();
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
                using var cmd = _connection.CreateCommand();
                cmd.Transaction = tx;
                cmd.CommandText = """
                    INSERT INTO key_stats (date, slot, key_code, count)
                    VALUES ($date, $slot, $keyCode, $count)
                    ON CONFLICT(date, slot, key_code)
                    DO UPDATE SET count = count + excluded.count;
                    """;
                var pDate = cmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = cmd.Parameters.Add("$slot", SqliteType.Integer);
                var pKey = cmd.Parameters.Add("$keyCode", SqliteType.Text);
                var pCount = cmd.Parameters.Add("$count", SqliteType.Integer);

                foreach (var (bucket, count) in delta.KeyDeltas)
                {
                    if (count <= 0) continue;
                    pDate.Value = bucket.Date;
                    pSlot.Value = bucket.Slot;
                    pKey.Value = bucket.KeyCode;
                    pCount.Value = count;
                    cmd.ExecuteNonQuery();
                }
            }

            if (delta.DistanceDeltas.Count > 0)
            {
                using var cmd = _connection.CreateCommand();
                cmd.Transaction = tx;
                cmd.CommandText = """
                    INSERT INTO mouse_distance (date, slot, pixels)
                    VALUES ($date, $slot, $pixels)
                    ON CONFLICT(date, slot)
                    DO UPDATE SET pixels = pixels + excluded.pixels;
                    """;
                var pDate = cmd.Parameters.Add("$date", SqliteType.Text);
                var pSlot = cmd.Parameters.Add("$slot", SqliteType.Integer);
                var pPixels = cmd.Parameters.Add("$pixels", SqliteType.Real);

                foreach (var (bucket, pixels) in delta.DistanceDeltas)
                {
                    if (pixels <= 0) continue;
                    pDate.Value = bucket.Date;
                    pSlot.Value = bucket.Slot;
                    pPixels.Value = pixels;
                    cmd.ExecuteNonQuery();
                }
            }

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

    // ------------------------------------------------------------------
    // 导出、跨端合并与清理
    // ------------------------------------------------------------------

    public Task<string> ExportCsvAsync(IReadOnlyList<string>? dates) =>
        Task.Run(() => ExportCsvInternal(dates));

    public Task<string> ExportJsonAsync(IReadOnlyList<string>? dates) =>
        Task.Run(() => ExportJsonInternal(dates));

    /// <summary>
    /// 从另一份 clikey.sqlite（例如 macOS 版导出的数据库）合并导入历史统计
    /// </summary>
    public Task<(int KeyRows, int DistanceRows)> MergeFromSqliteAsync(string sourceSqlitePath) =>
        Task.Run(() => MergeFromSqliteInternal(sourceSqlitePath));

    public Task ClearAllDataAsync() =>
        Task.Run(() =>
        {
            lock (_dbLock)
            {
                if (_connection is null) return;
                ExecuteNonQuery("DELETE FROM key_stats; DELETE FROM mouse_distance; VACUUM;");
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
                             "DELETE FROM mouse_distance WHERE date = $date;"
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

    private void OpenAndMigrate()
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
            """);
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

            // 1. 查询 key_stats
            using (var keyCmd = _connection.CreateCommand())
            {
                if (dates is not null)
                {
                    var placeholders = BindDateParameters(keyCmd, dates);
                    keyCmd.CommandText = $"SELECT slot, key_code, SUM(count) FROM key_stats WHERE date IN ({placeholders}) GROUP BY slot, key_code;";
                }
                else
                {
                    keyCmd.CommandText = "SELECT slot, key_code, SUM(count) FROM key_stats GROUP BY slot, key_code;";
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

            // 2. 查询 mouse_distance
            var totalPixels = 0.0;
            using (var distCmd = _connection.CreateCommand())
            {
                if (dates is not null)
                {
                    var placeholders = BindDateParameters(distCmd, dates);
                    distCmd.CommandText = $"SELECT slot, SUM(pixels) FROM mouse_distance WHERE date IN ({placeholders}) GROUP BY slot;";
                }
                else
                {
                    distCmd.CommandText = "SELECT slot, SUM(pixels) FROM mouse_distance GROUP BY slot;";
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
            cmd.CommandText = "SELECT DISTINCT date FROM key_stats ORDER BY date DESC;";
            using var reader = cmd.ExecuteReader();
            while (reader.Read())
            {
                dates.Add(reader.GetString(0));
            }
            return dates;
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
                cmd.CommandText = $"SELECT date, slot, key_code, count FROM key_stats WHERE date IN ({placeholders}) ORDER BY date DESC, slot ASC, count DESC;";
            }
            else
            {
                cmd.CommandText = "SELECT date, slot, key_code, count FROM key_stats ORDER BY date DESC, slot ASC, count DESC;";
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
        var payload = new Dictionary<string, object?>
        {
            ["dates_filter"] = dates ?? (IReadOnlyList<string>)["ALL"],
            ["exported_at"] = DateTimeOffset.Now.ToString("O", CultureInfo.InvariantCulture),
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

    private (int KeyRows, int DistanceRows) MergeFromSqliteInternal(string sourceSqlitePath)
    {
        var delta = new MonitorDeltaSnapshot();
        var keyRows = 0;
        var distRows = 0;

        var csb = new SqliteConnectionStringBuilder
        {
            DataSource = sourceSqlitePath,
            Mode = SqliteOpenMode.ReadOnly
        };

        using (var src = new SqliteConnection(csb.ToString()))
        {
            src.Open();
            using (var cmd = src.CreateCommand())
            {
                cmd.CommandText = "SELECT date, slot, key_code, count FROM key_stats;";
                using var reader = cmd.ExecuteReader();
                while (reader.Read())
                {
                    delta.AddKey(reader.GetString(0), reader.GetInt32(1), reader.GetString(2), (int)reader.GetInt64(3));
                    keyRows++;
                }
            }

            using (var checkCmd = src.CreateCommand())
            {
                checkCmd.CommandText = "SELECT COUNT(1) FROM sqlite_master WHERE type='table' AND name='mouse_distance';";
                if (Convert.ToInt64(checkCmd.ExecuteScalar()) > 0)
                {
                    using var cmd = src.CreateCommand();
                    cmd.CommandText = "SELECT date, slot, pixels FROM mouse_distance;";
                    using var reader = cmd.ExecuteReader();
                    while (reader.Read())
                    {
                        delta.AddDistance(reader.GetString(0), reader.GetInt32(1), reader.GetDouble(2));
                        distRows++;
                    }
                }
            }
        }

        ApplySync(delta);
        return (keyRows, distRows);
    }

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
