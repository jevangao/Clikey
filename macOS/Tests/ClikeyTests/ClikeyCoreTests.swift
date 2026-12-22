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

    func testAllSixKeyboardLayoutsValidAndNonOverlapping() {
        let expected: [(KeyboardLayoutId, Int)] = [
            (.macBook78, 78),
            (.compact68, 68),
            (.laptop75, 84),
            (.tkl87, 87),
            (.compact98, 99),
            (.fullSize104, 104)
        ]
        for (id, count) in expected {
            let def = KeyboardLayoutCatalog.definition(for: id)
            XCTAssertEqual(def.keyCount, count, "\(def.name) 按键数量不匹配")
            let rects = KeyboardHeatmapLayoutEngine.computeKeyRects(for: def, in: CGSize(width: 1000, height: 340))
            XCTAssertEqual(rects.count, count)
            XCTAssertEqual(Set(rects.map(\.spec.keyCode)).count, count)
            for item in rects {
                XCTAssertGreaterThan(item.rect.width, 0)
                XCTAssertGreaterThan(item.rect.height, 0)
            }
        }
    }

    func testCrossPlatformAliasAndErgonomicsSummary() {
        let counts = ["OptionLeft": 10, "AltLeft": 6, "KeyA": 20, "KeyJ": 18, "Space": 12]
        XCTAssertEqual(EventKey.effectiveCount(in: counts, for: "OptionLeft"), 16)
        XCTAssertEqual(EventKey.effectiveCount(in: counts, for: "AltLeft"), 16)

        let ergo = ErgonomicsSummary.compute(from: counts)
        XCTAssertEqual(ergo.leftHandCount, 36)
        XCTAssertEqual(ergo.rightHandCount, 18)
        XCTAssertEqual(ergo.thumbCount, 12)
        XCTAssertEqual(ergo.totalClassified, 66)
    }

    func testIdempotentCrossDeviceSQLiteMergeAndDirectorySync() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("clikey-sync-test-\(UUID().uuidString)", isDirectory: true)
        let syncDir = tempDir.appendingPathComponent("shared-sync", isDirectory: true)
        try FileManager.default.createDirectory(at: syncDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let macDb = StatsDatabase(
            customURL: tempDir.appendingPathComponent("mac.sqlite"),
            deviceIdOverride: "dev-mac-001",
            deviceNameOverride: "My MacBook"
        )
        let winDb = StatsDatabase(
            customURL: tempDir.appendingPathComponent("win.sqlite"),
            deviceIdOverride: "dev-win-002",
            deviceNameOverride: "My Windows PC"
        )

        var macDelta = MonitorDeltaSnapshot()
        macDelta.keyDeltas[BucketKey(date: "2026-12-20", slot: 20, keyCode: "KeyA")] = 30
        macDelta.keyDeltas[BucketKey(date: "2026-12-20", slot: 20, keyCode: "CommandLeft")] = 10
        await macDb.apply(delta: macDelta)

        var winDelta = MonitorDeltaSnapshot()
        winDelta.keyDeltas[BucketKey(date: "2026-12-20", slot: 20, keyCode: "KeyA")] = 15
        winDelta.keyDeltas[BucketKey(date: "2026-12-20", slot: 20, keyCode: "MetaLeft")] = 8
        await winDb.apply(delta: winDelta)

        // 1. 测试 SQLite 重复合并 3 次依然保持幂等不翻倍
        _ = try await macDb.mergeFromSQLite(url: winDb.databaseURL)
        _ = try await macDb.mergeFromSQLite(url: winDb.databaseURL)
        _ = try await macDb.mergeFromSQLite(url: winDb.databaseURL)

        let mergedOnce = await macDb.fetchSummary(dates: ["2026-12-20"])
        XCTAssertEqual(mergedOnce.keyCounts["KeyA"], 45, "重复导入同一数据库不应翻倍")
        XCTAssertEqual(mergedOnce.effectiveKeyCount(for: "CommandLeft"), 18)

        // 2. 测试共享目录零冲突双向同步（两台设备各自写入独立 JSON 快照并幂等吸收对方数据）
        _ = try await winDb.syncWithDirectory(url: syncDir)
        let report = try await macDb.syncWithDirectory(url: syncDir)
        XCTAssertTrue(report.exportedOwnSnapshot)
        XCTAssertEqual(report.importedDevices, 1)

        // Windows 再次同步应吸收 Mac 的数据，且再次同步依然幂等
        _ = try await winDb.syncWithDirectory(url: syncDir)
        _ = try await winDb.syncWithDirectory(url: syncDir)
        let winAfterSync = await winDb.fetchSummary(dates: ["2026-12-20"])
        XCTAssertEqual(winAfterSync.keyCounts["KeyA"], 45)
        XCTAssertEqual(winAfterSync.effectiveKeyCount(for: "MetaLeft"), 18)

        let daily = await macDb.fetchDailyTotals(sinceDate: "2026-12-01")
        XCTAssertEqual(daily.count, 1)
        XCTAssertEqual(daily.first?.keyboardCount, 63)

        let devices = await macDb.fetchSyncedDevices()
        XCTAssertEqual(devices.count, 2)
    }

    func testShareCardRendererProducesValidPNG() {
        let png = ShareCardRenderer.renderPNG(input: ShareCardRenderer.Input(
            title: "单日键鼠使用报告",
            subtitle: "2026-12-20 · 今天",
            summary: .empty,
            layout: KeyboardLayoutCatalog.macBook78,
            palette: .ember,
            scaleMode: .logarithmic,
            deviceCount: 2,
            isDark: true
        ))
        XCTAssertNotNil(png)
        XCTAssertGreaterThan(png?.count ?? 0, 1000)
    }

    func testSemanticVersionParsingAndComparison() {
        let v110 = SemanticVersion(parsing: "v1.1.0")
        let v120 = SemanticVersion(parsing: "1.2.0")
        let v1100 = SemanticVersion(parsing: "v1.10.0")
        let v120Beta = SemanticVersion(parsing: "1.2.0-beta.1")
        let v120Beta2 = SemanticVersion(parsing: "v1.2.0-beta.2+build42")

        XCTAssertNotNil(v110)
        XCTAssertNotNil(v120)
        XCTAssertNotNil(v1100)
        XCTAssertNotNil(v120Beta)
        XCTAssertNotNil(v120Beta2)

        XCTAssertTrue(v110! < v120!)
        XCTAssertTrue(v120! < v1100!)
        XCTAssertTrue(v120Beta! < v120!)
        XCTAssertTrue(v120Beta! < v120Beta2!)
        XCTAssertNil(SemanticVersion(parsing: "not-a-version"))
    }

    func testParseGitHubReleaseAndTrustedURL() throws {
        let sampleJSON = """
        {
          "tag_name": "v1.3.0",
          "name": "Clikey v1.3.0",
          "body": "### 新增\\n- 支持原生自动更新\\n- 优化界面体验",
          "html_url": "https://github.com/jevangao/Clikey/releases/tag/v1.3.0",
          "published_at": "2026-12-22T08:00:00Z",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Clikey-Windows-x64-standalone.exe",
              "browser_download_url": "https://github.com/jevangao/Clikey/releases/download/v1.3.0/Clikey-Windows-x64-standalone.exe",
              "size": 65000000
            },
            {
              "name": "Clikey-macOS-universal.zip",
              "browser_download_url": "https://github.com/jevangao/Clikey/releases/download/v1.3.0/Clikey-macOS-universal.zip",
              "size": 3100000
            },
            {
              "name": "Clikey-macOS-universal.zip.sha256",
              "browser_download_url": "https://github.com/jevangao/Clikey/releases/download/v1.3.0/Clikey-macOS-universal.zip.sha256",
              "size": 92
            }
          ]
        }
        """

        let info = try UpdateReleaseParser.parseGitHubRelease(from: Data(sampleJSON.utf8))
        XCTAssertEqual(info.tagName, "v1.3.0")
        XCTAssertEqual(info.version, SemanticVersion(major: 1, minor: 3, patch: 0))
        XCTAssertEqual(info.macOSAsset?.name, "Clikey-macOS-universal.zip")
        XCTAssertEqual(info.sha256Asset?.name, "Clikey-macOS-universal.zip.sha256")
        XCTAssertFalse(UpdateReleaseParser.isTrustedDownloadURL(URL(string: "http://github.com/a/b")!))
        XCTAssertFalse(UpdateReleaseParser.isTrustedDownloadURL(URL(string: "https://evil.example.com/Clikey.zip")!))
        XCTAssertTrue(UpdateReleaseParser.isTrustedDownloadURL(URL(string: "https://objects.githubusercontent.com/abc")!))
    }

    func testSHA256ParsingAndFileDigest() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("clikey-sha-test-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tmp) }

        try Data("hello clikey".utf8).write(to: tmp)
        let digest = try UpdateReleaseParser.computeFileSHA256(at: tmp)
        XCTAssertEqual(digest.count, 64)

        let parsed = UpdateReleaseParser.parseSHA256Text("\(digest.uppercased())  Clikey-macOS-universal.zip\n")
        XCTAssertEqual(parsed, digest)
        XCTAssertNil(UpdateReleaseParser.parseSHA256Text("short-invalid-hash"))
    }
}
