import AppKit
import Foundation

/// Confirms a successful installation (first launch from Applications) or update (new version), once.
/// Dragging an app into Applications gives no feedback of its own, so the first start is where it is shown.
enum Welcome {
    private static let key = "FocusFlow.lastRunVersion"
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    @MainActor
    static func showIfNeeded(store: SettingsStore, defaults: UserDefaults = .standard) {
        guard AppController.testDir == nil, InstallHelper.isInstalled,
              !CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) else { return }
        let last = defaults.string(forKey: key)
        guard last != version else { return }
        defaults.set(version, forKey: key)

        let updated = last != nil
        let alert = NSAlert()
        alert.messageText = updated ? L("welcome.updated.title", version) : L("welcome.installed.title")
        alert.informativeText = (updated ? L("welcome.whatsnew") + "\n\n" : "") + L("welcome.message")
        alert.icon = NSApp.applicationIconImage
        alert.addButton(withTitle: L("welcome.ok"))
        if !LaunchAtLogin.isEnabled && !updated { alert.addButton(withTitle: L("welcome.login")) }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { store.settings.window.launchAtLogin = true }
    }
}
