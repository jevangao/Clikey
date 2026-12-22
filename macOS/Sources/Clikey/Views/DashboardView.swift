import SwiftUI

/// Clikey 主统计仪表盘（固定顶栏 + 独立滚动区 + 值类型子视图隔离，确保丝滑 120fps）
struct DashboardView: View {
    @Bindable var appState: AppState
    @State private var showingSettingsSheet = false
    @State private var showingCalendarPopover = false
    @Environment(\.colorScheme) private var colorScheme

    private var palette: HeatmapPalette {
        appState.heatmapPalette
    }

    var body: some View {
        ZStack {
            AmbientGlassBackdrop(palette: palette)

            VStack(spacing: 0) {
                // 1. 顶部固定控制栏（不与 ScrollView 叠层重合成）
                topToolbar

                Divider()
                    .opacity(colorScheme == .dark ? 0.25 : 0.45)

                // 2. 独立滚动内容区
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        scopeSubtitleBar

                        if appState.monitorState == .permissionRequired {
                            permissionBanner
                        }

                        if let banner = appState.statusBannerMessage {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text(banner)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .liquidGlassCapsule(tint: .green.opacity(0.24))
                        }

                        if appState.shouldShowUpdateBanner {
                            updateBanner
                        }

                        // 顶部 KPI 卡片行（单日模式附带较昨日环比徽章）
                        KpiCardsRowView(
                            summary: appState.displayedSummary,
                            previousSummary: appState.selectedScope == .singleDay ? appState.previousDaySummary : nil,
                            palette: palette,
                            trackMouseDistance: appState.trackMouseDistance
                        )
                        .equatable()

                        // 视觉主角：多配列双层 Canvas 键盘热力图
                        KeyboardHeatmapView(
                            summary: appState.displayedSummary,
                            layout: appState.activeLayout,
                            selectedLayoutId: $appState.selectedLayoutId,
                            scaleMode: $appState.heatmapScaleMode,
                            palette: $appState.heatmapPalette,
                            selectedKeyCode: $appState.selectedKeyCode
                        )

                        // 分时段活跃分布图 + 多日按天趋势图
                        HourlyChartView(
                            summary: appState.displayedSummary,
                            scope: appState.selectedScope,
                            dailyTotals: appState.dailyTotals,
                            granularity: $appState.timeGranularity,
                            palette: palette,
                            selectedKeyCode: $appState.selectedKeyCode,
                            onSelectDate: { dateStr in
                                appState.jumpToDateString(dateStr)
                            }
                        )

                        // 下方双栏：Top 10 按键排行 + 鼠标使用统计
                        HStack(alignment: .top, spacing: 18) {
                            TopKeysCardView(
                                items: appState.displayedSummary.topKeys(limit: 10),
                                palette: palette,
                                selectedKeyCode: $appState.selectedKeyCode
                            )
                            .frame(maxWidth: .infinity)

                            MouseStatsView(
                                summary: appState.displayedSummary,
                                palette: palette,
                                trackMouseDistance: $appState.trackMouseDistance
                            )
                            .frame(maxWidth: .infinity)
                        }

                        // 左右手与十指人体工学负载均衡洞察
                        ErgonomicsView(
                            ergonomics: appState.displayedSummary.ergonomics,
                            palette: palette
                        )
                        .equatable()

                        // 全年 365 天活跃贡献热力图
                        ActivityCalendarView(
                            dailyTotals: appState.dailyTotals,
                            palette: palette,
                            onSelectDate: { dateStr in
                                appState.jumpToDateString(dateStr)
                            }
                        )

                        footerPrivacyNote
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 18)
                    .padding(.bottom, 26)
                }
            }
        }
        .frame(minWidth: 1020, minHeight: 740)
        .onAppear {
            appState.setDashboardVisible(true)
        }
        .onDisappear {
            appState.setDashboardVisible(false)
        }
        .sheet(isPresented: $showingSettingsSheet) {
            SettingsView(appState: appState)
                .frame(width: 560, height: 600)
        }
    }

    // MARK: - 顶部固定工具栏

    private var topToolbar: some View {
        ZStack {
            scopeSegmentedCapsule

            HStack {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: palette.previewColors,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 26, height: 26)
                        Text("C")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Clikey")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        statusIndicator
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 14)
                .padding(.vertical, 6)
                .liquidGlassCapsule()

                Spacer()

                HStack(spacing: 8) {
                    // 分享海报菜单
                    Menu {
                        Button {
                            appState.copyShareCardToClipboard(isDark: colorScheme == .dark)
                        } label: {
                            Label("复制高清报告海报到剪贴板", systemImage: "doc.on.clipboard")
                        }
                        Button {
                            appState.saveShareCardPNG(isDark: colorScheme == .dark)
                        } label: {
                            Label("导出高清报告海报 PNG...", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 34, height: 34)
                            .contentShape(Circle())
                            .liquidGlassCircle(interactive: true)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 34, height: 34)
                    .help("生成并分享键鼠报告海报")

                    if !appState.syncDirectoryPath.isEmpty {
                        toolbarIconButton(
                            systemName: "arrow.triangle.2.circlepath.circle",
                            tint: appState.isSyncing ? palette.secondaryColor.opacity(0.25) : nil,
                            help: "立即与共享目录跨设备同步"
                        ) {
                            Task { await appState.syncWithConfiguredDirectory(silent: false) }
                        }
                    }

                    toolbarIconButton(
                        systemName: appState.isPaused ? "play.fill" : "pause.fill",
                        tint: appState.isPaused ? .yellow.opacity(0.28) : nil,
                        help: appState.isPaused ? "恢复统计" : "暂停统计"
                    ) {
                        appState.togglePause()
                    }

                    toolbarIconButton(
                        systemName: "arrow.triangle.2.circlepath",
                        help: "立即将内存计数写入数据库并刷新"
                    ) {
                        Task { await appState.flushNow() }
                    }

                    ZStack(alignment: .topTrailing) {
                        toolbarIconButton(
                            systemName: "gearshape.fill",
                            help: "偏好设置、跨设备整合与软件更新"
                        ) {
                            showingSettingsSheet = true
                        }
                        if appState.hasUnignoredUpdate {
                            Circle()
                                .fill(palette.accentColor)
                                .frame(width: 8, height: 8)
                                .offset(x: -2, y: 2)
                                .allowsHitTesting(false)
                        }
                    }
                }
            }
        }
        .padding(.leading, 78)
        .padding(.trailing, 24)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    private var scopeSegmentedCapsule: some View {
        HStack(spacing: 2) {
            ForEach(StatsDateScope.allCases) { scope in
                let isSelected = appState.selectedScope == scope
                Button {
                    guard appState.selectedScope != scope else { return }
                    appState.selectedScope = scope
                } label: {
                    Text(scope.rawValue)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.20) : Color.white.opacity(0.95))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .liquidGlassCapsule(interactive: true)
    }

    // MARK: - 固定高度日期导航与范围摘要栏

    private var scopeSubtitleBar: some View {
        HStack(spacing: 10) {
            if appState.selectedScope == .singleDay {
                HStack(spacing: 4) {
                    Button {
                        appState.stepDate(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("前一天")

                    Button {
                        showingCalendarPopover.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar")
                                .font(.caption)
                                .foregroundStyle(palette.accentColor)
                            Text(appState.scopeRangeDescription)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showingCalendarPopover, arrowEdge: .bottom) {
                        VStack(spacing: 8) {
                            DatePicker(
                                "选择日期",
                                selection: $appState.selectedDate,
                                in: ...Date(),
                                displayedComponents: .date
                            )
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .onChange(of: appState.selectedDate) { _, _ in
                                showingCalendarPopover = false
                            }

                            if !appState.isSelectedDateToday {
                                Button("回到今天") {
                                    appState.jumpToToday()
                                    showingCalendarPopover = false
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.accentColor)
                                .controlSize(.small)
                            }
                        }
                        .padding(12)
                    }

                    Button {
                        appState.stepDate(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(appState.isSelectedDateToday)
                    .opacity(appState.isSelectedDateToday ? 0.3 : 1.0)
                    .help("后一天")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
                        .overlay(
                            Capsule()
                                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08), lineWidth: 0.8)
                        )
                )

                if !appState.isSelectedDateToday {
                    Button("回到今天") {
                        appState.jumpToToday()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(palette.accentColor.opacity(0.14)))
                    .buttonStyle(.plain)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.caption)
                        .foregroundStyle(palette.accentColor)
                    Text(appState.scopeRangeDescription)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
                        .overlay(
                            Capsule()
                                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08), lineWidth: 0.8)
                        )
                )
            }

            if appState.syncedDevices.count > 1 {
                Button {
                    showingSettingsSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "laptopcomputer.and.iphone")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryColor)
                        Text("已整合 \(appState.syncedDevices.count) 台设备")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(palette.secondaryColor.opacity(colorScheme == .dark ? 0.14 : 0.10))
                    )
                }
                .buttonStyle(.plain)
                .help("点击管理跨设备同步设置")
            }

            Spacer()

            Text("累计总交互 \(appState.displayedSummary.totalAllEvents.formatted()) 次")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(height: 34)
    }

    private func toolbarIconButton(
        systemName: String,
        tint: Color? = nil,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .liquidGlassCircle(tint: tint, interactive: true)
        .help(help)
    }

    private var statusIndicator: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(statusText)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            if appState.isSecureInputActive {
                Text("· 安全输入")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.blue)
            }
        }
    }

    private var statusColor: Color {
        if appState.monitorState == .permissionRequired { return .red }
        if appState.isPaused { return .yellow }
        if appState.monitorState == .running { return .green }
        return .gray
    }

    private var statusText: String {
        if appState.monitorState == .permissionRequired { return "需输入监控权限" }
        if appState.isPaused { return "已暂停" }
        if appState.monitorState == .running { return "实时统计中" }
        return "未运行"
    }

    // MARK: - 权限引导横幅

    private var permissionBanner: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.20))
                    .frame(width: 40, height: 40)
                Image(systemName: "lock.shield.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("需要开启 macOS「输入监控」权限才能开始统计")
                    .font(.headline)
                Text("请前往「系统设置 → 隐私与安全性 → 输入监控」勾选 Clikey（若列表已有旧条目但仍提示未授权，请先点「-」移除后重新添加并重启应用）。Clikey 仅做本地计数累加，绝不记录输入顺序或密码。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("重新检测") {
                appState.startMonitoringIfPossible()
            }
            .buttonStyle(.bordered)

            Button("前往授权") {
                appState.requestPermissionAndOpenSettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .frostedCard(cornerRadius: 18, padding: 16)
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.45), lineWidth: 1.2)
        }
    }

    // MARK: - 新版本自动更新横幅

    @ViewBuilder
    private var updateBanner: some View {
        switch appState.updateState {
        case .available(let release):
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title3)
                    .foregroundStyle(palette.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("发现新版本 \(release.tagName)（当前 v\(appState.currentAppVersion)）")
                        .font(.subheadline.weight(.semibold))
                    Text("通过 GitHub Releases 官方校验包原地更新并自动重启，原有数据完整保留。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("立即更新") {
                    Task { await appState.installAvailableUpdate() }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accentColor)
                .controlSize(.small)

                Button("查看详情") {
                    appState.openReleasePage()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("跳过") {
                    appState.skipAvailableUpdate()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(palette.accentColor.opacity(0.32), lineWidth: 1)
                    )
            )

        case .downloading(let release, let progress):
            HStack(spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 4) {
                    Text("正在下载 \(release.tagName) 更新包（\(Int((progress * 100).rounded()))%）")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    ProgressView(value: progress, total: 1.0)
                        .tint(palette.accentColor)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(palette.accentColor.opacity(0.32), lineWidth: 1)
                    )
            )

        case .verifying(let release):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在校验 \(release.tagName) 安装包 SHA-256 完整性...")
                    .font(.subheadline.weight(.medium))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .liquidGlassCapsule(tint: palette.accentColor.opacity(0.18))

        case .installing(let release):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("正在安装 \(release.tagName) 并准备重启 Clikey...")
                    .font(.subheadline.weight(.medium))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .liquidGlassCapsule(tint: palette.accentColor.opacity(0.18))

        case .manualInstallRequired(let release, let message):
            HStack(spacing: 12) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("新版 \(release.tagName) 已准备就绪")
                        .font(.subheadline.weight(.semibold))
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("打开发布页") {
                    appState.openReleasePage()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.orange.opacity(colorScheme == .dark ? 0.14 : 0.09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
                    )
            )

        default:
            EmptyView()
        }
    }

    // MARK: - 页脚隐私声明

    private var footerPrivacyNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(.green)
            Text("隐私承诺：Clikey 仅在本地 SQLite 按时段累加物理键位与鼠标次数，绝不记录输入顺序或上传任何键鼠数据。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if let synced = appState.lastSyncDate {
                Text("上次同步 \(synced.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Text("·").foregroundStyle(.tertiary)
            }
            if let flushed = appState.lastFlushDate {
                Text("上次存盘 \(flushed.formatted(date: .omitted, time: .standard))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            Capsule()
                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color(nsColor: .controlBackgroundColor))
                .overlay(
                    Capsule()
                        .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08), lineWidth: 0.8)
                )
        )
    }
}

