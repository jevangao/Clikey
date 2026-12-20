import Foundation
import ServiceManagement

/// 基于 macOS 13+ 原生 ServiceManagement (SMAppService.mainApp) 的开机自启管理
enum LaunchAtLoginManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var statusDescription: String {
        switch SMAppService.mainApp.status {
        case .enabled:
            return "已启用"
        case .requiresApproval:
            return "需在「系统设置 → 通用 → 登录项」中允许"
        case .notRegistered, .notFound:
            return "未启用"
        @unknown default:
            return "未知状态"
        }
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Result<Bool, Error> {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            return .success(SMAppService.mainApp.status == .enabled)
        } catch {
            return .failure(error)
        }
    }
}
