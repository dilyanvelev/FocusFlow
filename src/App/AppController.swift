import AppKit
import SwiftUI
import Combine
import FocusFlowCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    /// `--selftest <dir>` / `--selftest-verify <dir>` run against an isolated defaults suite and data folder,
    /// so tests never touch real user settings, statistics or imported sounds.
    static let testDir: URL? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(where: { $0.hasPrefix("--selftest") }), a.count > i + 1 else { return nil }
        return URL(fileURLWithPath: a[i + 1])
    }()
    static let testDefaults = UserDefaults(suiteName: "FocusFlowSelfTest")!
    let store = SettingsStore(defaults: AppController.testDir == nil ? .standard : AppController.testDefaults)
    let library = CustomSoundLibrary(directory: AppController.testDir?.appendingPathComponent("Sounds"))
    let actions = AppActions()
    let hotkeys = HotkeyService()
    let mediaKeys = MediaKeyService()
    let notifier = NotificationService()
    private(set) var audio: AudioService!
    private(set) var stats: StatsStore!
    private(set) var vm: TimerViewModel!
    private(set) var window: WindowService!
    private(set) var statusMenu: StatusMenu!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var lastLoginSetting: Bool?
    private var askingAboutAway = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        L10n.setLanguage(store.settings.language)
        audio = AudioService(library: library)
        audio.onError = { [weak self] in self?.actions.soundMessage = $0 }
        stats = StatsStore(fileURL: Self.testDir.map { $0.appendingPathComponent("stats.json") } ?? StatsStore.defaultFileURL())
        vm = TimerViewModel(settings: store, audio: audio, notifier: notifier, stats: stats)
        statusMenu = StatusMenu(store: store, vm: vm, actions: actions)

        let root = WidgetRootView()
            .environmentObject(vm).environmentObject(store).environmentObject(actions)
            .environmentObject(audio).environmentObject(library)
        window = WindowService(store: store, vm: vm, root: root, menu: statusMenu.menu)
        statusMenu.toggleVisibility = { [weak self] in self?.window.toggleVisibility() }
        statusMenu.isWidgetVisible = { [weak self] in self?.window.isVisible ?? false }

        actions.openSettings = { [weak self] section in self?.showSettings(section) }
        actions.setSize = { [weak self] size in self?.store.settings.appearance.size = size }
        actions.quit = { NSApp.terminate(nil) }
        actions.promptTask = { [weak self] in self?.askForTask() }

        wireSettings()
        wireHotkeys()
        wireMediaKeys()
        wireSystemEvents()
        window.show()
        InstallHelper.offerInstallIfNeeded()
        Welcome.showIfNeeded(store: store)
        if CommandLine.arguments.contains("--uninstall") { _ = Uninstaller.uninstallEverything() }   // headless, used by Scripts/uninstall-test

        if let dir = Self.testDir {
            let verify = CommandLine.arguments.contains("--selftest-verify")
            let perf = CommandLine.arguments.contains("--selftest-perf")
            Task { @MainActor in
                let t = SelfTest(controller: self, dir: dir)
                if verify { await t.verifyAfterRestart() } else if perf { await t.measureResources() } else { await t.run() }
            }
        }
    }

    // MARK: Wiring

    private func wireSettings() {
        store.$settings.map(\.appearance.theme).removeDuplicates().sink { NSApp.appearance = $0.nsAppearance }.store(in: &cancellables)
        store.$settings.map(\.window.hideDockIcon).removeDuplicates().sink { hide in
            NSApp.setActivationPolicy(hide ? .accessory : .regular)
            if !hide { NSApp.activate(ignoringOtherApps: false) }
        }.store(in: &cancellables)
        store.$settings.map(\.window.launchAtLogin).removeDuplicates().sink { [weak self] want in
            // The login item belongs to macOS, not to the isolated test settings: a self-test must not change it.
            guard let self, Self.testDir == nil else { return }
            if self.lastLoginSetting == nil && want == LaunchAtLogin.isEnabled { self.lastLoginSetting = want; return }
            self.lastLoginSetting = want
            if let err = LaunchAtLogin.set(want) {
                self.actions.loginItemMessage = err
            } else {
                self.actions.loginItemMessage = want && LaunchAtLogin.needsApproval ? L("general.login.needsApproval") : nil
            }
        }.store(in: &cancellables)
        store.$settings.map(\.language).removeDuplicates().sink { [weak self] in
            L10n.setLanguage($0)
            self?.settingsWindow?.title = L("settings.title")
        }.store(in: &cancellables)
    }

    private func wireHotkeys() {
        hotkeys.handler = { [weak self] action in
            guard let self else { return }
            switch action {
            case .startPause: self.vm.startPause()
            case .reset: self.vm.reset()
            case .skip: self.vm.skip()
            case .toggleVisibility: self.window.toggleVisibility()
            case .cycleSize: self.store.settings.appearance.size = self.store.settings.appearance.size.next
            }
        }
        store.$settings.map(\.hotkeys).removeDuplicates().sink { [weak self] in self?.hotkeys.update($0) }.store(in: &cancellables)
    }

    private func wireMediaKeys() {
        mediaKeys.handler = { [weak self] command in
            // Behind the lock screen a focus session waits for the return (smart pause).
            guard let self, !Self.isScreenLocked else { return false }
            let running = self.vm.snapshot.isRunning
            if command == .toggle || (command == .play) != running { self.vm.startPause() }
            return true
        }
        store.$settings.map(\.mediaKeyControlsTimer).removeDuplicates().combineLatest(vm.$snapshot)
            .sink { [weak self] in self?.mediaKeys.update(enabled: $0, snapshot: $1) }.store(in: &cancellables)
    }

    private func wireSystemEvents() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vm.willSleep() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vm.didWake(locked: Self.isScreenLocked) }
        }
        let system = DistributedNotificationCenter.default()
        system.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vm.leave() }
        }
        system.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vm.comeBack() }
        }
        vm.onReturn = { [weak self] in
            // The lock screen can appear a moment after waking up: then the unlock asks.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if !Self.isScreenLocked { self?.askAboutAway() } }
        }
    }

    // MARK: Settings window

    func showSettings(_ section: SettingsSection?) {
        if let section { actions.selectedSection = section }
        if settingsWindow == nil {
            let root = SettingsRootView()
                .environmentObject(store).environmentObject(vm).environmentObject(actions)
                .environmentObject(audio).environmentObject(library).environmentObject(hotkeys)
                .environment(\.statsStore, stats)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
            w.title = L("settings.title")
            w.contentView = NSHostingView(rootView: root)
            w.minSize = NSSize(width: 760, height: 520)
            w.isReleasedWhenClosed = false
            w.center()
            if Self.testDir == nil { w.setFrameAutosaveName("FocusFlowSettings") }   // saved in the real preferences
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: NSApplicationDelegate

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.show()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        vm.shutdown()
        hotkeys.unregisterAll()
        mediaKeys.stop()
        audio.shutdown()
        store.saveNow()
    }
}