// MARK: - 独立隔离子视图：KPI 概览卡片行（支持单日环比徽章）

private struct KpiCardsRowView: View, Equatable {
    let summary: UsageSummary
    let previousSummary: UsageSummary?
    let palette: HeatmapPalette
    let trackMouseDistance: Bool
    @Environment(\.colorScheme) private var colorScheme

    nonisolated static func == (lhs: KpiCardsRowView, rhs: KpiCardsRowView) -> Bool {
        lhs.summary == rhs.summary &&
        lhs.previousSummary == rhs.previousSummary &&
        lhs.palette == rhs.palette &&
        lhs.trackMouseDistance == rhs.trackMouseDistance
    }

    var body: some View {
        let topKey = summary.cachedTopKeys.first
        let activeHours = Double(summary.activeHalfHourSlots) * 0.5
        let peakSubtitle: String = {
            if let peak = summary.peakHourBucket {
                return activeHours > 0
                    ? "该小时 \(peak.totalCount.formatted()) 次 · 活跃约 \(String(format: "%.1f", activeHours))h"
                    : "该小时交互 \(peak.totalCount.formatted()) 次"
            }
            return "暂无活跃数据"
        }()

        HStack(spacing: 16) {
            kpiCard(
                title: "键盘敲击",
                value: summary.totalKeystrokes.formatted(),
                subtitle: topKey.map { "最常按：\($0.displayName) (\($0.count.formatted()))" } ?? "等待敲击记录",
                deltaBadge: deltaPercentText(current: summary.totalKeystrokes, previous: previousSummary?.totalKeystrokes),
                icon: "keyboard.fill",
                tint: palette.accentColor
            )

            kpiCard(
                title: "鼠标点击",
                value: summary.totalMouseClicks.formatted(),
                subtitle: "左键 \(summary.mouseLeftClicks.formatted()) · 右键 \(summary.mouseRightClicks.formatted())",
                deltaBadge: deltaPercentText(current: summary.totalMouseClicks, previous: previousSummary?.totalMouseClicks),
                icon: "computermouse.fill",
                tint: palette.secondaryColor
            )

            kpiCard(
                title: "滚轮 / 滚动",
                value: summary.mouseScrolls.formatted(),
                subtitle: trackMouseDistance
                    ? String(format: "移动约 %.1f 米", summary.estimatedMouseMeters)
                    : "移动统计已关闭 · 省电",
                deltaBadge: deltaPercentText(current: summary.mouseScrolls, previous: previousSummary?.mouseScrolls),
                icon: "arrow.up.arrow.down.circle.fill",
                tint: .indigo
            )

            kpiCard(
                title: "峰值时段",
                value: summary.peakHourBucket?.label ?? "--:--",
                subtitle: peakSubtitle,
                deltaBadge: nil,
                icon: "flame.fill",
                tint: .pink
            )
        }
    }

