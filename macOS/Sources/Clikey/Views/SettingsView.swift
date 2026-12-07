import SwiftUI

/// 偏好设置、权限状态与数据导出/清理面板
struct SettingsView: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showingClearConfirm = false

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
                        Text("1. 底层采用只读监听（.listenOnly），绝不拦截或修改按键。\n2. 仅按「日期 + 半小时时段 + 键位」累加计数，不保存按键顺序与字符。\n3. 在系统密码框等安全输入场景下，macOS 会自动屏蔽监听。")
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
            }
            .formStyle(.grouped)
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
}
