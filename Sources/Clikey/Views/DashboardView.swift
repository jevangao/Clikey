import SwiftUI

/// Clikey 主统计仪表盘（流畅液态玻璃 + 零抖动顶部切换）
struct DashboardView: View {
    @Bindable var appState: AppState
    @State private var showingSettingsSheet = false
    @State private var showingCalendarPopover = false
    @Namespace private var scopeNamespace
    @Environment(\.colorScheme) private var colorScheme

    private var palette: HeatmapPalette {
        appState.heatmapPalette
    }

    var body: some View {
        ZStack(alignment: .top) {
            // 1. 底层通透毛玻璃 + 柔和环境氛围光
            AmbientGlassBackdrop(palette: palette)

            // 2. 主滚动内容区
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 固定高度的日期 / 范围副栏（切换单日/周/月时页面零跳动）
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

                    // 顶部 KPI 概览卡片
                    kpiCardsRow

                    // 视觉主角：实体键盘热力图
                    KeyboardHeatmapView(
                        summary: appState.displayedSummary,
                        scaleMode: $appState.heatmapScaleMode,
                        palette: $appState.heatmapPalette,
                        selectedKeyCode: $appState.selectedKeyCode
                    )

                    // 分时段活跃分布图
                    HourlyChartView(
                        summary: appState.displayedSummary,
                        granularity: $appState.timeGranularity,
                        palette: palette,
                        selectedKeyCode: $appState.selectedKeyCode
                    )

                    // 下方双栏：Top 10 按键排行 + 鼠标使用统计
                    HStack(alignment: .top, spacing: 18) {
                        topKeysCard
                            .frame(maxWidth: .infinity)

                        MouseStatsView(
                            summary: appState.displayedSummary,
                            palette: palette,
                            trackMouseDistance: $appState.trackMouseDistance
                        )
                        .frame(maxWidth: .infinity)
                    }

                    footerPrivacyNote
                }
                .padding(.horizontal, 24)
                .padding(.top, 72)
                .padding(.bottom, 26)
            }

