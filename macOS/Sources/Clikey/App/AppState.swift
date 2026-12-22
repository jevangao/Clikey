import Foundation
import AppKit
import Observation
import UniformTypeIdentifiers

/// 全局应用状态中心：协调底层监听、内存实时叠加、定时落盘、跨设备幂等整合与仪表盘查询
@MainActor
@Observable
final class AppState {
    // MARK: - 持久化设置键
    private enum DefaultsKey {
        static let trackMouseDistance = "clikey.trackMouseDistance"
        static let ignoreAutoRepeat = "clikey.ignoreAutoRepeat"
        static let flushIntervalSeconds = "clikey.flushIntervalSeconds"
        static let heatmapScaleMode = "clikey.heatmapScaleMode"
        static let heatmapPalette = "clikey.heatmapPalette"
        static let timeGranularity = "clikey.timeGranularity"
        static let keyboardLayoutId = "clikey.keyboardLayoutId"
        static let hideDockWhenClosed = "clikey.hideDockWhenClosed"
        static let startMinimized = "clikey.startMinimized"
        static let menuBarDisplayMode = "clikey.menuBarDisplayMode"
        static let syncDirectoryPath = "clikey.syncDirectoryPath"
        static let autoSyncEnabled = "clikey.autoSyncEnabled"
        static let autoCheckUpdates = "clikey.autoCheckUpdates"
        static let lastUpdateCheckTimestamp = "clikey.lastUpdateCheckTimestamp"
        static let skippedUpdateVersion = "clikey.skippedUpdateVersion"
    }

    // MARK: - 对外暴露的 UI 状态
    var monitorState: InputMonitor.State = .stopped
    var hasInputMonitoringPermission: Bool = PermissionManager.hasInputMonitoringPermission
    var isPaused: Bool = false {
        didSet {
            monitor.isPaused = isPaused
        }
    }
    var isSecureInputActive: Bool = false

    // 统计查询条件
    var selectedScope: StatsDateScope = .singleDay {
        didSet {
            selectedKeyCode = nil
            updateScopeRangeDescription()
            Task { await reloadDisplayedBaseline() }
        }
    }
    var selectedDate: Date = Date() {
        didSet {
            selectedKeyCode = nil
            updateScopeRangeDescription()
            Task { await reloadDisplayedBaseline() }
        }
    }
    var selectedKeyCode: String? = nil

    // 视图偏好设置
    var heatmapScaleMode: HeatmapScaleMode {
        didSet { UserDefaults.standard.set(heatmapScaleMode.rawValue, forKey: DefaultsKey.heatmapScaleMode) }
    }
    var heatmapPalette: HeatmapPalette {
        didSet { UserDefaults.standard.set(heatmapPalette.rawValue, forKey: DefaultsKey.heatmapPalette) }
    }
    var timeGranularity: TimeGranularity {
        didSet { UserDefaults.standard.set(timeGranularity.rawValue, forKey: DefaultsKey.timeGranularity) }
    }
    var selectedLayoutId: KeyboardLayoutId {
        didSet { UserDefaults.standard.set(selectedLayoutId.rawValue, forKey: DefaultsKey.keyboardLayoutId) }
    }
    var activeLayout: KeyboardLayoutDefinition {
        KeyboardLayoutCatalog.definition(for: selectedLayoutId)
    }

