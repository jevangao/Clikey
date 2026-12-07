import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 本地 SQLite 聚合存储（使用 macOS 系统内置 libsqlite3，零外部依赖）
///
/// 仅保存按「日期 + 30分钟槽位 + 按键标识」聚合后的累计计数与可选鼠标移动像素，
/// 绝不存储按键顺序、文本或时间戳流。
final class StatsDatabase: @unchecked Sendable {
    let databaseURL: URL
    private let queue = DispatchQueue(label: "com.clikey.stats-database", qos: .utility)
    private var db: OpaquePointer?

    init(customURL: URL? = nil) {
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
            openAndMigrate()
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

    /// 查询指定日期集合的统计汇总；dates 为 nil 时查询全部历史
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
                self.executeSQL("DELETE FROM key_stats; DELETE FROM mouse_distance; VACUUM;")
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
                for sql in ["DELETE FROM key_stats WHERE date = ?;", "DELETE FROM mouse_distance WHERE date = ?;"] {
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

    private func openAndMigrate() {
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
        """)
    }

    @discardableResult
    private func executeSQL(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    private func applyInternal(delta: MonitorDeltaSnapshot) {
        guard let db else { return }
        guard executeSQL("BEGIN IMMEDIATE TRANSACTION;") else { return }

        let keySQL = """
        INSERT INTO key_stats (date, slot, key_code, count)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(date, slot, key_code)
        DO UPDATE SET count = count + excluded.count;
        """

        if !delta.keyDeltas.isEmpty {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, keySQL, -1, &stmt, nil) == SQLITE_OK {
                for (bucket, count) in delta.keyDeltas where count > 0 {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, bucket.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 2, Int32(bucket.slot))
                    sqlite3_bind_text(stmt, 3, bucket.keyCode, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(stmt, 4, Int64(count))
                    sqlite3_step(stmt)
                }
            }
            sqlite3_finalize(stmt)
        }

        let distSQL = """
        INSERT INTO mouse_distance (date, slot, pixels)
        VALUES (?, ?, ?)
        ON CONFLICT(date, slot)
        DO UPDATE SET pixels = pixels + excluded.pixels;
        """

        if !delta.distanceDeltas.isEmpty {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, distSQL, -1, &stmt, nil) == SQLITE_OK {
                for (bucket, pixels) in delta.distanceDeltas where pixels > 0 {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, bucket.date, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int(stmt, 2, Int32(bucket.slot))
                    sqlite3_bind_double(stmt, 3, pixels)
                    sqlite3_step(stmt)
                }
            }
            sqlite3_finalize(stmt)
        }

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

        // 1. 查询 key_stats
        let keyQuery: String
        if let dates {
            let placeholders = Array(repeating: "?", count: dates.count).joined(separator: ",")
            keyQuery = "SELECT slot, key_code, SUM(count) FROM key_stats WHERE date IN (\(placeholders)) GROUP BY slot, key_code;"
        } else {
            keyQuery = "SELECT slot, key_code, SUM(count) FROM key_stats GROUP BY slot, key_code;"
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

        // 2. 查询 mouse_distance
        let distQuery: String
        if let dates {
            let placeholders = Array(repeating: "?", count: dates.count).joined(separator: ",")
            distQuery = "SELECT slot, SUM(pixels) FROM mouse_distance WHERE date IN (\(placeholders)) GROUP BY slot;"
        } else {
            distQuery = "SELECT slot, SUM(pixels) FROM mouse_distance GROUP BY slot;"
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
        let sql = "SELECT DISTINCT date FROM key_stats ORDER BY date DESC;"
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

    private func exportCSVInternal(dates: [String]?) -> String {
        guard let db else { return "" }
        var lines = ["date,time_slot,key_code,display_name,category,count"]

        let sql: String
        if let dates, !dates.isEmpty {
            let placeholders = Array(repeating: "?", count: dates.count).joined(separator: ",")
            sql = "SELECT date, slot, key_code, count FROM key_stats WHERE date IN (\(placeholders)) ORDER BY date DESC, slot ASC, count DESC;"
        } else {
            sql = "SELECT date, slot, key_code, count FROM key_stats ORDER BY date DESC, slot ASC, count DESC;"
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
        let payload: [String: Any] = [
            "exported_at": ISO8601DateFormatter().string(from: Date()),
            "dates_filter": dates ?? ["ALL"],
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
