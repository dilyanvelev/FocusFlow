import Foundation
import ServiceManagement

enum LaunchAtLogin {
    /// Registers or unregisters the app as a login item. Returns an error message if macOS refused.
    static func set(_ enabled: Bool) -> String? {
        let service = SMAppService.mainApp
        do {
            if enabled { if service.status != .enabled { try service.register() } }
            else if service.status == .enabled { try service.unregister() }
            return nil
        } catch { return error.localizedDescription }
    }
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }
}