    private func deltaPercentText(current: Int, previous: Int?) -> (text: String, positive: Bool)? {
        guard let prev = previous, prev > 0 else { return nil }
        let pct = Int((Double(current - prev) / Double(prev) * 100.0).rounded())
        if pct == 0 { return ("较昨日持平", true) }
        return pct > 0 ? ("+\(pct)%", true) : ("\(pct)%", false)
    }

    private func kpiCard(
        title: String,
        value: String,
        subtitle: String,
        deltaBadge: (text: String, positive: Bool)?,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                ZStack {
                    Circle()
                        .fill(tint.opacity(colorScheme == .dark ? 0.22 : 0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                if let badge = deltaBadge {
                    Text(badge.text)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(badge.positive ? .green : .orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill((badge.positive ? Color.green : Color.orange).opacity(colorScheme == .dark ? 0.18 : 0.12))
                        )
                }
            }

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCard(cornerRadius: 20, padding: 16)
    }
}

// MARK: - 独立隔离子视图：Top 10 按键排行卡片

private struct TopKeysCardView: View {
    let items: [KeyRankItem]
    let palette: HeatmapPalette
    @Binding var selectedKeyCode: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let maxVal = max(items.first?.count ?? 1, 1)

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.accentColor.opacity(0.18))
                        .frame(width: 32, height: 32)
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.accentColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("最常用按键 Top 10")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                    Text(items.isEmpty ? "开始打字后自动统计排名" : "点击条目联动高亮热力图与时段分布")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "keyboard")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("暂无按键排行数据")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 52)
            } else {
                VStack(spacing: 7) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isSelected = selectedKeyCode == item.keyCode
                        let ratio = max(0.03, Double(item.count) / Double(maxVal))
                        let barColor = palette.heatColor(for: max(0.18, ratio))

                        Button {
                            selectedKeyCode = isSelected ? nil : item.keyCode
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(index < 3 ? .white : .secondary)
                                    .frame(width: 20, height: 20)
                                    .background {
                                        if index < 3 {
                                            Circle().fill(barColor.gradient)
                                        } else {
                                            Circle().fill(Color.primary.opacity(0.06))
                                        }
                                    }

                                Text(item.displayName)
                                    .font(.subheadline.weight(.medium))
                                    .frame(width: 108, alignment: .leading)
                                    .lineLimit(1)

                                CapsuleProgressBar(
                                    ratio: ratio,
                                    color: barColor,
                                    trackOpacity: colorScheme == .dark ? 0.10 : 0.07
                                )
                                .frame(height: 7)

                                Text(item.count.formatted())
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .frame(width: 54, alignment: .trailing)

                                Text(String(format: "%.1f%%", item.ratio * 100))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 40, alignment: .trailing)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? palette.accentColor.opacity(colorScheme == .dark ? 0.20 : 0.14) : .clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(isSelected ? palette.accentColor.opacity(0.5) : .clear, lineWidth: 1)
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frostedCard(cornerRadius: 22, padding: 20)
    }
}

/// 零 GeometryReader、零离屏阴影的高性能胶囊进度条
struct CapsuleProgressBar: View {
    let ratio: Double
    let color: Color
    var trackOpacity: Double = 0.08

    var body: some View {
        let clamped = min(1.0, max(0.0, ratio))
        Capsule()
            .fill(Color.primary.opacity(trackOpacity))
            .overlay(alignment: .leading) {
                if clamped > 0 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.78), color],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .scaleEffect(x: clamped, y: 1.0, anchor: .leading)
                }
            }
            .clipShape(Capsule())
    }
}
