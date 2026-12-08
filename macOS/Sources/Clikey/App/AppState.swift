import Foundation
import AppKit
import Observation

/// 全局应用状态中心：协调底层监听、内存实时叠加、定时落盘与仪表盘查询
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

    // 展示数据（实时融合了已落盘基线 + 内存未落盘增量）
    private(set) var todaySummary: UsageSummary = .empty
    private(set) var displayedSummary: UsageSummary = .empty
    private(set) var menuBarKeystrokes: Int = 0
    private(set) var scopeRangeDescription: String = ""
    private(set) var availableDates: [String] = []
    private(set) var lastFlushDate: Date? = nil
    private(set) var statusBannerMessage: String? = nil
    private(set) var isDashboardVisible: Bool = true

    // MARK: - 内部服务与缓存基线
    let database: StatsDatabase
    private let monitor: InputMonitor

    private var todayDayString: String = DateSlotHelper.dayString()
    private var todayBaseline: UsageSummary = .empty
    private var displayedBaseline: UsageSummary = .empty
    /// 正在异步写入 SQLite 的那批增量（防止刷盘瞬间 UI 数字抖动）
    private var inFlightDelta = MonitorDeltaSnapshot()
    /// 防止快速连点切换日期范围时旧查询覆盖新查询
    private var reloadGeneration: UInt64 = 0
    /// 避免滚动或空闲时无变化触发不必要的全视图重绘
    private var lastLiveEventSignature: (Int, Int) = (-1, -1)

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

        self.database = StatsDatabase()
        self.monitor = InputMonitor()

        updateScopeRangeDescription()
        setupLifecycleObservers()
        applyMonitorConfig()
        startMonitoringIfPossible()

        Task {
            await reloadAllBaselines()
        }

        startTimers()
    }

    func setDashboardVisible(_ visible: Bool) {
        guard isDashboardVisible != visible else { return }
        isDashboardVisible = visible
        if visible {
            refreshLiveSummaries(force: true)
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

    // MARK: - 落盘与数据刷新

    func flushNow() async {
        let drained = monitor.drainPendingSnapshot()
        guard !drained.isEmpty else {
            refreshLiveSummaries()
            return
        }

        inFlightDelta.merge(drained)
        await database.apply(delta: drained)
        inFlightDelta = MonitorDeltaSnapshot()
        lastFlushDate = Date()

        // 直接将刚落盘的增量合并到内存基线，避免每次存盘全查 3 次 SQLite
        todayBaseline = merge(baseline: todayBaseline, delta: drained, allowedDates: [todayDayString])
        let scopeDates = targetDatesForCurrentScope().map(Set.init)
        displayedBaseline = merge(baseline: displayedBaseline, delta: drained, allowedDates: scopeDates)

        if drained.keyDeltas.contains(where: { $0.key.date == todayDayString && $0.value > 0 }),
           !availableDates.contains(todayDayString) {
            availableDates.insert(todayDayString, at: 0)
            if selectedScope == .allTime {
                updateScopeRangeDescription()
            }
        }

        lastLiveEventSignature = (-1, -1)
        refreshLiveSummaries(force: true)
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
        async let todayTask = database.fetchSummary(dates: [todayDayString])
        async let displayedTask = database.fetchSummary(dates: targetDatesForCurrentScope())
        async let datesTask = database.fetchAvailableDates()

        let (t, d, dates) = await (todayTask, displayedTask, datesTask)
        guard gen == reloadGeneration else { return }
        todayBaseline = t
        displayedBaseline = d
        availableDates = dates
        updateScopeRangeDescription()
        lastLiveEventSignature = (-1, -1)
        refreshLiveSummaries(force: true)
    }

    func reloadDisplayedBaseline() async {
        reloadGeneration &+= 1
        let gen = reloadGeneration
        let dates = targetDatesForCurrentScope()
        let result = await database.fetchSummary(dates: dates)
        guard gen == reloadGeneration else { return }
        displayedBaseline = result
        lastLiveEventSignature = (-1, -1)
        refreshLiveSummaries(force: true)
    }

    // MARK: - 导出与清除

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
            // 授权后无缝启动监听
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
            for (bucket, count) in liveDelta.keyDeltas where count > 0 && bucket.date == todayDayString {
                if !EventKey.isMouseKey(bucket.keyCode) {
                    todayDeltaKeystrokes += count
                }
            }
            let nextCount = todayBaseline.totalKeystrokes + todayDeltaKeystrokes
            if menuBarKeystrokes != nextCount {
                menuBarKeystrokes = nextCount
            }
            return
        }

        let nextToday = merge(baseline: todayBaseline, delta: liveDelta, allowedDates: [todayDayString])
        if todaySummary != nextToday {
            todaySummary = nextToday
        }
        if menuBarKeystrokes != nextToday.totalKeystrokes {
            menuBarKeystrokes = nextToday.totalKeystrokes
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
    }

    private func showBanner(_ text: String) {
        statusBannerMessage = text
        Task {
            try? await Task.sleep(for: .seconds(3.5))
            if statusBannerMessage == text {
                statusBannerMessage = nil
            }
        }
    }
}
