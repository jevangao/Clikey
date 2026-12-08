import XCTest
@testable import Clikey

final class ClikeyCoreTests: XCTestCase {
    func testMacBookLayoutRowWidthsAreExact() {
        for row in MacBookKeyboardLayout.rows {
            let totalWidth = row.items.reduce(0.0) { $0 + $1.widthUnits }
            XCTAssertEqual(totalWidth, MacBookKeyboardLayout.totalWidthUnits, accuracy: 0.0001, "第 \(row.id) 行宽度应精确等于 14.5U")
        }

        // 检查所有键帽 keyCode 唯一
        var seen = Set<String>()
        for row in MacBookKeyboardLayout.rows {
            for item in row.items {
                switch item {
                case .single(let spec):
                    XCTAssertTrue(seen.insert(spec.keyCode).inserted, "重复键位：\(spec.keyCode)")
                case .stackedArrows(let top, let bottom):
                    XCTAssertTrue(seen.insert(top.keyCode).inserted, "重复键位：\(top.keyCode)")
                    XCTAssertTrue(seen.insert(bottom.keyCode).inserted, "重复键位：\(bottom.keyCode)")
                }
            }
        }
        XCTAssertEqual(seen.count, 78, "MacBook ANSI 布局应包含 78 个按键")
    }

    func testEventKeyMappingsAndCategories() {
        XCTAssertEqual(EventKey.from(cgKeyCode: 0), "KeyA")
        XCTAssertEqual(EventKey.from(cgKeyCode: 49), "Space")
        XCTAssertEqual(EventKey.from(cgKeyCode: 55), "CommandLeft")
        XCTAssertEqual(EventKey.category(for: "KeyA"), .keyboard)
        XCTAssertEqual(EventKey.category(for: EventKey.leftClick), .mouse)
        XCTAssertEqual(EventKey.modifierFlagMask(for: 55), .maskCommand)
        XCTAssertNil(EventKey.modifierFlagMask(for: 0))
    }

    func testStatsDatabaseUpsertAggregationAndExport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("clikey-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let db = StatsDatabase(customURL: tempDir.appendingPathComponent("test.sqlite"))

        // 第一批写入
        var delta1 = MonitorDeltaSnapshot()
        delta1.keyDeltas[BucketKey(date: "2026-12-07", slot: 18, keyCode: "KeyA")] = 10   // 09:00
        delta1.keyDeltas[BucketKey(date: "2026-12-07", slot: 19, keyCode: "KeyA")] = 5    // 09:30
        delta1.keyDeltas[BucketKey(date: "2026-12-07", slot: 18, keyCode: "Space")] = 25
        delta1.keyDeltas[BucketKey(date: "2026-12-07", slot: 18, keyCode: EventKey.leftClick)] = 12
        delta1.keyDeltas[BucketKey(date: "2026-12-07", slot: 20, keyCode: EventKey.scroll)] = 7
        delta1.distanceDeltas[DistanceBucketKey(date: "2026-12-07", slot: 18)] = 4330.0   // ~1.0 米
        await db.apply(delta: delta1)

        // 第二批同一槽位累加写入
        var delta2 = MonitorDeltaSnapshot()
        delta2.keyDeltas[BucketKey(date: "2026-12-07", slot: 18, keyCode: "KeyA")] = 8
        delta2.keyDeltas[BucketKey(date: "2026-12-07", slot: 18, keyCode: EventKey.rightClick)] = 3
        await db.apply(delta: delta2)

        let summary = await db.fetchSummary(dates: ["2026-12-07"])
        XCTAssertEqual(summary.keyCounts["KeyA"], 23)
        XCTAssertEqual(summary.keyCounts["Space"], 25)
        XCTAssertEqual(summary.totalKeystrokes, 48)
        XCTAssertEqual(summary.mouseLeftClicks, 12)
        XCTAssertEqual(summary.mouseRightClicks, 3)
        XCTAssertEqual(summary.totalMouseClicks, 15)
        XCTAssertEqual(summary.mouseScrolls, 7)
        XCTAssertEqual(summary.estimatedMouseMeters, 1.0, accuracy: 0.01)

        // 验证 09:00 小时桶合并了 slot 18 和 slot 19
        let hour9 = summary.hourlyBuckets[9]
        XCTAssertEqual(hour9.keyboardCount, 48)
        XCTAssertEqual(hour9.mouseCount, 15)

        // 验证单键时段分布
        let keyAHours = summary.hourlyDistribution(for: "KeyA")
        XCTAssertEqual(keyAHours[9].keyboardCount, 23)
        XCTAssertEqual(keyAHours[10].keyboardCount, 0)

        // 验证 Top 按键排序
        let top = summary.topKeys(limit: 2)
        XCTAssertEqual(top.map(\.keyCode), ["Space", "KeyA"])

        // 验证 CSV 与 JSON 导出
        let csv = await db.exportCSV(dates: ["2026-12-07"])
        XCTAssertTrue(csv.contains("2026-12-07,09:00,KeyA"))
        let jsonData = await db.exportJSON(dates: ["2026-12-07"])
        let jsonObj = try XCTUnwrap(JSONSerialization.jsonObject(with: jsonData) as? [String: Any])
        let totals = try XCTUnwrap(jsonObj["totals"] as? [String: Any])
        XCTAssertEqual(totals["keyboard_keystrokes"] as? Int, 48)

        // 验证清空
        await db.clearAllData()
        let afterClear = await db.fetchSummary(dates: nil)
        XCTAssertEqual(afterClear.totalAllEvents, 0)
    }

    func testInputMonitorRequiresInputMonitoringPermissionBeforeCreatingTap() {
        let monitor = InputMonitor(permissionCheck: { false })
        let state = monitor.start()
        XCTAssertEqual(state, .permissionRequired)
        XCTAssertEqual(monitor.state, .permissionRequired)
    }

    func testDateSlotHelperDayAndSlotConsistency() {
        let now = Date()
        let pair = DateSlotHelper.dayAndSlot(for: now)
        XCTAssertEqual(pair.day, DateSlotHelper.dayString(for: now))
        XCTAssertEqual(pair.slot, DateSlotHelper.halfHourSlot(for: now))
        XCTAssertTrue((0..<48).contains(pair.slot))
    }

    func testKeyboardHeatmapLayoutCoversAll78KeysWithValidRects() {
        let rects = KeyboardHeatmapLayoutEngine.computeKeyRects(in: CGSize(width: 960, height: 340))
        XCTAssertEqual(rects.count, 78)
        let uniqueCodes = Set(rects.map(\.spec.keyCode))
        XCTAssertEqual(uniqueCodes.count, 78)
        for item in rects {
            XCTAssertGreaterThan(item.rect.width, 0)
            XCTAssertGreaterThan(item.rect.height, 0)
        }
    }

    func testUsageSummaryEquatable() {
        XCTAssertEqual(UsageSummary.empty, UsageSummary.empty)
    }
}
