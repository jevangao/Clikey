import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 本地 SQLite 聚合存储（使用 macOS 系统内置 libsqlite3，零外部依赖）
///
/// Schema v2 跨设备幂等架构：
/// - 每台设备拥有唯一 `device_id`，本机统计写入 `device_key_stats` / `device_mouse_distance`，
///   同时维护兼容汇总表 `key_stats` / `mouse_distance` 以便向下兼容旧版读取。
/// - 跨设备合并（导入外部 `clikey.sqlite` 或共享目录 `clikey-device-*.json`）均按
///   `(device_id, date, slot, key_code)` 采用 `MAX(count, excluded.count)` 幂等合并，
///   重复导入/同步任意次数绝不翻倍。
final class StatsDatabase: @unchecked Sendable {
    let databaseURL: URL
    private let queue = DispatchQueue(label: "com.clikey.stats-database", qos: .utility)
    private var db: OpaquePointer?

    private var cachedDeviceId: String = ""
    private var cachedDeviceName: String = ""

    var localDeviceId: String {
        queue.sync { cachedDeviceId }
    }

    var localDeviceName: String {
        queue.sync { cachedDeviceName }
    }

    init(customURL: URL? = nil, deviceIdOverride: String? = nil, deviceNameOverride: String? = nil) {
        if let customURL {
            self.databaseURL = customURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            let dir = appSupport.appendingPathComponent("Clikey", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.databaseURL = dir.appendingPathComponent("clikey.sqlite")
        }

        queue.sync {
            openAndMigrate(deviceIdOverride: deviceIdOverride, deviceNameOverride: deviceNameOverride)
        }
    }

    deinit {
        queue.sync {
            if let db {
                sqlite3_close(db)
                self.db = nil
            }
        }
    }

    // MARK: - 写入增量

    /// 异步批量写入内存增量
    func apply(delta: MonitorDeltaSnapshot) async {
        guard !delta.isEmpty else { return }
        await withCheckedContinuation { continuation in
            queue.async {
                self.applyInternal(delta: delta)
                continuation.resume()
            }
        }
    }

    /// 同步批量写入（专用于应用退出 / 系统休眠前的紧急刷盘，确保不丢数据）
    func applySync(delta: MonitorDeltaSnapshot) {
        guard !delta.isEmpty else { return }
        queue.sync {
            self.applyInternal(delta: delta)
        }
    }

    // MARK: - 查询汇总

    /// 查询指定日期集合的统计汇总；dates 为 nil 时查询全部历史（聚合所有已整合设备）
    func fetchSummary(dates: [String]?) async -> UsageSummary {
        await withCheckedContinuation { continuation in
            queue.async {
                let summary = self.fetchSummaryInternal(dates: dates)
                continuation.resume(returning: summary)
            }
        }
    }

    /// 查询存在记录的日期列表（降序）
    func fetchAvailableDates() async -> [String] {
        await withCheckedContinuation { continuation in
            queue.async {
                let dates = self.fetchAvailableDatesInternal()
                continuation.resume(returning: dates)
            }
        }
    }

    /// 查询每日汇总统计（用于年度 365 天活跃热力图与多日按天趋势图）
    func fetchDailyTotals(sinceDate: String? = nil) async -> [DailyTotalStat] {
        await withCheckedContinuation { continuation in
            queue.async {
                let rows = self.fetchDailyTotalsInternal(sinceDate: sinceDate)
                continuation.resume(returning: rows)
            }
        }
    }

    /// 查询所有已整合设备信息
    func fetchSyncedDevices() async -> [SyncedDeviceInfo] {
        await withCheckedContinuation { continuation in
            queue.async {
                let devices = self.fetchSyncedDevicesInternal()
                continuation.resume(returning: devices)
            }
        }
    }

    /// 更新本机自定义设备显示名
    func updateLocalDeviceName(_ newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await withCheckedContinuation { continuation in
            queue.async {
                self.cachedDeviceName = trimmed
                self.setMeta("device_name", value: trimmed)
                self.upsertSyncedDevice(
                    deviceId: self.cachedDeviceId,
                    deviceName: trimmed,
                    platform: "macos",
                    syncedAt: Self.isoNow()
                )
                continuation.resume()
            }
        }
    }

    // MARK: - 跨设备幂等合并与零服务器目录同步

    /// 从另一份 clikey.sqlite（macOS 或 Windows，v1 或 v2 均兼容）幂等合并导入历史统计
    func mergeFromSQLite(url: URL) async throws -> CrossDeviceSyncReport {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let report = try self.mergeFromSQLiteInternal(url: url)
                    continuation.resume(returning: report)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 与共享云盘目录（iCloud Drive / OneDrive / Dropbox / Syncthing）执行零冲突双向幂等同步：
    /// 1. 原子写入本机专属 `clikey-device-<deviceId>.json`
    /// 2. 扫描并幂等合并目录中其他设备的 `clikey-device-*.json`
    func syncWithDirectory(url: URL) async throws -> CrossDeviceSyncReport {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let report = try self.syncWithDirectoryInternal(url: url)
                    continuation.resume(returning: report)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 导出本机专属同步快照（供测试或手动交换）
    func exportLocalDeviceSnapshot() async -> DeviceSyncSnapshot {
        await withCheckedContinuation { continuation in
            queue.async {
                let snap = self.buildLocalDeviceSnapshotInternal()
                continuation.resume(returning: snap)
            }
        }
    }

    /// 幂等导入一份设备快照
    func importDeviceSnapshot(_ snapshot: DeviceSyncSnapshot) async -> (keyRows: Int, distRows: Int) {
        await withCheckedContinuation { continuation in
            queue.async {
                let res = self.importDeviceSnapshotInternal(snapshot)
                continuation.resume(returning: res)
            }
        }
    }

    // MARK: - 导出与清理

    func exportCSV(dates: [String]?) async -> String {
        await withCheckedContinuation { continuation in
            queue.async {
                let csv = self.exportCSVInternal(dates: dates)
                continuation.resume(returning: csv)
            }
        }
    }

    func exportJSON(dates: [String]?) async -> Data {
        await withCheckedContinuation { continuation in
            queue.async {
                let data = self.exportJSONInternal(dates: dates)
                continuation.resume(returning: data)
            }
        }
    }

    func clearAllData() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.executeSQL("""
                DELETE FROM key_stats;
                DELETE FROM mouse_distance;
                DELETE FROM device_key_stats;
                DELETE FROM device_mouse_distance;
                DELETE FROM synced_devices;
                VACUUM;
                """)
                self.upsertSyncedDevice(
                    deviceId: self.cachedDeviceId,
                    deviceName: self.cachedDeviceName,
                    platform: "macos",
                    syncedAt: Self.isoNow()
                )
                continuation.resume()
            }
        }
    }

