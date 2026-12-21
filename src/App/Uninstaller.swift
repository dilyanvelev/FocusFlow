import AppKit
import Foundation

/// Removes the app and every file it ever created: preferences, statistics, imported sounds, caches,
/// saved window state and the login item. macOS keeps notification permission in a system database
/// that no app can edit; it disappears together with the app bundle.
enum Uninstaller {
    static let bundleID = "com.focusflow.app"

    /// Everything outside the .app bundle that FocusFlow can leave behind.
    static func leftoverPaths(home: String = NSHomeDirectory(), bundleID: String = bundleID) -> [String] {
        let lib = home + "/Library"
        return [
            lib + "/Application Support/FocusFlow",
            lib + "/Preferences/\(bundleID).plist",
            lib + "/Caches/\(bundleID)",
            lib + "/Caches/FocusFlow",
            lib + "/Saved Application State/\(bundleID).savedState",
            lib + "/HTTPStorages/\(bundleID)",
            lib + "/WebKit/\(bundleID)",
            lib + "/Logs/FocusFlow",
        ]
    }

    /// Shell script that waits for the app process to exit (so it cannot re-create its preferences), then deletes the leftovers.
    static func cleanupScript(pid: Int32, home: String = NSHomeDirectory(), bundleID: String = bundleID) -> String {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        var s = "#!/bin/sh\n"
        if pid > 0 { s += "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done\n" }
        s += "defaults delete \(q(bundleID)) 2>/dev/null\n"
        for p in leftoverPaths(home: home, bundleID: bundleID) { s += "rm -rf \(q(p))\n" }
        // Preferences are cached by cfprefsd; make it forget the deleted domain.
        s += "killall cfprefsd 2>/dev/null\n"
        s += "rm -rf \(q(home + "/Library/Preferences/\(bundleID).plist"))\n"
        return s
    }

    /// Unregisters the login item, moves the app to the Trash, quits, and lets a detached script delete the data.
    @MainActor
    static func uninstallEverything() -> String? {
        _ = LaunchAtLogin.set(false)
        let script = cleanupScript(pid: ProcessInfo.processInfo.processIdentifier)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("focusflow-uninstall-\(UUID().uuidString).sh")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "sh '\(url.path)'; rm -f '\(url.path)'"]
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run()
        } catch { return error.localizedDescription }
        let bundle = Bundle.main.bundleURL
        NSWorkspace.shared.recycle([bundle]) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        return nil
    }
}

/// Offers to copy the app into /Applications when it is started from a disk image or the Downloads folder.
enum InstallHelper {
    static var isInstalled: Bool {
        let p = Bundle.main.bundlePath
        return p.hasPrefix("/Applications/") || p.hasPrefix(NSHomeDirectory() + "/Applications/")
    }

    @MainActor
    static func offerInstallIfNeeded() {
        guard !isInstalled, Bundle.main.bundlePath.hasSuffix(".app"), AppController.testDir == nil,
              !CommandLine.arguments.contains(where: { $0.hasPrefix("--") }) else { return }
        let alert = NSAlert()
        alert.messageText = L("install.title")
        alert.informativeText = L("install.message")
        alert.addButton(withTitle: L("install.move"))
        alert.addButton(withTitle: L("install.stay"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let dest = URL(fileURLWithPath: "/Applications/FocusFlow.app")
        do {
            if FileManager.default.fileExists(atPath: dest.path) { try FileManager.default.trashItem(at: dest, resultingItemURL: nil) }
            try FileManager.default.copyItem(at: Bundle.main.bundleURL, to: dest)
            let x = Process(); x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            x.arguments = ["-dr", "com.apple.quarantine", dest.path]
            try? x.run(); x.waitUntilExit()
            let open = Process(); open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            open.arguments = ["-n", dest.path]
            try open.run()
            NSApp.terminate(nil)
        } catch {
            let e = NSAlert(); e.messageText = L("install.failed"); e.informativeText = error.localizedDescription; e.runModal()
        }
    }
}
