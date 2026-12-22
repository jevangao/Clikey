import SwiftUI

/// 顶部菜单栏点击弹出的液态毛玻璃快捷统计卡
struct MenuBarPopoverView: View {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    private var palette: HeatmapPalette {
        appState.heatmapPalette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 顶部标题与状态
            HStack {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: palette.previewColors,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 24, height: 24)
                        Text("C")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Clikey")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        HStack(spacing: 4) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 6, height: 6)
                            Text(statusLabel)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer()

                Button {
                    appState.togglePause()
                } label: {
                    Label(appState.isPaused ? "恢复" : "暂停", systemImage: appState.isPaused ? "play.fill" : "pause.fill")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .liquidGlassCapsule(interactive: true)
            }

            if appState.monitorState == .permissionRequired {
                VStack(alignment: .leading, spacing: 8) {
                    Text("尚未获得「输入监控」权限")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                    Text("授权后即可统计键盘与鼠标次数（若系统设置里已勾选但仍无效，请先点「-」移除旧条目再重新添加并重启）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("前往系统设置授权") {
                        appState.requestPermissionAndOpenSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.orange.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.8)
                        )
                )
            }

            // 今日实时汇总数字
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("今日实时统计")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if appState.isSecureInputActive {
                        Text("安全输入保护中")
                            .font(.caption2)
                            .foregroundStyle(.blue)
                    }
                }

                HStack(spacing: 8) {
                    miniMetric(title: "敲击", value: appState.todaySummary.totalKeystrokes.formatted(), color: palette.accentColor)
                    miniMetric(title: "点击", value: appState.todaySummary.totalMouseClicks.formatted(), color: palette.secondaryColor)
                    miniMetric(title: "滚轮", value: appState.todaySummary.mouseScrolls.formatted(), color: .indigo)
                }
            }

            // 今日 Top 5 高频键
            let top5 = appState.todaySummary.topKeys(limit: 5)
            if !top5.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("今日最常用按键")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(top5) { item in
                        HStack {
                            Text(item.displayName)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Spacer()
                            Text("\(item.count.formatted()) 次")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.04))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.12 : 0.6), lineWidth: 0.7)
                        )
                )
            }

            // 快捷操作按钮
            VStack(spacing: 8) {
                if appState.hasUnignoredUpdate, let release = appState.updateState.availableRelease {
                    Button {
                        NSApp.setActivationPolicy(.regular)
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "dashboard")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                            Text("发现新版本 \(release.tagName) · 前往更新")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(palette.accentColor)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.11))
                        )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    NSApp.setActivationPolicy(.regular)
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "dashboard")
                } label: {
                    Label("打开热力图与统计面板", systemImage: "sparkles.rectangle.stack")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accentColor)

                HStack(spacing: 8) {
                    if !appState.syncDirectoryPath.isEmpty {
                        Button {
                            Task { await appState.syncWithConfiguredDirectory(silent: false) }
                        } label: {
                            Label(appState.isSyncing ? "同步中" : "同步", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                        }
                        .buttonStyle(.plain)
                        .liquidGlassCapsule(interactive: true)
                        .disabled(appState.isSyncing)
                    }

                    Button {
                        Task { await appState.flushNow() }
                    } label: {
                        Label("立即保存", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCapsule(interactive: true)

                    Button {
                        appState.flushSynchronouslyForTermination()
                        NSApp.terminate(nil)
                    } label: {
                        Label("退出", systemImage: "power")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .liquidGlassCapsule(interactive: true)
                }
            }
        }
        .padding(15)
        .frame(width: 304)
        .onAppear {
            appState.refreshTodaySummaryNow()
        }
    }

    private var statusColor: Color {
        if appState.monitorState == .permissionRequired { return .red }
        if appState.isPaused { return .yellow }
        if appState.monitorState == .running { return .green }
        return .gray
    }

    private var statusLabel: String {
        if appState.monitorState == .permissionRequired { return "需要授权" }
        if appState.isPaused { return "已暂停" }
        if appState.monitorState == .running { return "运行中" }
        return "未运行"
    }

    private func miniMetric(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(color.opacity(colorScheme == .dark ? 0.16 : 0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(color.opacity(0.24), lineWidth: 0.8)
                )
        )
    }
}
