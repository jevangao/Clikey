import SwiftUI
import AppKit

@main
struct ClikeyApp: App {
    @NSApplicationDelegateAdaptor(ClikeyAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        // 1. 主统计面板窗口（无边框通透毛玻璃窗口）
        Window("Clikey 键鼠统计", id: "dashboard") {
            DashboardView(appState: appState)
                .onAppear {
                    appDelegate.appState = appState
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 820)
        .windowResizability(.contentMinSize)

        // 2. 顶部菜单栏常驻图标与弹窗
        MenuBarExtra {
            MenuBarPopoverView(appState: appState)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: appState.monitorState == .permissionRequired ? "keyboard.badge.exclamationmark" : "keyboard")
                if appState.todaySummary.totalKeystrokes > 0 {
                    Text(formatCompactCount(appState.todaySummary.totalKeystrokes))
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }

    private func formatCompactCount(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }
}

/// 处理应用退出前的紧急刷盘与窗口唤醒
final class ClikeyAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 允许应用在打开主窗口时正常获焦（Cmd+Tab 可见），同时常驻顶部菜单栏
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭主统计窗口后继续在顶部菜单栏静默后台统计，不退出应用！
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            appState?.flushSynchronouslyForTermination()
        }
    }
}
