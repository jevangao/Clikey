using System.Text.Json;
using Clikey.Core.Models;
using Clikey.Core.Services;
using Xunit;

namespace Clikey.Core.Tests;

public sealed class ClikeyCoreTests
{
    [Theory]
    [InlineData(KeyboardLayoutId.Compact68, 68)]
    [InlineData(KeyboardLayoutId.Laptop75, 84)]
    [InlineData(KeyboardLayoutId.Tkl87, 87)]
    [InlineData(KeyboardLayoutId.Compact98, 99)]
    [InlineData(KeyboardLayoutId.FullSize104, 104)]
    [InlineData(KeyboardLayoutId.MacBook78, 78)]
    public void KeyboardLayouts_HaveExactCountsUniqueKeysAndNoOverlap(KeyboardLayoutId layoutId, int expectedCount)
    {
        var layout = KeyboardLayoutCatalog.Get(layoutId);
        Assert.Equal(expectedCount, layout.KeyCount);

        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var key in layout.Keys)
        {
            Assert.True(seen.Add(key.KeyCode), $"{layout.Name} 存在重复键位: {key.KeyCode}");
            Assert.True(key.X >= -0.0001 && key.X + key.Width <= layout.TotalWidthUnits + 0.0001,
                $"{layout.Name} 键位 {key.KeyCode} 超出水平范围 ({key.X}..{key.X + key.Width} > {layout.TotalWidthUnits})");
            Assert.True(key.Y >= -0.0001 && key.Y + key.Height <= layout.TotalHeightUnits + 0.0001,
                $"{layout.Name} 键位 {key.KeyCode} 超出垂直范围 ({key.Y}..{key.Y + key.Height} > {layout.TotalHeightUnits})");
        }