    func clearData(forDate date: String) async {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let db = self.db else {
                    continuation.resume()
                    return
                }
                for sql in [
                    "DELETE FROM key_stats WHERE date = ?;",
                    "DELETE FROM mouse_distance WHERE date = ?;",
                    "DELETE FROM device_key_stats WHERE date = ?;",
                    "DELETE FROM device_mouse_distance WHERE date = ?;"
                ] {
                    var stmt: OpaquePointer?
                    if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(stmt, 1, date, -1, SQLITE_TRANSIENT)
                        sqlite3_step(stmt)
                    }
                    sqlite3_finalize(stmt)
                }
                continuation.resume()
            }
        }
    }

    // MARK: - 内部 SQLite 实现（均在 queue 上执行）

    private func openAndMigrate(deviceIdOverride: String?, deviceNameOverride: String?) {
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databaseURL.path, &db, flags, nil) == SQLITE_OK else {
            return
        }

        executeSQL("""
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
        """)

        // 1. 初始化或读取本机唯一 device_id / device_name
        let existingId = getMeta("device_id")
        let resolvedId: String
        if let deviceIdOverride, !deviceIdOverride.isEmpty {
            resolvedId = deviceIdOverride
            setMeta("device_id", value: resolvedId)
        } else if let existingId, !existingId.isEmpty {
            resolvedId = existingId
        } else {
            resolvedId = UUID().uuidString.lowercased()
            setMeta("device_id", value: resolvedId)
        }
        cachedDeviceId = resolvedId

        let defaultName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let resolvedName: String
        if let deviceNameOverride, !deviceNameOverride.isEmpty {
            resolvedName = deviceNameOverride
            setMeta("device_name", value: resolvedName)
        } else if let existingName = getMeta("device_name"), !existingName.isEmpty {
            resolvedName = existingName
        } else {
            resolvedName = defaultName
            setMeta("device_name", value: resolvedName)
        }
        cachedDeviceName = resolvedName
        setMeta("platform", value: "macos")

        // 2. 将 v1 旧表历史记录无损迁移到 device_key_stats / device_mouse_distance
        if getMeta("migrated_v2") != "1" {
            migrateV1ToV2(localDeviceId: resolvedId)
            setMeta("migrated_v2", value: "1")
            setMeta("schema_version", value: "2")
        }

        upsertSyncedDevice(
            deviceId: resolvedId,
            deviceName: resolvedName,
            platform: "macos",
            syncedAt: Self.isoNow()
        )
    }

    private func migrateV1ToV2(localDeviceId: String) {
        guard let db else { return }
        guard executeSQL("BEGIN IMMEDIATE TRANSACTION;") else { return }

        let keyMigrateSQL = """
        INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
        SELECT ?, date, slot, key_code, count FROM key_stats WHERE count > 0
        ON CONFLICT(device_id, date, slot, key_code)
        DO UPDATE SET count = MAX(count, excluded.count);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, keyMigrateSQL, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, localDeviceId, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)

        let distMigrateSQL = """
        INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
        SELECT ?, date, slot, pixels FROM mouse_distance WHERE pixels > 0
        ON CONFLICT(device_id, date, slot)
        DO UPDATE SET pixels = MAX(pixels, excluded.pixels);
        """
        var distStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, distMigrateSQL, -1, &distStmt, nil) == SQLITE_OK {
            sqlite3_bind_text(distStmt, 1, localDeviceId, -1, SQLITE_TRANSIENT)
            sqlite3_step(distStmt)
        }
        sqlite3_finalize(distStmt)

        executeSQL("COMMIT;")
    }

    private func getMeta(_ key: String) -> String? {
        guard let db else { return nil }
        let sql = "SELECT value FROM device_meta WHERE key = ?;"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: ptr)
    }

    private func setMeta(_ key: String, value: String) {
        guard let db else { return }
        let sql = """
        INSERT INTO device_meta (key, value) VALUES (?, ?)
        ON CONFLICT(key) DO UPDATE SET value = excluded.value;
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, value, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
    }

    private func upsertSyncedDevice(deviceId: String, deviceName: String, platform: String, syncedAt: String) {
        guard let db else { return }
        let sql = """
        INSERT INTO synced_devices (device_id, device_name, platform, last_synced_at)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(device_id) DO UPDATE SET
            device_name = excluded.device_name,
            platform = excluded.platform,
            last_synced_at = excluded.last_synced_at;
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, deviceId, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, deviceName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, platform, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, syncedAt, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
    }

    @discardableResult
    private func executeSQL(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private func applyInternal(delta: MonitorDeltaSnapshot) {
        guard let db else { return }
        guard executeSQL("BEGIN IMMEDIATE TRANSACTION;") else { return }

        let devKeySQL = """
        INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(device_id, date, slot, key_code)
        DO UPDATE SET count = count + excluded.count;
        """
        let legacyKeySQL = """
        INSERT INTO key_stats (date, slot, key_code, count)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(date, slot, key_code)
        DO UPDATE SET count = count + excluded.count;
        """

        if !delta.keyDeltas.isEmpty {
            var devStmt: OpaquePointer?
            var legacyStmt: OpaquePointer?
            let devOk = sqlite3_prepare_v2(db, devKeySQL, -1, &devStmt, nil) == SQLITE_OK
            let legOk = sqlite3_prepare_v2(db, legacyKeySQL, -1, &legacyStmt, nil) == SQLITE_OK
            for (bucket, count) in delta.keyDeltas where count > 0 {
                if devOk {
                    sqlite3_reset(devStmt)
                    sqlite3_clear_bindings(devStmt)
                    sqlite3_bind_text(devStmt, 1, cachedDeviceId, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(devStmt, 2, bucket.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(devStmt, 3, Int32(bucket.slot))
                    sqlite3_bind_text(devStmt, 4, bucket.keyCode, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(devStmt, 5, Int64(count))
                    sqlite3_step(devStmt)
                }
                if legOk {
                    sqlite3_reset(legacyStmt)
                    sqlite3_clear_bindings(legacyStmt)
                    sqlite3_bind_text(legacyStmt, 1, bucket.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(legacyStmt, 2, Int32(bucket.slot))
                    sqlite3_bind_text(legacyStmt, 3, bucket.keyCode, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(legacyStmt, 4, Int64(count))
                    sqlite3_step(legacyStmt)
                }
            }
            sqlite3_finalize(devStmt)
            sqlite3_finalize(legacyStmt)
        }

        let devDistSQL = """
        INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(device_id, date, slot)
        DO UPDATE SET pixels = pixels + excluded.pixels;
        """
        let legacyDistSQL = """
        INSERT INTO mouse_distance (date, slot, pixels)
        VALUES (?, ?, ?)
        ON CONFLICT(date, slot)
        DO UPDATE SET pixels = pixels + excluded.pixels;
        """

        if !delta.distanceDeltas.isEmpty {
            var devStmt: OpaquePointer?
            var legacyStmt: OpaquePointer?
            let devOk = sqlite3_prepare_v2(db, devDistSQL, -1, &devStmt, nil) == SQLITE_OK
            let legOk = sqlite3_prepare_v2(db, legacyDistSQL, -1, &legacyStmt, nil) == SQLITE_OK
            for (bucket, pixels) in delta.distanceDeltas where pixels > 0 {
                if devOk {
                    sqlite3_reset(devStmt)
                    sqlite3_clear_bindings(devStmt)
                    sqlite3_bind_text(devStmt, 1, cachedDeviceId, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(devStmt, 2, bucket.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(devStmt, 3, Int32(bucket.slot))
                    sqlite3_bind_double(devStmt, 4, pixels)
                    sqlite3_step(devStmt)
                }
                if legOk {
                    sqlite3_reset(legacyStmt)
                    sqlite3_clear_bindings(legacyStmt)
                    sqlite3_bind_text(legacyStmt, 1, bucket.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(legacyStmt, 2, Int32(bucket.slot))
                    sqlite3_bind_double(legacyStmt, 3, pixels)
                    sqlite3_step(legacyStmt)
                }
            }
            sqlite3_finalize(devStmt)
            sqlite3_finalize(legacyStmt)
        }

        upsertSyncedDevice(
            deviceId: cachedDeviceId,
            deviceName: cachedDeviceName,
            platform: "macos",
            syncedAt: Self.isoNow()
        )

        executeSQL("COMMIT;")
    }

    private func fetchSummaryInternal(dates: [String]?) -> UsageSummary {
        guard let db else { return .empty }
        if let dates, dates.isEmpty { return .empty }

        var keyCounts: [String: Int] = [:]
        var mouseLeft = 0
        var mouseRight = 0
        var mouseMiddle = 0
        var mouseOther = 0
        var mouseScroll = 0
        var slotKeyboard = Array(repeating: 0, count: 48)
        var slotMouse = Array(repeating: 0, count: 48)
        var slotPixels = Array(repeating: 0.0, count: 48)
        var keySlotCounts: [String: [Int: Int]] = [:]

        // 1. 跨设备聚合查询 device_key_stats
        let keyQuery: String
        if let dates {
            let placeholders = Array(repeating: "?", count: dates.count).joined(separator: ",")
            keyQuery = "SELECT slot, key_code, SUM(count) FROM device_key_stats WHERE date IN (\(placeholders)) GROUP BY slot, key_code;"
        } else {
            keyQuery = "SELECT slot, key_code, SUM(count) FROM device_key_stats GROUP BY slot, key_code;"
        }

        var keyStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, keyQuery, -1, &keyStmt, nil) == SQLITE_OK {
            if let dates {
                for (idx, d) in dates.enumerated() {
                    sqlite3_bind_text(keyStmt, Int32(idx + 1), d, -1, SQLITE_TRANSIENT)
                }
            }
            while sqlite3_step(keyStmt) == SQLITE_ROW {
                let slot = Int(sqlite3_column_int(keyStmt, 0))
                guard let cStr = sqlite3_column_text(keyStmt, 1) else { continue }
                let keyCode = String(cString: cStr)
                let count = Int(sqlite3_column_int64(keyStmt, 2))
                guard count > 0, (0..<48).contains(slot) else { continue }

                if EventKey.isMouseKey(keyCode) {
                    slotMouse[slot] += count
                    switch keyCode {
                    case EventKey.leftClick: mouseLeft += count
                    case EventKey.rightClick: mouseRight += count
                    case EventKey.middleClick: mouseMiddle += count
                    case EventKey.otherClick: mouseOther += count
                    case EventKey.scroll: mouseScroll += count
                    default: break
                    }
                } else {
                    slotKeyboard[slot] += count
                    keyCounts[keyCode, default: 0] += count
                    keySlotCounts[keyCode, default: [:]][slot, default: 0] += count
                }
            }
        }
        sqlite3_finalize(keyStmt)

        // 2. 跨设备聚合查询 device_mouse_distance
        let distQuery: String
        if let dates {
            let placeholders = Array(repeating: "?", count: dates.count).joined(separator: ",")
            distQuery = "SELECT slot, SUM(pixels) FROM device_mouse_distance WHERE date IN (\(placeholders)) GROUP BY slot;"
        } else {
            distQuery = "SELECT slot, SUM(pixels) FROM device_mouse_distance GROUP BY slot;"
        }

        var totalPixels = 0.0
        var distStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, distQuery, -1, &distStmt, nil) == SQLITE_OK {
            if let dates {
                for (idx, d) in dates.enumerated() {
                    sqlite3_bind_text(distStmt, Int32(idx + 1), d, -1, SQLITE_TRANSIENT)
                }
            }
            while sqlite3_step(distStmt) == SQLITE_ROW {
                let slot = Int(sqlite3_column_int(distStmt, 0))
                let px = sqlite3_column_double(distStmt, 1)
                if (0..<48).contains(slot), px > 0 {
                    slotPixels[slot] += px
                    totalPixels += px
                }
            }
        }
        sqlite3_finalize(distStmt)

        let buckets = (0..<48).map { slot in
            TimeBucketStat(
                id: slot,
                index: slot,
                label: DateSlotHelper.halfHourLabel(slot),
                keyboardCount: slotKeyboard[slot],
                mouseCount: slotMouse[slot],
                mousePixels: slotPixels[slot]
            )
        }

        return UsageSummary(
            keyCounts: keyCounts,
            mouseLeftClicks: mouseLeft,
            mouseRightClicks: mouseRight,
            mouseMiddleClicks: mouseMiddle,
            mouseOtherClicks: mouseOther,
            mouseScrolls: mouseScroll,
            mouseDistancePixels: totalPixels,
            halfHourBuckets: buckets,
            keySlotCounts: keySlotCounts
        )
    }

    private func fetchAvailableDatesInternal() -> [String] {
        guard let db else { return [] }
        let sql = "SELECT DISTINCT date FROM device_key_stats ORDER BY date DESC;"
        var stmt: OpaquePointer?
        var results: [String] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let cStr = sqlite3_column_text(stmt, 0) {
                    results.append(String(cString: cStr))
                }
            }
        }
        sqlite3_finalize(stmt)
        return results
    }

    private func fetchDailyTotalsInternal(sinceDate: String?) -> [DailyTotalStat] {
        guard let db else { return [] }

        var kbByDate: [String: Int] = [:]
        var msByDate: [String: Int] = [:]
        var pxByDate: [String: Double] = [:]

        let keySQL: String
        if sinceDate != nil {
            keySQL = "SELECT date, key_code, SUM(count) FROM device_key_stats WHERE date >= ? GROUP BY date, key_code;"
        } else {
            keySQL = "SELECT date, key_code, SUM(count) FROM device_key_stats GROUP BY date, key_code;"
        }

        var keyStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, keySQL, -1, &keyStmt, nil) == SQLITE_OK {
            if let sinceDate {
                sqlite3_bind_text(keyStmt, 1, sinceDate, -1, SQLITE_TRANSIENT)
            }
            while sqlite3_step(keyStmt) == SQLITE_ROW {
                guard let datePtr = sqlite3_column_text(keyStmt, 0),
                      let keyPtr = sqlite3_column_text(keyStmt, 1) else { continue }
                let date = String(cString: datePtr)
                let keyCode = String(cString: keyPtr)
                let count = Int(sqlite3_column_int64(keyStmt, 2))
                guard count > 0 else { continue }
                if EventKey.isMouseKey(keyCode) {
                    msByDate[date, default: 0] += count
                } else {
                    kbByDate[date, default: 0] += count
                }
            }
        }
        sqlite3_finalize(keyStmt)

        let distSQL: String
        if sinceDate != nil {
            distSQL = "SELECT date, SUM(pixels) FROM device_mouse_distance WHERE date >= ? GROUP BY date;"
        } else {
            distSQL = "SELECT date, SUM(pixels) FROM device_mouse_distance GROUP BY date;"
        }
        var distStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, distSQL, -1, &distStmt, nil) == SQLITE_OK {
            if let sinceDate {
                sqlite3_bind_text(distStmt, 1, sinceDate, -1, SQLITE_TRANSIENT)
            }
            while sqlite3_step(distStmt) == SQLITE_ROW {
                guard let datePtr = sqlite3_column_text(distStmt, 0) else { continue }
                let date = String(cString: datePtr)
                let px = sqlite3_column_double(distStmt, 1)
                if px > 0 { pxByDate[date] = px }
            }
        }
        sqlite3_finalize(distStmt)

        let allDates = Set(kbByDate.keys).union(msByDate.keys).union(pxByDate.keys).sorted()
        return allDates.map { date in
            DailyTotalStat(
                date: date,
                keyboardCount: kbByDate[date] ?? 0,
                mouseCount: msByDate[date] ?? 0,
                mousePixels: pxByDate[date] ?? 0
            )
        }
    }

    private func fetchSyncedDevicesInternal() -> [SyncedDeviceInfo] {
        guard let db else { return [] }
        let sql = "SELECT device_id, device_name, platform, last_synced_at FROM synced_devices ORDER BY last_synced_at DESC;"
        var stmt: OpaquePointer?
        var list: [SyncedDeviceInfo] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let idPtr = sqlite3_column_text(stmt, 0),
                      let namePtr = sqlite3_column_text(stmt, 1),
                      let platPtr = sqlite3_column_text(stmt, 2),
                      let syncPtr = sqlite3_column_text(stmt, 3) else { continue }
                list.append(SyncedDeviceInfo(
                    deviceId: String(cString: idPtr),
                    deviceName: String(cString: namePtr),
                    platform: String(cString: platPtr),
                    lastSyncedAt: String(cString: syncPtr)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return list
    }

    // MARK: - 跨设备幂等合并实现

    private func mergeFromSQLiteInternal(url: URL) throws -> CrossDeviceSyncReport {
        var srcDb: OpaquePointer?
        guard sqlite3_open_v2(url.path, &srcDb, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let src = srcDb else {
            throw NSError(domain: "ClikeySync", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法打开所选 SQLite 数据库文件"])
        }
        defer { sqlite3_close(src) }

        let hasV2Table = tableExists(in: src, tableName: "device_key_stats")
        var affectedDates = Set<String>()
        var importedDeviceIds = Set<String>()
        var mergedKeys = 0
        var mergedDists = 0

        guard let dst = self.db, executeSQL("BEGIN IMMEDIATE TRANSACTION;") else {
            throw NSError(domain: "ClikeySync", code: 2, userInfo: [NSLocalizedDescriptionKey: "本地数据库不可用"])
        }

        let upsertKeySQL = """
        INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(device_id, date, slot, key_code)
        DO UPDATE SET count = MAX(count, excluded.count);
        """
        let upsertDistSQL = """
        INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(device_id, date, slot)
        DO UPDATE SET pixels = MAX(pixels, excluded.pixels);
        """

        var dstKeyStmt: OpaquePointer?
        var dstDistStmt: OpaquePointer?
        sqlite3_prepare_v2(dst, upsertKeySQL, -1, &dstKeyStmt, nil)
        sqlite3_prepare_v2(dst, upsertDistSQL, -1, &dstDistStmt, nil)
        defer {
            sqlite3_finalize(dstKeyStmt)
            sqlite3_finalize(dstDistStmt)
        }

        if hasV2Table {
            // 读取外部 v2 库的设备元数据
            var deviceMetaMap: [String: (name: String, platform: String, syncedAt: String)] = [:]
            if tableExists(in: src, tableName: "synced_devices") {
                var devStmt: OpaquePointer?
                if sqlite3_prepare_v2(src, "SELECT device_id, device_name, platform, last_synced_at FROM synced_devices;", -1, &devStmt, nil) == SQLITE_OK {
                    while sqlite3_step(devStmt) == SQLITE_ROW {
                        guard let idPtr = sqlite3_column_text(devStmt, 0),
                              let namePtr = sqlite3_column_text(devStmt, 1),
                              let platPtr = sqlite3_column_text(devStmt, 2),
                              let syncPtr = sqlite3_column_text(devStmt, 3) else { continue }
                        let id = String(cString: idPtr)
                        deviceMetaMap[id] = (String(cString: namePtr), String(cString: platPtr), String(cString: syncPtr))
                    }
                }
                sqlite3_finalize(devStmt)
            }

            var srcKeyStmt: OpaquePointer?
            if sqlite3_prepare_v2(src, "SELECT device_id, date, slot, key_code, count FROM device_key_stats WHERE count > 0;", -1, &srcKeyStmt, nil) == SQLITE_OK {
                while sqlite3_step(srcKeyStmt) == SQLITE_ROW {
                    guard let devPtr = sqlite3_column_text(srcKeyStmt, 0),
                          let datePtr = sqlite3_column_text(srcKeyStmt, 1),
                          let keyPtr = sqlite3_column_text(srcKeyStmt, 3) else { continue }
                    let devId = String(cString: devPtr)
                    let date = String(cString: datePtr)
                    let slot = Int(sqlite3_column_int(srcKeyStmt, 2))
                    let keyCode = String(cString: keyPtr)
                    let count = Int(sqlite3_column_int64(srcKeyStmt, 4))
                    guard count > 0, (0..<48).contains(slot) else { continue }

                    sqlite3_reset(dstKeyStmt)
                    sqlite3_clear_bindings(dstKeyStmt)
                    sqlite3_bind_text(dstKeyStmt, 1, devId, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(dstKeyStmt, 2, date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(dstKeyStmt, 3, Int32(slot))
                    sqlite3_bind_text(dstKeyStmt, 4, keyCode, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(dstKeyStmt, 5, Int64(count))
                    sqlite3_step(dstKeyStmt)

                    affectedDates.insert(date)
                    importedDeviceIds.insert(devId)
                    mergedKeys += 1
                }
            }
            sqlite3_finalize(srcKeyStmt)

            if tableExists(in: src, tableName: "device_mouse_distance") {
                var srcDistStmt: OpaquePointer?
                if sqlite3_prepare_v2(src, "SELECT device_id, date, slot, pixels FROM device_mouse_distance WHERE pixels > 0;", -1, &srcDistStmt, nil) == SQLITE_OK {
                    while sqlite3_step(srcDistStmt) == SQLITE_ROW {
                        guard let devPtr = sqlite3_column_text(srcDistStmt, 0),
                              let datePtr = sqlite3_column_text(srcDistStmt, 1) else { continue }
                        let devId = String(cString: devPtr)
                        let date = String(cString: datePtr)
                        let slot = Int(sqlite3_column_int(srcDistStmt, 2))
                        let px = sqlite3_column_double(srcDistStmt, 3)
                        guard px > 0, (0..<48).contains(slot) else { continue }

                        sqlite3_reset(dstDistStmt)
                        sqlite3_clear_bindings(dstDistStmt)
                        sqlite3_bind_text(dstDistStmt, 1, devId, -1, SQLITE_TRANSIENT)
                        sqlite3_bind_text(dstDistStmt, 2, date, -1, SQLITE_TRANSIENT)
                        sqlite3_bind_int(dstDistStmt, 3, Int32(slot))
                        sqlite3_bind_double(dstDistStmt, 4, px)
                        sqlite3_step(dstDistStmt)

                        affectedDates.insert(date)
                        importedDeviceIds.insert(devId)
                        mergedDists += 1
                    }
                }
                sqlite3_finalize(srcDistStmt)
            }

            let nowIso = Self.isoNow()
            for devId in importedDeviceIds where devId != cachedDeviceId {
                let info = deviceMetaMap[devId]
                upsertSyncedDevice(
                    deviceId: devId,
                    deviceName: info?.name ?? "外部设备 (\(devId.prefix(6)))",
                    platform: info?.platform ?? "unknown",
                    syncedAt: nowIso
                )
            }
        } else {
            // 外部 v1 旧版 SQLite：生成确定性 device_id（同一旧库多次导入依然幂等不翻倍）
            let legacyDeviceId = deriveStableLegacyDeviceId(url: url, src: src)
            var srcKeyStmt: OpaquePointer?
            if sqlite3_prepare_v2(src, "SELECT date, slot, key_code, count FROM key_stats WHERE count > 0;", -1, &srcKeyStmt, nil) == SQLITE_OK {
                while sqlite3_step(srcKeyStmt) == SQLITE_ROW {
                    guard let datePtr = sqlite3_column_text(srcKeyStmt, 0),
                          let keyPtr = sqlite3_column_text(srcKeyStmt, 2) else { continue }
                    let date = String(cString: datePtr)
                    let slot = Int(sqlite3_column_int(srcKeyStmt, 1))
                    let keyCode = String(cString: keyPtr)
                    let count = Int(sqlite3_column_int64(srcKeyStmt, 3))
                    guard count > 0, (0..<48).contains(slot) else { continue }

                    sqlite3_reset(dstKeyStmt)
                    sqlite3_clear_bindings(dstKeyStmt)
                    sqlite3_bind_text(dstKeyStmt, 1, legacyDeviceId, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(dstKeyStmt, 2, date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(dstKeyStmt, 3, Int32(slot))
                    sqlite3_bind_text(dstKeyStmt, 4, keyCode, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(dstKeyStmt, 5, Int64(count))
                    sqlite3_step(dstKeyStmt)

                    affectedDates.insert(date)
                    importedDeviceIds.insert(legacyDeviceId)
                    mergedKeys += 1
                }
            }
            sqlite3_finalize(srcKeyStmt)

            if tableExists(in: src, tableName: "mouse_distance") {
                var srcDistStmt: OpaquePointer?
                if sqlite3_prepare_v2(src, "SELECT date, slot, pixels FROM mouse_distance WHERE pixels > 0;", -1, &srcDistStmt, nil) == SQLITE_OK {
                    while sqlite3_step(srcDistStmt) == SQLITE_ROW {
                        guard let datePtr = sqlite3_column_text(srcDistStmt, 0) else { continue }
                        let date = String(cString: datePtr)
                        let slot = Int(sqlite3_column_int(srcDistStmt, 1))
                        let px = sqlite3_column_double(srcDistStmt, 2)
                        guard px > 0, (0..<48).contains(slot) else { continue }

                        sqlite3_reset(dstDistStmt)
                        sqlite3_clear_bindings(dstDistStmt)
                        sqlite3_bind_text(dstDistStmt, 1, legacyDeviceId, -1, SQLITE_TRANSIENT)
                        sqlite3_bind_text(dstDistStmt, 2, date, -1, SQLITE_TRANSIENT)
                        sqlite3_bind_int(dstDistStmt, 3, Int32(slot))
                        sqlite3_bind_double(dstDistStmt, 4, px)
                        sqlite3_step(dstDistStmt)

                        affectedDates.insert(date)
                        importedDeviceIds.insert(legacyDeviceId)
                        mergedDists += 1
                    }
                }
                sqlite3_finalize(srcDistStmt)
            }

            if !importedDeviceIds.isEmpty {
                upsertSyncedDevice(
                    deviceId: legacyDeviceId,
                    deviceName: url.deletingPathExtension().lastPathComponent,
                    platform: "external",
                    syncedAt: Self.isoNow()
                )
            }
        }

        rebuildLegacyAggregatesLocked(for: affectedDates)
        executeSQL("COMMIT;")

        let remoteCount = importedDeviceIds.filter { $0 != cachedDeviceId }.count
        return CrossDeviceSyncReport(
            importedDevices: max(remoteCount, importedDeviceIds.isEmpty ? 0 : 1),
            mergedKeyRows: mergedKeys,
            mergedDistanceRows: mergedDists,
            exportedOwnSnapshot: false
        )
    }

    private func syncWithDirectoryInternal(url: URL) throws -> CrossDeviceSyncReport {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }

        // 1. 导出本机专属快照并原子写入（零云盘冲突）
        let ownSnapshot = buildLocalDeviceSnapshotInternal()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let ownData = try encoder.encode(ownSnapshot)

        let ownFileURL = url.appendingPathComponent("clikey-device-\(cachedDeviceId).json")
        let tempFileURL = url.appendingPathComponent(".clikey-device-\(cachedDeviceId).tmp")
        try ownData.write(to: tempFileURL, options: .atomic)
        if fm.fileExists(atPath: ownFileURL.path) {
            _ = try fm.replaceItemAt(ownFileURL, withItemAt: tempFileURL)
        } else {
            try fm.moveItem(at: tempFileURL, to: ownFileURL)
        }

        // 2. 扫描目录内其他设备的同步快照文件并幂等合并
        let files = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        let decoder = JSONDecoder()
        var importedDevices = 0
        var totalKeyRows = 0
        var totalDistRows = 0

        for file in files {
            let name = file.lastPathComponent
            guard name.hasPrefix("clikey-device-"), name.hasSuffix(".json") else { continue }
            guard let data = try? Data(contentsOf: file),
                  let snap = try? decoder.decode(DeviceSyncSnapshot.self, from: data) else { continue }
            guard snap.deviceId != cachedDeviceId, !snap.deviceId.isEmpty else { continue }

            let (kRows, dRows) = importDeviceSnapshotInternal(snap)
            importedDevices += 1
            totalKeyRows += kRows
            totalDistRows += dRows
        }

        return CrossDeviceSyncReport(
            importedDevices: importedDevices,
            mergedKeyRows: totalKeyRows,
            mergedDistanceRows: totalDistRows,
            exportedOwnSnapshot: true
        )
    }

    private func buildLocalDeviceSnapshotInternal() -> DeviceSyncSnapshot {
        guard let db else {
            return DeviceSyncSnapshot(
                formatVersion: 1,
                deviceId: cachedDeviceId,
                deviceName: cachedDeviceName,
                platform: "macos",
                exportedAt: Self.isoNow(),
                keyStats: [],
                mouseDistance: []
            )
        }

        var keys: [DeviceSyncSnapshot.KeyRecord] = []
        var keyStmt: OpaquePointer?
        let keySQL = "SELECT date, slot, key_code, count FROM device_key_stats WHERE device_id = ? AND count > 0 ORDER BY date ASC, slot ASC, key_code ASC;"
        if sqlite3_prepare_v2(db, keySQL, -1, &keyStmt, nil) == SQLITE_OK {
            sqlite3_bind_text(keyStmt, 1, cachedDeviceId, -1, SQLITE_TRANSIENT)
            while sqlite3_step(keyStmt) == SQLITE_ROW {
                guard let datePtr = sqlite3_column_text(keyStmt, 0),
                      let keyPtr = sqlite3_column_text(keyStmt, 2) else { continue }
                keys.append(DeviceSyncSnapshot.KeyRecord(
                    date: String(cString: datePtr),
                    slot: Int(sqlite3_column_int(keyStmt, 1)),
                    keyCode: String(cString: keyPtr),
                    count: Int(sqlite3_column_int64(keyStmt, 3))
                ))
            }
        }
        sqlite3_finalize(keyStmt)

        var dists: [DeviceSyncSnapshot.DistanceRecord] = []
        var distStmt: OpaquePointer?
        let distSQL = "SELECT date, slot, pixels FROM device_mouse_distance WHERE device_id = ? AND pixels > 0 ORDER BY date ASC, slot ASC;"
        if sqlite3_prepare_v2(db, distSQL, -1, &distStmt, nil) == SQLITE_OK {
            sqlite3_bind_text(distStmt, 1, cachedDeviceId, -1, SQLITE_TRANSIENT)
            while sqlite3_step(distStmt) == SQLITE_ROW {
                guard let datePtr = sqlite3_column_text(distStmt, 0) else { continue }
                dists.append(DeviceSyncSnapshot.DistanceRecord(
                    date: String(cString: datePtr),
                    slot: Int(sqlite3_column_int(distStmt, 1)),
                    pixels: sqlite3_column_double(distStmt, 2)
                ))
            }
        }
        sqlite3_finalize(distStmt)

        return DeviceSyncSnapshot(
            formatVersion: 1,
            deviceId: cachedDeviceId,
            deviceName: cachedDeviceName,
            platform: "macos",
            exportedAt: Self.isoNow(),
            keyStats: keys,
            mouseDistance: dists
        )
    }

    private func importDeviceSnapshotInternal(_ snapshot: DeviceSyncSnapshot) -> (Int, Int) {
        guard let db, !snapshot.deviceId.isEmpty else { return (0, 0) }
        guard executeSQL("BEGIN IMMEDIATE TRANSACTION;") else { return (0, 0) }

        var affectedDates = Set<String>()
        var keyRows = 0
        var distRows = 0

        let upsertKeySQL = """
        INSERT INTO device_key_stats (device_id, date, slot, key_code, count)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(device_id, date, slot, key_code)
        DO UPDATE SET count = MAX(count, excluded.count);
        """
        if !snapshot.keyStats.isEmpty {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, upsertKeySQL, -1, &stmt, nil) == SQLITE_OK {
                for rec in snapshot.keyStats where rec.count > 0 && (0..<48).contains(rec.slot) {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, snapshot.deviceId, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 2, rec.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 3, Int32(rec.slot))
                    sqlite3_bind_text(stmt, 4, rec.keyCode, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(stmt, 5, Int64(rec.count))
                    sqlite3_step(stmt)
                    affectedDates.insert(rec.date)
                    keyRows += 1
                }
            }
            sqlite3_finalize(stmt)
        }

        let upsertDistSQL = """
        INSERT INTO device_mouse_distance (device_id, date, slot, pixels)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(device_id, date, slot)
        DO UPDATE SET pixels = MAX(pixels, excluded.pixels);
        """
        if !snapshot.mouseDistance.isEmpty {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, upsertDistSQL, -1, &stmt, nil) == SQLITE_OK {
                for rec in snapshot.mouseDistance where rec.pixels > 0 && (0..<48).contains(rec.slot) {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, snapshot.deviceId, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 2, rec.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 3, Int32(rec.slot))
                    sqlite3_bind_double(stmt, 4, rec.pixels)
                    sqlite3_step(stmt)
                    affectedDates.insert(rec.date)
                    distRows += 1
                }
            }
            sqlite3_finalize(stmt)
        }

        upsertSyncedDevice(
            deviceId: snapshot.deviceId,
            deviceName: snapshot.deviceName.isEmpty ? "外部设备" : snapshot.deviceName,
            platform: snapshot.platform.isEmpty ? "unknown" : snapshot.platform,
            syncedAt: Self.isoNow()
        )

        rebuildLegacyAggregatesLocked(for: affectedDates)
        executeSQL("COMMIT;")
        return (keyRows, distRows)
    }

    /// 按受影响日期重建向下兼容的 `key_stats` / `mouse_distance` 汇总表（需在事务内调用）
    private func rebuildLegacyAggregatesLocked(for dates: Set<String>) {
        guard let db, !dates.isEmpty else { return }

        var delKeyStmt: OpaquePointer?
        var insKeyStmt: OpaquePointer?
        var delDistStmt: OpaquePointer?
        var insDistStmt: OpaquePointer?

        sqlite3_prepare_v2(db, "DELETE FROM key_stats WHERE date = ?;", -1, &delKeyStmt, nil)
        sqlite3_prepare_v2(db, """
            INSERT INTO key_stats (date, slot, key_code, count)
            SELECT date, slot, key_code, SUM(count)
            FROM device_key_stats
            WHERE date = ?
            GROUP BY date, slot, key_code;
            """, -1, &insKeyStmt, nil)

        sqlite3_prepare_v2(db, "DELETE FROM mouse_distance WHERE date = ?;", -1, &delDistStmt, nil)
        sqlite3_prepare_v2(db, """
            INSERT INTO mouse_distance (date, slot, pixels)
            SELECT date, slot, SUM(pixels)
            FROM device_mouse_distance
            WHERE date = ?
            GROUP BY date, slot;
            """, -1, &insDistStmt, nil)

        defer {
            sqlite3_finalize(delKeyStmt)
            sqlite3_finalize(insKeyStmt)
            sqlite3_finalize(delDistStmt)
            sqlite3_finalize(insDistStmt)
        }

        for date in dates {
            for stmt in [delKeyStmt, insKeyStmt, delDistStmt, insDistStmt] {
                guard let stmt else { continue }
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                sqlite3_bind_text(stmt, 1, date, -1, SQLITE_TRANSIENT)
                sqlite3_step(stmt)
            }
        }
    }

    private func tableExists(in database: OpaquePointer, tableName: String) -> Bool {
        let sql = "SELECT COUNT(1) FROM sqlite_master WHERE type='table' AND name=?;"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(database, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        sqlite3_bind_text(stmt, 1, tableName, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return false }
        return sqlite3_column_int(stmt, 0) > 0
    }

    private func deriveStableLegacyDeviceId(url: URL, src: OpaquePointer) -> String {
        var firstDate = "unknown"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(src, "SELECT MIN(date) FROM key_stats;", -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) {
                firstDate = String(cString: ptr)
            }
        }
        sqlite3_finalize(stmt)

        // 使用确定性 FNV-1a 64-bit 哈希，避免同一旧版文件重复导入生成不同 device_id
        let seed = "\(url.lastPathComponent)|\(firstDate)"
        var hash: UInt64 = 14695981039346656037
        for b in seed.utf8 {
            hash ^= UInt64(b)
            hash = hash &* 1099511628211
        }
        return String(format: "legacy-%016llx", hash)
    }

    private static func isoNow() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    // MARK: - CSV / JSON 导出

    private func exportCSVInternal(dates: [String]?) -> String {
        guard let db else { return "" }
        var lines = ["date,time_slot,key_code,display_name,category,count"]

        let sql: String
        if let dates, !dates.isEmpty {
            let placeholders = Array(repeating: "?", count: dates.count).joined(separator: ",")
            sql = "SELECT date, slot, key_code, SUM(count) AS total FROM device_key_stats WHERE date IN (\(placeholders)) GROUP BY date, slot, key_code ORDER BY date DESC, slot ASC, total DESC;"
        } else {
            sql = "SELECT date, slot, key_code, SUM(count) AS total FROM device_key_stats GROUP BY date, slot, key_code ORDER BY date DESC, slot ASC, total DESC;"
        }

        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if let dates, !dates.isEmpty {
                for (idx, d) in dates.enumerated() {
                    sqlite3_bind_text(stmt, Int32(idx + 1), d, -1, SQLITE_TRANSIENT)
                }
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let datePtr = sqlite3_column_text(stmt, 0),
                      let keyPtr = sqlite3_column_text(stmt, 2) else { continue }
                let date = String(cString: datePtr)
                let slot = Int(sqlite3_column_int(stmt, 1))
                let keyCode = String(cString: keyPtr)
                let count = Int(sqlite3_column_int64(stmt, 3))
                let display = EventKey.displayName(for: keyCode).replacingOccurrences(of: "\"", with: "\"\"")
                let category = EventKey.category(for: keyCode).rawValue
                lines.append("\(date),\(DateSlotHelper.halfHourLabel(slot)),\(keyCode),\"\(display)\",\(category),\(count)")
            }
        }
        sqlite3_finalize(stmt)
        return lines.joined(separator: "\n")
    }

    private func exportJSONInternal(dates: [String]?) -> Data {
        let summary = fetchSummaryInternal(dates: dates)
        let devices = fetchSyncedDevicesInternal()
        let payload: [String: Any] = [
            "exported_at": Self.isoNow(),
            "dates_filter": dates ?? ["ALL"],
            "devices": devices.map { d in
                [
                    "device_id": d.deviceId,
                    "device_name": d.deviceName,
                    "platform": d.platform,
                    "last_synced_at": d.lastSyncedAt
                ]
            },
            "totals": [
                "keyboard_keystrokes": summary.totalKeystrokes,
                "mouse_clicks": summary.totalMouseClicks,
                "mouse_left_clicks": summary.mouseLeftClicks,
                "mouse_right_clicks": summary.mouseRightClicks,
                "mouse_middle_clicks": summary.mouseMiddleClicks,
                "mouse_other_clicks": summary.mouseOtherClicks,
                "mouse_scrolls": summary.mouseScrolls,
                "mouse_distance_pixels": round(summary.mouseDistancePixels * 10) / 10
            ],
            "key_counts": summary.keyCounts,
            "hourly_distribution": summary.hourlyBuckets.map { bucket in
                [
                    "hour": bucket.label,
                    "keyboard": bucket.keyboardCount,
                    "mouse": bucket.mouseCount,
                    "mouse_pixels": round(bucket.mousePixels * 10) / 10
                ] as [String: Any]
            }
        ]

        return (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }
}