private struct StatsStoreKey: EnvironmentKey { static let defaultValue: StatsStore? = nil }
extension EnvironmentValues {
    var statsStore: StatsStore? {
        get { self[StatsStoreKey.self] }
        set { self[StatsStoreKey.self] = newValue }
    }
}

extension AppController {
    /// Small modal dialog with a text field; the widget panel cannot take keyboard input.
    private static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private func askAboutAway() {
        guard !askingAboutAway, let since = vm.awaySince else { return }
        askingAboutAway = true
        defer { askingAboutAway = false }
        let alert = NSAlert()
        alert.messageText = L("away.title", Fmt.duration(Date().timeIntervalSince(since)))
        alert.informativeText = L("away.message", since.formatted(date: .omitted, time: .shortened), Fmt.clock(vm.snapshot.remainingSeconds))
        alert.addButton(withTitle: L("away.resume"))
        alert.addButton(withTitle: L("away.count"))
        alert.addButton(withTitle: L("away.stay"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: vm.resolveAway(.resume)
        case .alertSecondButtonReturn: vm.resolveAway(.countAway)
        default: vm.resolveAway(.stayPaused)
        }
    }

    func askForTask() {
        let alert = NSAlert()
        alert.messageText = L("task.prompt.title")
        alert.informativeText = L("task.prompt.message")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = store.settings.currentTask
        field.placeholderString = L("task.placeholder")
        alert.accessoryView = field
        alert.addButton(withTitle: L("task.prompt.ok"))
        alert.addButton(withTitle: L("action.cancel"))
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { vm.selectTask(field.stringValue) }
    }
}
