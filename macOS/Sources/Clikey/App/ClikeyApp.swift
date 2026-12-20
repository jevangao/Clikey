import SwiftUI
import AppKit

@main
struct ClikeyApp: App {
    @NSApplicationDelegateAdaptor(ClikeyAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        // 1. 主统计面板窗口
        Window("Clikey 键鼠统计", id: "dashboard") {
            DashboardView(appState: appState)
                .onAppear {
                    appDelegate.appState = appState
                    if appState.startMinimized && !appDelegate.didHandleInitialMinimize {
                        appDelegate.didHandleInitialMinimize = true
                        DispatchQueue.main.async {
                            NSApp.windows.first(where: { $0.title == "Clikey 键鼠统计" })?.close()
                        }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 860)
        .windowResizability(.contentMinSize)

        // 2. 顶部菜单栏常驻图标与弹窗
        MenuBarExtra {
            MenuBarPopoverView(appState: appState)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: appState.monitorState == .permissionRequired ? "keyboard.badge.exclamationmark" : "keyboard")
                switch appState.menuBarDisplayMode {
                case .iconAndKeystrokes:
                    if appState.menuBarKeystrokes > 0 {
                        Text(formatCompactCount(appState.menuBarKeystrokes))
                            .monospacedDigit()
                    }
                case .iconAndAllEvents:
                    if appState.menuBarAllEvents > 0 {
                        Text(formatCompactCount(appState.menuBarAllEvents))
                            .monospacedDigit()
                    }
                case .iconOnly:
                    EmptyView()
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

/// 处理应用退出前的紧急刷盘与窗口唤醒策略
final class ClikeyAppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var didHandleInitialMinimize: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let startMinimized = UserDefaults.standard.bool(forKey: "clikey.startMinimized")
        let hideDock = UserDefaults.standard.bool(forKey: "clikey.hideDockWhenClosed")
        if startMinimized && hideDock {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
            if !startMinimized {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭主统计窗口后继续在顶部菜单栏静默后台统计，不退出应用
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            appState?.flushSynchronouslyForTermination()
        }
    }
}