    // 系统集成偏好
    var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            let result = LaunchAtLoginManager.setEnabled(launchAtLogin)
            switch result {
            case .success(let actual):
                if actual != launchAtLogin {
                    launchAtLogin = actual
                }
                showBanner(actual ? "已开启开机自动启动" : "已关闭开机自动启动")
            case .failure(let err):
                launchAtLogin = LaunchAtLoginManager.isEnabled
                showBanner("开机自启设置失败：\(err.localizedDescription)")
            }
        }
    }
    var hideDockWhenClosed: Bool {
        didSet {
            UserDefaults.standard.set(hideDockWhenClosed, forKey: DefaultsKey.hideDockWhenClosed)
            updateActivationPolicy()
        }
    }
    var startMinimized: Bool {
        didSet { UserDefaults.standard.set(startMinimized, forKey: DefaultsKey.startMinimized) }
    }
    var menuBarDisplayMode: MenuBarDisplayMode {
        didSet { UserDefaults.standard.set(menuBarDisplayMode.rawValue, forKey: DefaultsKey.menuBarDisplayMode) }
    }

    // 采集偏好设置
    var trackMouseDistance: Bool {
        didSet {
            UserDefaults.standard.set(trackMouseDistance, forKey: DefaultsKey.trackMouseDistance)
            applyMonitorConfig()
        }
    }
    var ignoreAutoRepeat: Bool {
        didSet {
            UserDefaults.standard.set(ignoreAutoRepeat, forKey: DefaultsKey.ignoreAutoRepeat)
            applyMonitorConfig()
        }
    }
    var flushIntervalSeconds: Int {
        didSet {
            UserDefaults.standard.set(flushIntervalSeconds, forKey: DefaultsKey.flushIntervalSeconds)
            rescheduleFlushTimer()
        }
    }

    // 跨设备整合设置与状态
    var syncDirectoryPath: String {
        didSet { UserDefaults.standard.set(syncDirectoryPath, forKey: DefaultsKey.syncDirectoryPath) }
    }
    var autoSyncEnabled: Bool {
        didSet { UserDefaults.standard.set(autoSyncEnabled, forKey: DefaultsKey.autoSyncEnabled) }
    }
    private(set) var syncedDevices: [SyncedDeviceInfo] = []
    private(set) var lastSyncDate: Date? = nil
    private(set) var isSyncing: Bool = false

    // 自动更新设置与状态
    var autoCheckUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckUpdates, forKey: DefaultsKey.autoCheckUpdates) }
    }
    var skippedUpdateVersion: String {
        didSet { UserDefaults.standard.set(skippedUpdateVersion, forKey: DefaultsKey.skippedUpdateVersion) }
    }
    private(set) var updateState: AppUpdateState = .idle
    var currentAppVersion: String { updateService.currentVersionString }
    var hasUnignoredUpdate: Bool {
        guard let release = updateState.availableRelease else { return false }
        return release.version.description != skippedUpdateVersion
    }
    var shouldShowUpdateBanner: Bool {
        switch updateState {
        case .available(let release):
            return release.version.description != skippedUpdateVersion
        case .downloading, .verifying, .installing, .manualInstallRequired:
            return true
        default:
            return false
        }
    }

    // 展示数据（实时融合了已落盘基线 + 内存未落盘增量）
    private(set) var todaySummary: UsageSummary = .empty
    private(set) var displayedSummary: UsageSummary = .empty
    private(set) var previousDaySummary: UsageSummary? = nil
    private(set) var dailyTotals: [DailyTotalStat] = []
    private(set) var menuBarKeystrokes: Int = 0
    private(set) var menuBarAllEvents: Int = 0
    private(set) var scopeRangeDescription: String = ""
    private(set) var availableDates: [String] = []
    private(set) var lastFlushDate: Date? = nil
    private(set) var statusBannerMessage: String? = nil
    private(set) var isDashboardVisible: Bool = true

    // MARK: - 内部服务与缓存基线
    let database: StatsDatabase
    private let monitor: InputMonitor
    private let updateService = AppUpdateService()

    private var todayDayString: String = DateSlotHelper.dayString()
    private var todayBaseline: UsageSummary = .empty
    private var displayedBaseline: UsageSummary = .empty
    /// 正在异步写入 SQLite 的那批增量（防止刷盘瞬间 UI 数字抖动）
    private var inFlightDelta = MonitorDeltaSnapshot()
    private var isFlushing: Bool = false
    private var pendingFlushRequested: Bool = false
    /// 防止快速连点切换日期范围时旧查询覆盖新查询
    private var reloadGeneration: UInt64 = 0
    /// 避免滚动或空闲时无变化触发不必要的全视图重绘
    private var lastLiveEventSignature: (Int, Int) = (-1, -1)
    private var lastAutoSyncTimestamp: Date = .distantPast

    private var uiRefreshTimer: Timer?
    private var flushTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        let defaults = UserDefaults.standard
        // 鼠标移动默认关闭以节省电量
        self.trackMouseDistance = defaults.object(forKey: DefaultsKey.trackMouseDistance) as? Bool ?? false
        self.ignoreAutoRepeat = defaults.object(forKey: DefaultsKey.ignoreAutoRepeat) as? Bool ?? true
        let savedInterval = defaults.integer(forKey: DefaultsKey.flushIntervalSeconds)
        self.flushIntervalSeconds = [15, 30, 60].contains(savedInterval) ? savedInterval : 30

        if let rawScale = defaults.string(forKey: DefaultsKey.heatmapScaleMode),
           let mode = HeatmapScaleMode(rawValue: rawScale) {
            self.heatmapScaleMode = mode
        } else {
            self.heatmapScaleMode = .logarithmic
        }

        if let rawPalette = defaults.string(forKey: DefaultsKey.heatmapPalette),
           let pal = HeatmapPalette(rawValue: rawPalette) {
            self.heatmapPalette = pal
        } else {
            self.heatmapPalette = .ember
        }

        if let rawGran = defaults.string(forKey: DefaultsKey.timeGranularity),
           let gran = TimeGranularity(rawValue: rawGran) {
            self.timeGranularity = gran
        } else {
            self.timeGranularity = .hourly
        }

        if let rawLayout = defaults.string(forKey: DefaultsKey.keyboardLayoutId),
           let layout = KeyboardLayoutId(rawValue: rawLayout) {
            self.selectedLayoutId = layout
        } else {
            self.selectedLayoutId = .macBook78
        }

        self.launchAtLogin = LaunchAtLoginManager.isEnabled
        self.hideDockWhenClosed = defaults.object(forKey: DefaultsKey.hideDockWhenClosed) as? Bool ?? false
        self.startMinimized = defaults.object(forKey: DefaultsKey.startMinimized) as? Bool ?? false
        if let rawMenuMode = defaults.string(forKey: DefaultsKey.menuBarDisplayMode),
           let mode = MenuBarDisplayMode(rawValue: rawMenuMode) {
            self.menuBarDisplayMode = mode
        } else {
            self.menuBarDisplayMode = .iconAndKeystrokes
        }

        self.syncDirectoryPath = defaults.string(forKey: DefaultsKey.syncDirectoryPath) ?? ""
        self.autoSyncEnabled = defaults.object(forKey: DefaultsKey.autoSyncEnabled) as? Bool ?? true
        self.autoCheckUpdates = defaults.object(forKey: DefaultsKey.autoCheckUpdates) as? Bool ?? true
        self.skippedUpdateVersion = defaults.string(forKey: DefaultsKey.skippedUpdateVersion) ?? ""

        self.database = StatsDatabase()
        self.monitor = InputMonitor()

        updateScopeRangeDescription()
        setupLifecycleObservers()
        applyMonitorConfig()
        startMonitoringIfPossible()

        Task {
            await reloadAllBaselines()
            if autoSyncEnabled && !syncDirectoryPath.isEmpty {
                await syncWithConfiguredDirectory(silent: true)
            }
            if autoCheckUpdates {
                try? await Task.sleep(for: .seconds(6))
                await checkForUpdates(manual: false)
            }
        }

        startTimers()
    }

    func setDashboardVisible(_ visible: Bool) {
        guard isDashboardVisible != visible else { return }
        isDashboardVisible = visible
        updateActivationPolicy()
        if visible {
            refreshLiveSummaries(force: true)
        }
    }

    func updateActivationPolicy() {
        if hideDockWhenClosed && !isDashboardVisible {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func refreshTodaySummaryNow() {
        var liveDelta = inFlightDelta
        liveDelta.merge(monitor.peekPendingSnapshot())
        let updated = merge(baseline: todayBaseline, delta: liveDelta, allowedDates: [todayDayString])
        if updated != todaySummary {
            todaySummary = updated
        }
        if menuBarKeystrokes != updated.totalKeystrokes {
            menuBarKeystrokes = updated.totalKeystrokes
        }
        if menuBarAllEvents != updated.totalAllEvents {
            menuBarAllEvents = updated.totalAllEvents
        }
    }

    // MARK: - 权限与监听控制

    func startMonitoringIfPossible() {
        hasInputMonitoringPermission = PermissionManager.hasInputMonitoringPermission
        let state = monitor.start()
        monitorState = state
    }

    func requestPermissionAndOpenSettings() {
        PermissionManager.requestInputMonitoringPermission()
        PermissionManager.openInputMonitoringSettings()
        startMonitoringIfPossible()
    }

    func togglePause() {
        isPaused.toggle()
    }

    // MARK: - 日期导航

    var isSelectedDateToday: Bool {
        Calendar.current.isDateInToday(selectedDate)
    }

    func stepDate(by days: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) else { return }
        if next > Date() {
            selectedDate = Date()
        } else {
            selectedDate = next
        }
    }

    func jumpToToday() {
        selectedScope = .singleDay
        selectedDate = Date()
    }

    func jumpToDateString(_ dayString: String) {
        guard let target = DateSlotHelper.date(from: dayString) else { return }
        selectedScope = .singleDay
        selectedDate = min(target, Date())
    }

    // MARK: - 落盘与数据刷新（带防重入保护）

    func flushNow() async {
        if isFlushing {
            pendingFlushRequested = true
            return
        }
        isFlushing = true
        defer {
            isFlushing = false
            if pendingFlushRequested {
                pendingFlushRequested = false
                Task { await self.flushNow() }
            }
        }

        let drained = monitor.drainPendingSnapshot()
        guard !drained.isEmpty else {
            refreshLiveSummaries()
            maybeRunAutoDirectorySync()
            return
        }

        inFlightDelta.merge(drained)
        await database.apply(delta: drained)
        inFlightDelta = MonitorDeltaSnapshot()
        lastFlushDate = Date()

        // 直接将刚落盘的增量合并到内存基线，避免每次存盘全查 SQLite
        todayBaseline = merge(baseline: todayBaseline, delta: drained, allowedDates: [todayDayString])
        let scopeDates = targetDatesForCurrentScope().map(Set.init)
        displayedBaseline = merge(baseline: displayedBaseline, delta: drained, allowedDates: scopeDates)

        if drained.keyDeltas.contains(where: { $0.key.date == todayDayString && $0.value > 0 }) {
            if !availableDates.contains(todayDayString) {
                availableDates.insert(todayDayString, at: 0)
                if selectedScope == .allTime {
                    updateScopeRangeDescription()
                }
            }
            updateTodayDailyTotalFromBaseline()
        }

        lastLiveEventSignature = (-1, -1)
        refreshLiveSummaries(force: true)
        maybeRunAutoDirectorySync()
    }

    func flushSynchronouslyForTermination() {
        let drained = monitor.drainPendingSnapshot()
        var combined = inFlightDelta
        combined.merge(drained)
        if !combined.isEmpty {
            database.applySync(delta: combined)
            inFlightDelta = MonitorDeltaSnapshot()
        }
    }

    func reloadAllBaselines() async {
        reloadGeneration &+= 1
        let gen = reloadGeneration
        todayDayString = DateSlotHelper.dayString()

        let yearAgo = Calendar.current.date(byAdding: .day, value: -370, to: Date()).map { DateSlotHelper.dayString(for: $0) }
        let prevDayStr = previousDayStringForCurrentScope()

        async let todayTask = database.fetchSummary(dates: [todayDayString])
        async let displayedTask = database.fetchSummary(dates: targetDatesForCurrentScope())
        async let datesTask = database.fetchAvailableDates()
        async let dailyTask = database.fetchDailyTotals(sinceDate: yearAgo)
        async let devicesTask = database.fetchSyncedDevices()
        async let prevTask: UsageSummary? = {
            if let prevDayStr {
                return await database.fetchSummary(dates: [prevDayStr])
            }
            return nil
        }()

        let (t, d, dates, daily, devices, prev) = await (todayTask, displayedTask, datesTask, dailyTask, devicesTask, prevTask)
        guard gen == reloadGeneration else { return }

        todayBaseline = t
        displayedBaseline = d
        availableDates = dates
        dailyTotals = daily
        syncedDevices = devices
        previousDaySummary = prev
        updateScopeRangeDescription()
        lastLiveEventSignature = (-1, -1)
        refreshLiveSummaries(force: true)
    }

    func reloadDisplayedBaseline() async {
        reloadGeneration &+= 1
        let gen = reloadGeneration
        let dates = targetDatesForCurrentScope()
        let prevDayStr = previousDayStringForCurrentScope()

        async let displayedTask = database.fetchSummary(dates: dates)
        async let prevTask: UsageSummary? = {
            if let prevDayStr {
                return await database.fetchSummary(dates: [prevDayStr])
            }
            return nil
        }()

        let (result, prev) = await (displayedTask, prevTask)
        guard gen == reloadGeneration else { return }

        displayedBaseline = result
        previousDaySummary = prev
        lastLiveEventSignature = (-1, -1)
        refreshLiveSummaries(force: true)
    }

    // MARK: - 跨设备整合（共享目录双向幂等同步 + 直接合并外部 clikey.sqlite）

    func chooseSyncDirectory() {
        let panel = NSOpenPanel()
        panel.title = "选择跨设备共享同步文件夹（如 iCloud Drive / OneDrive / Dropbox / Syncthing）"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            syncDirectoryPath = url.path
            Task {
                await syncWithConfiguredDirectory(silent: false)
            }
        }
    }

    func clearSyncDirectory() {
        syncDirectoryPath = ""
        showBanner("已解除共享同步目录绑定")
    }

    func syncWithConfiguredDirectory(silent: Bool = false) async {
        let trimmed = syncDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if !silent { showBanner("请先在偏好设置中选择共享同步目录") }
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        await flushNow()
        do {
            let report = try await database.syncWithDirectory(url: URL(fileURLWithPath: trimmed, isDirectory: true))
            lastSyncDate = Date()
            lastAutoSyncTimestamp = Date()
            await reloadAllBaselines()
            if !silent {
                if report.importedDevices > 0 {
                    showBanner("跨设备同步完成：已导出本机快照，并整合 \(report.importedDevices) 台设备（\(report.mergedKeyRows) 条记录）")
                } else {
                    showBanner("已导出本机快照至同步目录（等待其他设备同步）")
                }
            }
        } catch {
            if !silent {
                showBanner("目录同步失败：\(error.localizedDescription)")
            }
        }
    }

    func mergeExternalSQLite() {
        let panel = NSOpenPanel()
        panel.title = "选择另一台设备（macOS / Windows）的 clikey.sqlite 数据库"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "sqlite") ?? .data, UTType(filenameExtension: "db") ?? .data]

        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await flushNow()
                do {
                    let report = try await database.mergeFromSQLite(url: url)
                    await reloadAllBaselines()
                    showBanner("幂等合并完成：整合 \(report.importedDevices) 台设备（\(report.mergedKeyRows) 条键鼠记录，重复导入不会翻倍）")
                } catch {
                    showBanner("合并外部数据库失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func updateLocalDeviceName(_ name: String) {
        Task {
            await database.updateLocalDeviceName(name)
            syncedDevices = await database.fetchSyncedDevices()
            showBanner("本机设备名称已更新为 \(name)")
        }
    }

    // MARK: - 导出、分享海报与清除

    func exportCurrentData(asJSON: Bool) {
        let dates = targetDatesForCurrentScope()
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        let dateTag = DateSlotHelper.dayString(for: selectedDate)
        panel.nameFieldStringValue = asJSON ? "clikey-\(dateTag).json" : "clikey-\(dateTag).csv"

        if panel.runModal() == .OK, let url = panel.url {
            Task {
                await flushNow()
                do {
                    if asJSON {
                        let data = await database.exportJSON(dates: dates)
                        try data.write(to: url, options: .atomic)
                    } else {
                        let csv = await database.exportCSV(dates: dates)
                        try csv.write(to: url, atomically: true, encoding: .utf8)
                    }
                    showBanner("已导出统计数据至 \(url.lastPathComponent)")
                } catch {
                    showBanner("导出失败：\(error.localizedDescription)")
                }
            }
        }
    }

    func copyShareCardToClipboard(isDark: Bool) {
        let input = makeShareCardInput(isDark: isDark)
        guard let image = ShareCardRenderer.renderNSImage(input: input),
              let pngData = ShareCardRenderer.renderPNG(input: input) else {
            showBanner("生成分享海报失败")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(pngData, forType: .png)
        pb.writeObjects([image])
        showBanner("高清键鼠报告海报已复制到剪贴板，可直接粘贴分享")
    }

    func saveShareCardPNG(isDark: Bool) {
        let input = makeShareCardInput(isDark: isDark)
        guard let pngData = ShareCardRenderer.renderPNG(input: input) else {
            showBanner("生成分享海报失败")
            return
        }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.png]
        let dateTag = DateSlotHelper.dayString(for: selectedDate)
        panel.nameFieldStringValue = "clikey-report-\(dateTag).png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try pngData.write(to: url, options: .atomic)
                showBanner("已保存分享海报至 \(url.lastPathComponent)")
            } catch {
                showBanner("保存海报失败：\(error.localizedDescription)")
            }
        }
    }

    private func makeShareCardInput(isDark: Bool) -> ShareCardRenderer.Input {
        ShareCardRenderer.Input(
            title: "\(selectedScope.rawValue)键鼠使用报告",
            subtitle: scopeRangeDescription,
            summary: displayedSummary,
            layout: activeLayout,
            palette: heatmapPalette,
            scaleMode: heatmapScaleMode,
            deviceCount: max(1, syncedDevices.count),
            isDark: isDark
        )
    }

    func clearAllStats() async {
        _ = monitor.drainPendingSnapshot()
        inFlightDelta = MonitorDeltaSnapshot()
        await database.clearAllData()
        await reloadAllBaselines()
        showBanner("已清空所有统计数据")
    }

    func revealDatabaseInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([database.databaseURL])
    }

    // MARK: - 私有辅助逻辑

    private func maybeRunAutoDirectorySync() {
        guard autoSyncEnabled, !syncDirectoryPath.isEmpty, !isSyncing else { return }
        if Date().timeIntervalSince(lastAutoSyncTimestamp) >= 300 {
            Task { await syncWithConfiguredDirectory(silent: true) }
        }
    }

    private func updateTodayDailyTotalFromBaseline() {
        let newStat = DailyTotalStat(
            date: todayDayString,
            keyboardCount: todayBaseline.totalKeystrokes,
            mouseCount: todayBaseline.totalMouseActions,
            mousePixels: todayBaseline.mouseDistancePixels
        )
        if let idx = dailyTotals.firstIndex(where: { $0.date == todayDayString }) {
            dailyTotals[idx] = newStat
        } else {
            dailyTotals.append(newStat)
            dailyTotals.sort { $0.date < $1.date }
        }
    }

    private func applyMonitorConfig() {
        let cfg = InputMonitorConfig(
            trackMouseDistance: trackMouseDistance,
            ignoreAutoRepeat: ignoreAutoRepeat
        )
        monitorState = monitor.updateConfig(cfg)
    }

    private func targetDatesForCurrentScope() -> [String]? {
        switch selectedScope {
        case .singleDay:
            return [DateSlotHelper.dayString(for: selectedDate)]
        case .last7Days:
            return DateSlotHelper.dateStrings(lastDays: 7, endingAt: Date())
        case .last30Days:
            return DateSlotHelper.dateStrings(lastDays: 30, endingAt: Date())
        case .allTime:
            return nil
        }
    }

    private func previousDayStringForCurrentScope() -> String? {
        guard selectedScope == .singleDay,
              let prevDate = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) else {
            return nil
        }
        return DateSlotHelper.dayString(for: prevDate)
    }

    private func startTimers() {
        uiRefreshTimer?.invalidate()
        let uiTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleHeartbeatTick()
            }
        }
        uiTimer.tolerance = 0.4
        uiRefreshTimer = uiTimer

        rescheduleFlushTimer()
    }

    private func rescheduleFlushTimer() {
        flushTimer?.invalidate()
        let interval = TimeInterval(max(10, flushIntervalSeconds))
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.flushNow()
            }
        }
        timer.tolerance = 2.0
        flushTimer = timer
    }

    private func handleHeartbeatTick() {
        // 检查是否跨过午夜 00:00
        let currentDay = DateSlotHelper.dayString()
        if currentDay != todayDayString {
            todayDayString = currentDay
            updateScopeRangeDescription()
            if selectedScope == .singleDay {
                selectedDate = Date()
            }
            Task {
                await flushNow()
                await reloadAllBaselines()
            }
            return
        }

        // 检查安全输入保护状态与输入监控权限状态（仅状态变化时赋值，避免无效 @Observable 通知）
        let secureActive = PermissionManager.isSecureInputEnabled
        if isSecureInputActive != secureActive {
            isSecureInputActive = secureActive
        }

        let hasPermission = PermissionManager.hasInputMonitoringPermission
        if hasInputMonitoringPermission != hasPermission {
            hasInputMonitoringPermission = hasPermission
        }

        if !hasPermission {
            if monitorState == .running {
                monitor.stop()
            }
            if monitorState != .permissionRequired {
                monitorState = .permissionRequired
            }
        } else if monitorState != .running {
            startMonitoringIfPossible()
        }

        refreshLiveSummaries()
    }

    /// 将已落盘基线与内存未落盘增量无闪烁合并（仅在数据真实变化时触发视图刷新）
    private func refreshLiveSummaries(force: Bool = false) {
        var liveDelta = inFlightDelta
        liveDelta.merge(monitor.peekPendingSnapshot())

        let deltaCount = liveDelta.keyDeltas.values.reduce(0, +)
        let deltaDistBucket = Int(liveDelta.distanceDeltas.values.reduce(0, +))
        let signature = (deltaCount, deltaDistBucket)

        if !force && signature == lastLiveEventSignature {
            return
        }
        lastLiveEventSignature = signature

        // 主窗口不可见时，跳过全量 UsageSummary 构造，仅更新顶部菜单栏轻量数字
        if !isDashboardVisible && !force {
            var todayDeltaKeystrokes = 0
            var todayDeltaMouse = 0
            for (bucket, count) in liveDelta.keyDeltas where count > 0 && bucket.date == todayDayString {
                if EventKey.isMouseKey(bucket.keyCode) {
                    todayDeltaMouse += count
                } else {
                    todayDeltaKeystrokes += count
                }
            }
            let nextKeys = todayBaseline.totalKeystrokes + todayDeltaKeystrokes
            let nextAll = todayBaseline.totalAllEvents + todayDeltaKeystrokes + todayDeltaMouse
            if menuBarKeystrokes != nextKeys { menuBarKeystrokes = nextKeys }
            if menuBarAllEvents != nextAll { menuBarAllEvents = nextAll }
            return
        }

        let nextToday = merge(baseline: todayBaseline, delta: liveDelta, allowedDates: [todayDayString])
        if todaySummary != nextToday {
            todaySummary = nextToday
        }
        if menuBarKeystrokes != nextToday.totalKeystrokes {
            menuBarKeystrokes = nextToday.totalKeystrokes
        }
        if menuBarAllEvents != nextToday.totalAllEvents {
            menuBarAllEvents = nextToday.totalAllEvents
        }

        let scopeDates = targetDatesForCurrentScope().map(Set.init)
        let nextDisplayed = merge(baseline: displayedBaseline, delta: liveDelta, allowedDates: scopeDates)
        if displayedSummary != nextDisplayed {
            displayedSummary = nextDisplayed
        }
    }

    private func updateScopeRangeDescription() {
        let text: String
        switch selectedScope {
        case .singleDay:
            let day = DateSlotHelper.dayString(for: selectedDate)
            text = isSelectedDateToday ? "\(day) · 今天" : day
        case .last7Days:
            let days = DateSlotHelper.dateStrings(lastDays: 7)
            let start = days.last ?? ""
            let end = days.first ?? ""
            text = "最近 7 天汇总 · \(start) 至 \(end)"
        case .last30Days:
            let days = DateSlotHelper.dateStrings(lastDays: 30)
            let start = days.last ?? ""
            let end = days.first ?? ""
            text = "最近 30 天汇总 · \(start) 至 \(end)"
        case .allTime:
            text = "全部历史汇总 · 已记录 \(availableDates.count) 天"
        }
        if scopeRangeDescription != text {
            scopeRangeDescription = text
        }
    }

    private func merge(
        baseline: UsageSummary,
        delta: MonitorDeltaSnapshot,
        allowedDates: Set<String>?
    ) -> UsageSummary {
        guard !delta.isEmpty else { return baseline }

        var keyCounts = baseline.keyCounts
        var mouseLeft = baseline.mouseLeftClicks
        var mouseRight = baseline.mouseRightClicks
        var mouseMiddle = baseline.mouseMiddleClicks
        var mouseOther = baseline.mouseOtherClicks
        var mouseScroll = baseline.mouseScrolls
        var totalPixels = baseline.mouseDistancePixels
        var keySlotCounts = baseline.keySlotCounts

        var slotKeyboard = baseline.halfHourBuckets.map(\.keyboardCount)
        var slotMouse = baseline.halfHourBuckets.map(\.mouseCount)
        var slotPixels = baseline.halfHourBuckets.map(\.mousePixels)

        var changed = false

        for (bucket, count) in delta.keyDeltas where count > 0 {
            if let allowedDates, !allowedDates.contains(bucket.date) { continue }
            guard (0..<48).contains(bucket.slot) else { continue }
            changed = true

            if EventKey.isMouseKey(bucket.keyCode) {
                slotMouse[bucket.slot] += count
                switch bucket.keyCode {
                case EventKey.leftClick: mouseLeft += count
                case EventKey.rightClick: mouseRight += count
                case EventKey.middleClick: mouseMiddle += count
                case EventKey.otherClick: mouseOther += count
                case EventKey.scroll: mouseScroll += count
                default: break
                }
            } else {
                slotKeyboard[bucket.slot] += count
                keyCounts[bucket.keyCode, default: 0] += count
                keySlotCounts[bucket.keyCode, default: [:]][bucket.slot, default: 0] += count
            }
        }

        for (bucket, pixels) in delta.distanceDeltas where pixels > 0 {
            if let allowedDates, !allowedDates.contains(bucket.date) { continue }
            guard (0..<48).contains(bucket.slot) else { continue }
            changed = true
            slotPixels[bucket.slot] += pixels
            totalPixels += pixels
        }

        guard changed else { return baseline }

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

    private func setupLifecycleObservers() {
        let termObs = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.flushSynchronouslyForTermination()
            }
        }
        observers.append(termObs)

        let sleepObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.flushSynchronouslyForTermination()
            }
        }
        observers.append(sleepObs)

        let wakeObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let newState = self.monitor.ensureRunningAfterWake()
                if self.monitorState != newState {
                    self.monitorState = newState
                }
                self.refreshLiveSummaries(force: true)
            }
        }
        observers.append(wakeObs)
    }

    // MARK: - 自动更新

    func checkForUpdates(manual: Bool) async {
        guard !updateState.isBusy else { return }

        if !manual {
            let lastTs = UserDefaults.standard.double(forKey: DefaultsKey.lastUpdateCheckTimestamp)
            if lastTs > 0 && Date().timeIntervalSince1970 - lastTs < 24 * 3600 {
                return
            }
        } else {
            // 手动检查时清除「跳过此版本」标记，允许重新看到该版本
            skippedUpdateVersion = ""
        }

        updateState = .checking
        do {
            let latest = try await updateService.checkLatestRelease()
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: DefaultsKey.lastUpdateCheckTimestamp)
            if let latest {
                updateState = .available(latest)
                if manual {
                    showBanner("发现新版本 \(latest.tagName)，可在顶部或设置中一键更新")
                }
            } else {
                updateState = .upToDate(currentVersion: currentAppVersion, checkedAt: Date())
                if manual {
                    showBanner("当前已是最新版本 v\(currentAppVersion)")
                }
            }
        } catch let err as AppUpdateError {
            if !manual {
                // 静默自动检查失败（离线或仓库尚未发版）时不打扰用户
                updateState = .idle
                return
            }
            let message = err.localizedDescription
            updateState = .failed(message: message)
            showBanner(message)
        } catch {
            if !manual {
                updateState = .idle
                return
            }
            let message = "检查更新失败：\(error.localizedDescription)"
            updateState = .failed(message: message)
            showBanner(message)
        }
    }

    func installAvailableUpdate() async {
        guard let release = updateState.availableRelease, !updateState.isBusy else { return }
        updateState = .downloading(release, progress: 0)

        do {
            let outcome = try await updateService.downloadAndInstall(
                release: release,
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.updateState = .downloading(release, progress: progress)
                    }
                },
                onStageChanged: { [weak self] stage in
                    Task { @MainActor [weak self] in
                        if stage == "verifying" {
                            self?.updateState = .verifying(release)
                        } else if stage == "installing" {
                            self?.updateState = .installing(release)
                        }
                    }
                },
                onBeforeTerminate: { [weak self] in
                    self?.flushSynchronouslyForTermination()
                }
            )

            switch outcome {
            case .willRestartNow:
                NSApp.terminate(nil)
            case .manualInstallReady(let appURL, let reason):
                updateState = .manualInstallRequired(release, message: reason)
                NSWorkspace.shared.activateFileViewerSelecting([appURL])
                showBanner("已下载并解压新版 \(release.tagName)，请手动拖入「应用程序」替换")
            }
        } catch {
            let message = error.localizedDescription
            updateState = .failed(message: message)
            showBanner("自动更新失败：\(message)")
        }
    }

    func skipAvailableUpdate() {
        if let release = updateState.availableRelease {
            skippedUpdateVersion = release.version.description
            showBanner("已忽略 \(release.tagName)，可在设置中随时重新检查")
        }
    }

    func openReleasePage() {
        let url = updateState.availableRelease?.releasePageURL ?? UpdateReleaseParser.releasesPageURL
        NSWorkspace.shared.open(url)
    }

    private func showBanner(_ text: String) {
        statusBannerMessage = text
        Task {
            try? await Task.sleep(for: .seconds(4.0))
            if statusBannerMessage == text {
                statusBannerMessage = nil
            }
        }
    }
}
