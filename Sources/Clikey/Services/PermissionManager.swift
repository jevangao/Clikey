import Foundation
import AppKit
import ApplicationServices
import Carbon

/// 负责检查与引导 macOS 输入监控 / 辅助功能权限及安全输入状态
enum PermissionManager {
    /// 是否已获得「输入监控」权限（CGEventTap .listenOnly 所需核心权限）
    static var hasInputMonitoringPermission: Bool {
        CGPreflightListenEventAccess()
    }

    /// 是否已获得「辅助功能」权限
    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    /// 全局键盘只读监听所需的必需权限（仅辅助功能不足以保证 .listenOnly 收到键盘事件）
    static var hasRequiredMonitoringPermission: Bool {
        hasInputMonitoringPermission
    }

    /// 兼容旧调用：判断是否具备核心输入监控权限
    static var hasAnyMonitoringPermission: Bool {
        hasRequiredMonitoringPermission
    }

    /// 当前系统是否处于安全输入模式（如密码输入框激活时，macOS 会屏蔽所有按键监听）
    static var isSecureInputEnabled: Bool {
        IsSecureEventInputEnabled()
    }

    /// 触发系统「输入监控」权限弹窗，并将当前应用注册到系统设置列表中
    @discardableResult
    static func requestInputMonitoringPermission() -> Bool {
        CGRequestListenEventAccess()
    }

    /// 跳转到系统设置 -> 隐私与安全性 -> 输入监控
    static func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 跳转到系统设置 -> 隐私与安全性 -> 辅助功能
    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
