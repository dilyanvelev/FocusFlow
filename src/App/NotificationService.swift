import Foundation
import UserNotifications
import FocusFlowCore

/// System notifications when a session ends. Sound is played by the app's own mixer, not by the system.
@MainActor
final class NotificationService {
    private var requested = false
    private(set) var lastError: String?
    private var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    func requestAuthorizationIfNeeded() {
        guard available, !requested else { return }
        requested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { [weak self] _, error in
            if let error { DispatchQueue.main.async { self?.lastError = error.localizedDescription } }
        }
    }

    func sessionEnded(finished: SessionMode, next: SessionMode, nextMinutes: Int) {
        guard available else { return }
        let c = UNMutableNotificationContent()
        c.title = L("notify.title.\(finished.rawValue)")
        c.body = L("notify.body.\(next.rawValue)", nextMinutes)
        c.sound = nil
        let req = UNNotificationRequest(identifier: "focusflow.\(UUID().uuidString)", content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req) { [weak self] error in
            if let error { DispatchQueue.main.async { self?.lastError = error.localizedDescription } }
        }
    }
}