            // 3. 悬浮在顶部的原生液态玻璃控制条（三段式严格居中，切换时零挤压抖动）
            floatingGlassToolbar
        }
        .frame(minWidth: 980, minHeight: 720)
        .sheet(isPresented: $showingSettingsSheet) {
            SettingsView(appState: appState)
                .frame(width: 520, height: 500)
        }
    }

    // MARK: - 悬浮液态玻璃顶栏（三段固定位置，丝滑滑块切换）

    private var floatingGlassToolbar: some View {
        ZStack {
            // 中间：绝对居中的范围切换胶囊，永远纹丝不动
            scopeSegmentedCapsule

            // 左右两端：品牌胶囊 + 快捷操作按钮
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

                LiquidGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        glassIconButton(
                            systemName: appState.isPaused ? "play.fill" : "pause.fill",
                            tint: appState.isPaused ? .yellow.opacity(0.28) : nil,
                            help: appState.isPaused ? "恢复统计" : "暂停统计"
                        ) {
                            appState.togglePause()
                        }

                        glassIconButton(
                            systemName: "arrow.triangle.2.circlepath",
                            help: "立即将内存计数写入数据库并刷新"
                        ) {
                            Task { await appState.flushNow() }
                        }

                        glassIconButton(
                            systemName: "gearshape.fill",
                            help: "偏好设置与数据导出"
                        ) {
                            showingSettingsSheet = true
                        }
                    }
                }
            }
        }
        .padding(.leading, 82)
        .padding(.trailing, 24)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var scopeSegmentedCapsule: some View {
        HStack(spacing: 2) {
            ForEach(StatsDateScope.allCases) { scope in
                let isSelected = appState.selectedScope == scope
                Button {
                    guard appState.selectedScope != scope else { return }
                    withAnimation(.snappy(duration: 0.22, extraBounce: 0.04)) {
                        appState.selectedScope = scope
                    }
                } label: {
                    Text(scope.rawValue)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.20) : Color.white.opacity(0.92))
                                    .matchedGeometryEffect(id: "scopeActivePill", in: scopeNamespace)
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

    // MARK: - 固定高度日期导航与范围摘要栏（切换单日/周/月零跳动，纯 SwiftUI 日历弹窗）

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
                            Text(formattedSelectedDateTitle)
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
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.62))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.78), lineWidth: 0.8)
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
                    Text(scopeRangeDescription)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.62))
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.16 : 0.78), lineWidth: 0.8)
                        )
                )
            }

            Spacer()

            Text("累计总交互 \(appState.displayedSummary.totalAllEvents.formatted()) 次")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(height: 34)
    }

    private var formattedSelectedDateTitle: String {
        let day = DateSlotHelper.dayString(for: appState.selectedDate)
        return appState.isSelectedDateToday ? "\(day) · 今天" : day
    }

    private var scopeRangeDescription: String {
        switch appState.selectedScope {
        case .singleDay:
            return formattedSelectedDateTitle
        case .last7Days:
            let days = DateSlotHelper.dateStrings(lastDays: 7)
            let start = days.last ?? ""
            let end = days.first ?? ""
            return "最近 7 天汇总 · \(start) 至 \(end)"
        case .last30Days:
            let days = DateSlotHelper.dateStrings(lastDays: 30)
            let start = days.last ?? ""
            let end = days.first ?? ""
            return "最近 30 天汇总 · \(start) 至 \(end)"
        case .allTime:
            return "全部历史汇总 · 已记录 \(appState.availableDates.count) 天"
        }
    }

    private func glassIconButton(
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

    // MARK: - 权限引导玻璃横幅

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

    // MARK: - 顶部 KPI 毛玻璃卡片行

    private var kpiCardsRow: some View {
        let s = appState.displayedSummary
        let topKey = s.cachedTopKeys.first

        return HStack(spacing: 16) {
            kpiCard(
                title: "键盘敲击",
                value: s.totalKeystrokes.formatted(),
                subtitle: topKey.map { "最常按：\($0.displayName) (\($0.count.formatted()))" } ?? "等待敲击记录",
                icon: "keyboard.fill",
                tint: palette.accentColor
            )

            kpiCard(
                title: "鼠标点击",
                value: s.totalMouseClicks.formatted(),
                subtitle: "左键 \(s.mouseLeftClicks.formatted()) · 右键 \(s.mouseRightClicks.formatted())",
                icon: "computermouse.fill",
                tint: palette.secondaryColor
            )

            kpiCard(
                title: "滚轮 / 滚动",
                value: s.mouseScrolls.formatted(),
                subtitle: appState.trackMouseDistance
                    ? String(format: "移动约 %.1f 米", s.estimatedMouseMeters)
                    : "移动统计已关闭 · 省电",
                icon: "arrow.up.arrow.down.circle.fill",
                tint: .indigo
            )

            kpiCard(
                title: "峰值时段",
                value: s.peakHourBucket?.label ?? "--:--",
                subtitle: s.peakHourBucket.map { "该小时交互 \($0.totalCount.formatted()) 次" } ?? "暂无活跃数据",
                icon: "flame.fill",
                tint: .pink
            )
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, icon: String, tint: Color) -> some View {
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

            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.72)

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frostedCard(cornerRadius: 20, padding: 16)
    }

    // MARK: - Top 10 按键排行毛玻璃卡片（零 GeometryReader 高性能进度条）

    private var topKeysCard: some View {
        let items = appState.displayedSummary.topKeys(limit: 10)
        let maxVal = max(items.first?.count ?? 1, 1)

        return VStack(alignment: .leading, spacing: 14) {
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
                        let isSelected = appState.selectedKeyCode == item.keyCode
                        let ratio = max(0.03, Double(item.count) / Double(maxVal))
                        let barColor = palette.heatColor(for: max(0.18, ratio))

                        Button {
                            appState.selectedKeyCode = isSelected ? nil : item.keyCode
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

    // MARK: - 页脚隐私声明

    private var footerPrivacyNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(.green)
            Text("隐私承诺：Clikey 仅在本地 SQLite 按时段累加物理键位与鼠标次数，绝不记录输入顺序、明文或联网。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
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
                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.55))
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.75), lineWidth: 0.8)
                )
        )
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
