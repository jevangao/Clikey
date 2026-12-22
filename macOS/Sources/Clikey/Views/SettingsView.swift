import SwiftUI

/// 偏好设置、系统集成、多配列、跨设备幂等整合与数据导出面板
struct SettingsView: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showingClearConfirm = false
    @State private var editableDeviceName: String = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Clikey 偏好设置")
                    .font(.headline)
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            Form {
                Section("系统集成与启动行为") {
                    Toggle(isOn: $appState.launchAtLogin) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开机自动启动")
                            Text("基于 macOS 原生 SMAppService，状态：\(LaunchAtLoginManager.statusDescription)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $appState.startMinimized) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启动时静默驻留菜单栏")
                            Text("打开应用后不弹出主统计窗口，安静在后台开始统计。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $appState.hideDockWhenClosed) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("关闭窗口时隐藏 Dock 图标（纯菜单栏模式）")
                            Text("仅在打开统计面板时显示 Dock 图标，关闭后完全隐身于顶部菜单栏。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Picker("菜单栏显示内容", selection: $appState.menuBarDisplayMode) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                }

                Section("键盘配列") {
                    Picker("物理键盘配列", selection: $appState.selectedLayoutId) {
                        ForEach(KeyboardLayoutCatalog.all) { layout in
                            Text("\(layout.name)（\(layout.keyCount)键）").tag(layout.id)
                        }
                    }
                    Text(appState.activeLayout.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("跨设备数据整合（macOS & Windows 幂等互通）") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("本机设备名称")
                            Text("ID: \(appState.database.localDeviceId.prefix(12))...")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("设备名称", text: $editableDeviceName)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 170)
                        Button("保存") {
                            appState.updateLocalDeviceName(editableDeviceName)
                        }
                        .controlSize(.small)
                        .disabled(editableDeviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("零服务器共享同步目录（推荐多设备使用）")
                                Text(appState.syncDirectoryPath.isEmpty
                                     ? "未配置 · 可指定 iCloud Drive / OneDrive / Syncthing 目录，每台设备独立写入 JSON，零冲突且重复同步绝不翻倍"
                                     : appState.syncDirectoryPath)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button("选择目录") {
                                appState.chooseSyncDirectory()
                            }
                            .controlSize(.small)
                        }

                        if !appState.syncDirectoryPath.isEmpty {
                            HStack(spacing: 8) {
                                Toggle("每 5 分钟自动后台同步", isOn: $appState.autoSyncEnabled)
                                    .font(.caption)
                                Spacer()
                                Button(appState.isSyncing ? "同步中..." : "立即同步") {
                                    Task { await appState.syncWithConfiguredDirectory(silent: false) }
                                }
                                .controlSize(.small)
                                .disabled(appState.isSyncing)

                                Button("解除绑定", role: .destructive) {
                                    appState.clearSyncDirectory()
                                }
                                .controlSize(.small)
                            }
                        }
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("手动合并外部数据库")
                            Text("直接导入另一台 Mac 或 Windows 的 clikey.sqlite，按设备 ID 幂等取最大值合并。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("导入 clikey.sqlite...") {
                            appState.mergeExternalSQLite()
                        }
                        .controlSize(.small)
                    }

                    if !appState.syncedDevices.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("已整合设备（\(appState.syncedDevices.count) 台）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(appState.syncedDevices) { dev in
                                HStack(spacing: 6) {
                                    Image(systemName: dev.platform.lowercased() == "windows" ? "desktopcomputer" : "laptopcomputer")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(dev.deviceName)
                                        .font(.caption.weight(.medium))
                                    if dev.deviceId == appState.database.localDeviceId {
                                        Text("本机")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    Spacer()
                                    Text(dev.platformDisplayName)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("采集与省电") {
                    Toggle(isOn: $appState.trackMouseDistance) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("统计鼠标移动距离（默认关闭）")
                            Text("鼠标移动每秒会触发上百次事件，关闭状态完全不订阅移动事件以保持极低耗电。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(isOn: $appState.ignoreAutoRepeat) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("忽略长按自动重复")
                            Text("按住某键不放时仅记 1 次按下，避免长按删除键或方向键拉偏热力图。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Picker("自动存盘间隔", selection: $appState.flushIntervalSeconds) {
                        Text("每 15 秒").tag(15)
                        Text("每 30 秒（推荐）").tag(30)
                        Text("每 60 秒").tag(60)
                    }
                }

                Section("隐私与系统权限") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("输入监控权限（必需）")
                            Text(appState.hasInputMonitoringPermission ? "已授权" : "未授权（重新打包后若仍显示已勾选，请先移除旧条目再重新添加并重启）")
                                .font(.caption)
                                .foregroundStyle(appState.hasInputMonitoringPermission ? .green : .orange)
                        }
                        Spacer()
                        Button("打开系统设置") {
                            appState.requestPermissionAndOpenSettings()
                        }
                        .controlSize(.small)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("隐私保护机制")
                            .font(.subheadline.weight(.medium))
                        Text("1. 底层采用只读监听（.listenOnly），绝不拦截或修改按键。\n2. 仅按「设备 + 日期 + 半小时时段 + 键位」累加计数，不保存按键顺序与字符。\n3. 在系统密码框等安全输入场景下，macOS 会自动屏蔽监听。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }

                Section("数据存储与导出") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("本地 SQLite 数据库")
                            Text(appState.database.databaseURL.path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("在访达中显示") {
                            appState.revealDatabaseInFinder()
                        }
                        .controlSize(.small)
                    }

                    HStack(spacing: 10) {
                        Button("导出当前范围 JSON") {
                            appState.exportCurrentData(asJSON: true)
                        }
                        Button("导出当前范围 CSV") {
                            appState.exportCurrentData(asJSON: false)
                        }
                    }

                    HStack {
                        Text("已记录活跃天数：\(appState.availableDates.count) 天")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("清空所有统计数据", role: .destructive) {
                            showingClearConfirm = true
                        }
                        .controlSize(.small)
                    }
                }

                Section("软件更新") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前版本：Clikey v\(appState.currentAppVersion)")
                                .font(.subheadline.weight(.medium))
                            Text(updateStatusText)
                                .font(.caption)
                                .foregroundStyle(updateStatusColor)
                        }
                        Spacer()
                        Button(appState.updateState == .checking ? "检查中..." : "检查更新") {
                            Task { await appState.checkForUpdates(manual: true) }
                        }
                        .controlSize(.small)
                        .disabled(appState.updateState.isBusy)

                        if let release = appState.updateState.availableRelease {
                            Button("下载并安装 \(release.tagName)") {
                                Task { await appState.installAvailableUpdate() }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(appState.updateState.isBusy)
                        }
                    }

                    if case .downloading(_, let progress) = appState.updateState {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: progress, total: 1.0)
                            Text("正在下载更新包：\(Int((progress * 100).rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let release = appState.updateState.availableRelease {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("新版本说明（\(release.tagName)）")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("打开 GitHub 发布页") {
                                    appState.openReleasePage()
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }
                            Text(release.conciseNotes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }

                    Toggle(isOn: $appState.autoCheckUpdates) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启动时自动检查更新")
                            Text("每 24 小时仅向 GitHub Releases 查询公开版本号，下载时校验 SHA-256，绝不上传任何键鼠数据。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Text("提示：若自动更新后因无开发者证书签名导致按键不计数，在系统「输入监控」重新勾选一次 Clikey 即可。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("发布页") {
                            appState.openReleasePage()
                        }
                        .controlSize(.small)
                    }
                }
            }
            .formStyle(.grouped)
        }
        .onAppear {
            editableDeviceName = appState.database.localDeviceName
        }
        .confirmationDialog(
            "确定要清空全部键鼠统计数据吗？",
            isPresented: $showingClearConfirm,
            titleVisibility: .visible
        ) {
            Button("确认清空", role: .destructive) {
                Task { await appState.clearAllStats() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("该操作将删除本地 SQLite 中的全部历史统计记录，且无法撤销。")
        }
    }

    private var updateStatusText: String {
        switch appState.updateState {
        case .idle:
            return "可通过 GitHub Releases 自动检查并原地更新"
        case .checking:
            return "正在查询 GitHub Releases 最新版本..."
        case .upToDate(_, let checkedAt):
            return "已是最新版本（检查于 \(checkedAt.formatted(date: .omitted, time: .shortened))）"
        case .available(let release):
            return "发现新版本 \(release.tagName)，支持 SHA-256 校验与一键原地更新"
        case .downloading(let release, let progress):
            return "正在下载 \(release.tagName)（\(Int((progress * 100).rounded()))%）..."
        case .verifying(let release):
            return "正在校验 \(release.tagName) 安装包 SHA-256..."
        case .installing(let release):
            return "正在替换安装 \(release.tagName) 并重启应用..."
        case .manualInstallRequired(_, let message):
            return message
        case .failed(let message):
            return message
        }
    }

    private var updateStatusColor: Color {
        switch appState.updateState {
        case .available, .downloading, .verifying, .installing:
            return .accentColor
        case .upToDate:
            return .green
        case .manualInstallRequired:
            return .orange
        case .failed:
            return .red
        case .idle, .checking:
            return .secondary
        }
    }
}