        // 严格检查任意两枚键帽无面积重叠
        const double eps = 0.001;
        for (var i = 0; i < layout.Keys.Count; i++)
        {
            var a = layout.Keys[i];
            for (var j = i + 1; j < layout.Keys.Count; j++)
            {
                var b = layout.Keys[j];
                var overlapX = a.X < b.X + b.Width - eps && b.X < a.X + a.Width - eps;
                var overlapY = a.Y < b.Y + b.Height - eps && b.Y < a.Y + a.Height - eps;
                Assert.False(overlapX && overlapY, $"{layout.Name} 键位重叠: {a.KeyCode} 与 {b.KeyCode}");
            }
        }
    }

    [Fact]
    public void EventKey_WindowsRawKeyMappings_AreAccurate()
    {
        Assert.Equal("KeyA", EventKey.FromWindowsRawKey(0x41, 0x1E, false, false));
        Assert.Equal("Space", EventKey.FromWindowsRawKey(0x20, 0x39, false, false));
        Assert.Equal("ShiftLeft", EventKey.FromWindowsRawKey(0x10, 0x2A, false, false));
        Assert.Equal("ShiftRight", EventKey.FromWindowsRawKey(0x10, 0x36, false, false));
        Assert.Equal("ControlLeft", EventKey.FromWindowsRawKey(0x11, 0x1D, false, false));
        Assert.Equal("ControlRight", EventKey.FromWindowsRawKey(0x11, 0x1D, true, false));
        Assert.Equal("AltLeft", EventKey.FromWindowsRawKey(0x12, 0x38, false, false));
        Assert.Equal("AltRight", EventKey.FromWindowsRawKey(0x12, 0x38, true, false));
        Assert.Equal("Enter", EventKey.FromWindowsRawKey(0x0D, 0x1C, false, false));
        Assert.Equal("NumpadEnter", EventKey.FromWindowsRawKey(0x0D, 0x1C, true, false));
        Assert.Equal("ArrowUp", EventKey.FromWindowsRawKey(0x26, 0x48, true, false));
        Assert.Equal("Numpad8", EventKey.FromWindowsRawKey(0x26, 0x48, false, false));
        Assert.Equal("Pause", EventKey.FromWindowsRawKey(0x13, 0x1D, false, true));
        Assert.Null(EventKey.FromWindowsRawKey(0xFF, 0x2A, false, false));

        // 跨平台别名联动计数
        var counts = new Dictionary<string, int> { ["OptionLeft"] = 10, ["AltLeft"] = 5 };
        Assert.Equal(15, EventKey.GetEffectiveCount(counts, "AltLeft"));
        Assert.Equal(15, EventKey.GetEffectiveCount(counts, "OptionLeft"));
    }

    [Fact]
    public void KeyboardProfileMatcher_DetectsMainstreamMachinesAndExternalKeyboards()
    {
        var legion = new MachineHardwareInfo("LENOVO", "Legion Y9000P IAX9", "Legion", ChassisFormFactor.Laptop);
        var legionRes = KeyboardProfileMatcher.Detect(legion, []);
        Assert.Equal(KeyboardLayoutId.Compact98, legionRes.RecommendedLayout);
        Assert.False(legionRes.HasExternalKeyboard);

        var thinkpadX1 = new MachineHardwareInfo("LENOVO", "ThinkPad X1 Carbon Gen 12", "ThinkPad", ChassisFormFactor.Laptop);
        var x1Res = KeyboardProfileMatcher.Detect(thinkpadX1, []);
        Assert.Equal(KeyboardLayoutId.Laptop75, x1Res.RecommendedLayout);

        var desktop = new MachineHardwareInfo("ASUS", "ROG MAXIMUS Z790", "", ChassisFormFactor.Desktop);
        var desktopRes = KeyboardProfileMatcher.Detect(desktop, []);
        Assert.Equal(KeyboardLayoutId.FullSize104, desktopRes.RecommendedLayout);

        var externalTkl = new ConnectedKeyboardDevice(@"\\?\HID#VID_3434&PID_0100", "Keychron Q3 TKL Keyboard", true, 87, 12);
        var desktopWithTkl = KeyboardProfileMatcher.Detect(desktop, [externalTkl]);
        Assert.True(desktopWithTkl.HasExternalKeyboard);
        Assert.Equal(KeyboardLayoutId.Tkl87, desktopWithTkl.RecommendedLayout);

        var mac = new MachineHardwareInfo("Apple Inc.", "MacBookPro18,1", "MacBook Pro", ChassisFormFactor.Laptop);
        var macRes = KeyboardProfileMatcher.Detect(mac, []);
        Assert.Equal(KeyboardLayoutId.MacBook78, macRes.RecommendedLayout);
    }

    [Fact]
    public async Task StatsDatabase_UpsertAggregateExportMergeAndClear()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"clikey-win-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        try
        {
            var dbPath = Path.Combine(tempDir, "clikey.sqlite");
            var macDbPath = Path.Combine(tempDir, "macos-clikey.sqlite");

            using var db = new StatsDatabase(dbPath);

            var delta1 = new MonitorDeltaSnapshot();
            delta1.AddKey("2026-12-07", 18, "KeyA", 10); // 09:00
            delta1.AddKey("2026-12-07", 19, "KeyA", 5);  // 09:30
            delta1.AddKey("2026-12-07", 18, "Space", 25);
            delta1.AddKey("2026-12-07", 18, EventKey.LeftClick, 12);
            delta1.AddKey("2026-12-07", 20, EventKey.Scroll, 7);
            delta1.AddDistance("2026-12-07", 18, 4330.0);
            await db.ApplyAsync(delta1);

            var delta2 = new MonitorDeltaSnapshot();
            delta2.AddKey("2026-12-07", 18, "KeyA", 8);
            delta2.AddKey("2026-12-07", 18, EventKey.RightClick, 3);
            await db.ApplyAsync(delta2);

            var summary = await db.FetchSummaryAsync(["2026-12-07"]);
            Assert.Equal(23, summary.KeyCounts["KeyA"]);
            Assert.Equal(25, summary.KeyCounts["Space"]);
            Assert.Equal(48, summary.TotalKeystrokes);
            Assert.Equal(12, summary.MouseLeftClicks);
            Assert.Equal(3, summary.MouseRightClicks);
            Assert.Equal(15, summary.TotalMouseClicks);
            Assert.Equal(7, summary.MouseScrolls);
            Assert.Equal(1.0, summary.EstimatedMouseMeters, precision: 2);

            // 验证 09:00 小时桶合并 slot 18 + slot 19
            Assert.Equal(48, summary.HourlyBuckets[9].KeyboardCount);
            Assert.Equal(15, summary.HourlyBuckets[9].MouseCount);

            // 验证单键 24 小时分布
            Assert.Equal(23, summary.HourlyDistribution("KeyA")[9].KeyboardCount);
            Assert.Equal(0, summary.HourlyDistribution("KeyA")[10].KeyboardCount);

            // 验证 Top 排序
            var top = summary.TopKeys(2);
            Assert.Equal(["Space", "KeyA"], top.Select(t => t.KeyCode).ToArray());

            // 验证实时内存合并器
            var liveDelta = new MonitorDeltaSnapshot();
            liveDelta.AddKey("2026-12-07", 18, "KeyA", 2);
            liveDelta.AddKey("2026-12-06", 18, "KeyA", 100); // 非目标日期应被过滤
            var merged = SummaryMerger.Merge(summary, liveDelta, new HashSet<string> { "2026-12-07" });
            Assert.Equal(25, merged.KeyCounts["KeyA"]);

            // 验证 CSV 与 JSON 导出格式与 macOS 对齐
            var csv = await db.ExportCsvAsync(["2026-12-07"]);
            Assert.Contains("2026-12-07,09:00,KeyA", csv);
            var json = await db.ExportJsonAsync(["2026-12-07"]);
            using var doc = JsonDocument.Parse(json);
            Assert.Equal(48, doc.RootElement.GetProperty("totals").GetProperty("keyboard_keystrokes").GetInt32());

            // 验证跨端 SQLite 幂等合并导入（重复导入 3 次计数不翻倍）
            using (var macDb = new StatsDatabase(macDbPath, deviceIdOverride: "dev-mac-001", deviceNameOverride: "MacBook Pro"))
            {
                var macDelta = new MonitorDeltaSnapshot();
                macDelta.AddKey("2026-12-07", 18, "KeyA", 7);
                macDelta.AddKey("2026-12-07", 18, "CommandLeft", 4);
                await macDb.ApplyAsync(macDelta);
            }
            var (kRows, _) = await db.MergeFromSqliteAsync(macDbPath);
            Assert.Equal(2, kRows);
            await db.MergeFromSqliteAsync(macDbPath);
            await db.MergeFromSqliteAsync(macDbPath);

            var afterMerge = await db.FetchSummaryAsync(["2026-12-07"]);
            Assert.Equal(30, afterMerge.KeyCounts["KeyA"]);
            Assert.Equal(4, EventKey.GetEffectiveCount(afterMerge.KeyCounts, "MetaLeft"));

            // 验证零服务器共享目录双向幂等同步（clikey-device-*.json）
            var syncDir = Path.Combine(tempDir, "shared-sync");
            var report1 = await db.SyncWithDirectoryAsync(syncDir);
            Assert.True(report1.ExportedOwnSnapshot);

            using (var macDb = new StatsDatabase(macDbPath, deviceIdOverride: "dev-mac-001", deviceNameOverride: "MacBook Pro"))
            {
                var macReport = await macDb.SyncWithDirectoryAsync(syncDir);
                Assert.True(macReport.ExportedOwnSnapshot);
                Assert.Equal(1, macReport.ImportedDevices);

                // 再次同步验证幂等
                await macDb.SyncWithDirectoryAsync(syncDir);
                var macMerged = await macDb.FetchSummaryAsync(["2026-12-07"]);
                Assert.Equal(30, macMerged.KeyCounts["KeyA"]);
                Assert.Equal(4, EventKey.GetEffectiveCount(macMerged.KeyCounts, "CommandLeft"));
            }

            var daily = await db.FetchDailyTotalsAsync("2026-12-01");
            Assert.Single(daily);
            Assert.Equal(59, daily[0].KeyboardCount);

            // 验证清空
            await db.ClearAllDataAsync();
            var afterClear = await db.FetchSummaryAsync(null);
            Assert.Equal(0, afterClear.TotalAllEvents);
        }
        finally
        {
            Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
            if (Directory.Exists(tempDir))
            {
                try { Directory.Delete(tempDir, recursive: true); } catch { }
            }
        }
    }

    [Fact]
    public void SemanticVersion_ParsesAndComparesCorrectly()
    {
        Assert.True(SemanticVersion.TryParse("v1.1.0", out var v110));
        Assert.True(SemanticVersion.TryParse("1.2.0", out var v120));
        Assert.True(SemanticVersion.TryParse("v1.10.0", out var v1100));
        Assert.True(SemanticVersion.TryParse("1.2.0-beta.1", out var v120Beta1));
        Assert.True(SemanticVersion.TryParse("v1.2.0-beta.2+build9", out var v120Beta2));

        Assert.True(v110 < v120);
        Assert.True(v120 < v1100);
        Assert.True(v120Beta1 < v120);
        Assert.True(v120Beta1 < v120Beta2);
        Assert.False(SemanticVersion.TryParse("invalid", out _));
    }

    [Fact]
    public async Task UpdateReleaseParser_MatchesArchitectureAndVerifiesSha256()
    {
        const string sampleJson = """
        {
          "tag_name": "v1.3.0",
          "name": "Clikey v1.3.0",
          "body": "### 新增\n- 支持双端自动更新",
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
              "name": "Clikey-Windows-x64-standalone.exe.sha256",
              "browser_download_url": "https://github.com/jevangao/Clikey/releases/download/v1.3.0/Clikey-Windows-x64-standalone.exe.sha256",
              "size": 96
            },
            {
              "name": "Clikey-Windows-x64-portable.exe",
              "browser_download_url": "https://github.com/jevangao/Clikey/releases/download/v1.3.0/Clikey-Windows-x64-portable.exe",
              "size": 5000000
            },
            {
              "name": "Clikey-Windows-arm64-standalone.exe",
              "browser_download_url": "https://github.com/jevangao/Clikey/releases/download/v1.3.0/Clikey-Windows-arm64-standalone.exe",
              "size": 62000000
            }
          ]
        }
        """;

        var x64Standalone = UpdateReleaseParser.ParseGitHubRelease(sampleJson, System.Runtime.InteropServices.Architecture.X64, preferPortable: false);
        Assert.Equal("v1.3.0", x64Standalone.TagName);
        Assert.Equal("Clikey-Windows-x64-standalone.exe", x64Standalone.WindowsAsset?.Name);
        Assert.Equal("Clikey-Windows-x64-standalone.exe.sha256", x64Standalone.Sha256Asset?.Name);

        var x64Portable = UpdateReleaseParser.ParseGitHubRelease(sampleJson, System.Runtime.InteropServices.Architecture.X64, preferPortable: true);
        Assert.Equal("Clikey-Windows-x64-portable.exe", x64Portable.WindowsAsset?.Name);

        var arm64 = UpdateReleaseParser.ParseGitHubRelease(sampleJson, System.Runtime.InteropServices.Architecture.Arm64, preferPortable: false);
        Assert.Equal("Clikey-Windows-arm64-standalone.exe", arm64.WindowsAsset?.Name);

        Assert.False(UpdateReleaseParser.IsTrustedDownloadUri(new Uri("http://github.com/a/b")));
        Assert.False(UpdateReleaseParser.IsTrustedDownloadUri(new Uri("https://evil.example.com/Clikey.exe")));
        Assert.True(UpdateReleaseParser.IsTrustedDownloadUri(new Uri("https://objects.githubusercontent.com/abc")));

        var tempFile = Path.Combine(Path.GetTempPath(), $"clikey-sha-{Guid.NewGuid():N}.bin");
        try
        {
            await File.WriteAllTextAsync(tempFile, "hello clikey");
            var digest = await UpdateReleaseParser.ComputeFileSha256Async(tempFile);
            Assert.Equal(64, digest.Length);
            Assert.Equal(digest, UpdateReleaseParser.ParseSha256Text($"{digest.ToUpperInvariant()}  Clikey.exe\r\n"));
            Assert.Null(UpdateReleaseParser.ParseSha256Text("invalid"));
        }
        finally
        {
            if (File.Exists(tempFile)) File.Delete(tempFile);
        }
    }
}
