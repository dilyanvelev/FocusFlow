import AppKit
import Combine
import FocusFlowCore

/// Menu bar icon with quick controls. The same menu is used as the widget's right-click menu.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private(set) var statusItem: NSStatusItem?
    private let store: SettingsStore
    private let vm: TimerViewModel
    private let actions: AppActions
    var toggleVisibility: () -> Void = {}
    var isWidgetVisible: () -> Bool = { true }
    private var cancellables = Set<AnyCancellable>()

    init(store: SettingsStore, vm: TimerViewModel, actions: AppActions) {
        self.store = store; self.vm = vm; self.actions = actions
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "FocusFlow")
        item.button?.imagePosition = .imageLeading
        item.menu = menu
        statusItem = item
        vm.$snapshot.sink { [weak self] _ in self?.refreshTitle() }.store(in: &cancellables)
        store.$settings.map(\.appearance.showTimeInMenuBar).removeDuplicates().sink { [weak self] v in self?.refreshTitle(showTime: v) }.store(in: &cancellables)
    }

    func refreshTitle(showTime: Bool? = nil) {
        guard let button = statusItem?.button else { return }
        let s = vm.snapshot
        if (showTime ?? store.settings.appearance.showTimeInMenuBar) && s.status != .idle {
            button.attributedTitle = NSAttributedString(string: " " + Fmt.clock(s.remainingSeconds), attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
        } else {
            button.attributedTitle = NSAttributedString(string: "")
        }
        button.setAccessibilityLabel("FocusFlow \(Fmt.clock(s.remainingSeconds))")
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = vm.snapshot
        let header = NSMenuItem(title: "\(s.mode.title) · \(Fmt.clock(s.remainingSeconds))", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        add(s.isRunning ? L("action.pause") : (s.status == .paused ? L("action.resume") : L("action.start")), #selector(startPause))
        add(L("action.reset"), #selector(reset))
        add(L("action.skip"), #selector(skip))
        add(L("action.plus5"), #selector(plus5))
        add(L("action.minus5"), #selector(minus5))

        let modeMenu = NSMenu()
        for m in SessionMode.allCases {
            let it = NSMenuItem(title: m.title, action: #selector(setMode(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = m.rawValue; it.state = m == s.mode ? .on : .off
            modeMenu.addItem(it)
        }
        let modeItem = NSMenuItem(title: L("menu.mode"), action: nil, keyEquivalent: ""); modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        let sizeMenu = NSMenu()
        for sz in WidgetSize.allCases {
            let it = NSMenuItem(title: sz.title, action: #selector(setSize(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = sz.rawValue; it.state = sz == store.settings.appearance.size ? .on : .off
            sizeMenu.addItem(it)
        }
        let sizeItem = NSMenuItem(title: L("menu.size"), action: nil, keyEquivalent: ""); sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        let taskMenu = NSMenu()
        let cur = store.settings.currentTask
        for t in store.settings.recentTasks {
            let it = NSMenuItem(title: t, action: #selector(selectTask(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = t; it.state = t.caseInsensitiveCompare(cur) == .orderedSame ? .on : .off
            taskMenu.addItem(it)
        }
        if !store.settings.recentTasks.isEmpty { taskMenu.addItem(.separator()) }
        let newTask = NSMenuItem(title: L("task.new"), action: #selector(newTask), keyEquivalent: ""); newTask.target = self
        taskMenu.addItem(newTask)
        if !cur.isEmpty {
            let none = NSMenuItem(title: L("task.none"), action: #selector(clearTask), keyEquivalent: ""); none.target = self
            taskMenu.addItem(none)
        }
        let taskItem = NSMenuItem(title: cur.isEmpty ? L("menu.task") : "\(L("menu.task")): \(cur)", action: nil, keyEquivalent: "")
        taskItem.submenu = taskMenu
        menu.addItem(taskItem)

        let presetMenu = NSMenu()
        for p in store.settings.allPresets {
            let it = NSMenuItem(title: p.name, action: #selector(applyPreset(_:)), keyEquivalent: "")
            it.target = self; it.representedObject = p.id.uuidString; it.state = p.id == store.settings.activePresetID ? .on : .off
            presetMenu.addItem(it)
        }
        let presetItem = NSMenuItem(title: L("menu.presets"), action: nil, keyEquivalent: ""); presetItem.submenu = presetMenu
        menu.addItem(presetItem)

        menu.addItem(.separator())
        add(isWidgetVisible() ? L("menu.hide") : L("menu.show"), #selector(toggleWidget))
        let top = add(L("general.alwaysOnTop"), #selector(toggleTop)); top.state = store.settings.window.alwaysOnTop ? .on : .off
        let lock = add(L("general.lock"), #selector(toggleLock)); lock.state = store.settings.window.locked ? .on : .off
        menu.addItem(.separator())
        add(L("menu.stats"), #selector(openStats))
        add(L("menu.settings"), #selector(openSettings))
        menu.addItem(.separator())
        add(L("menu.quit"), #selector(quit))
    }

    @discardableResult
    private func add(_ title: String, _ sel: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        it.target = self
        menu.addItem(it)
        return it
    }

    @objc private func startPause() { vm.startPause() }
    @objc private func reset() { vm.reset() }
    @objc private func skip() { vm.skip() }
    @objc private func plus5() { vm.adjust(minutes: 5) }
    @objc private func minus5() { vm.adjust(minutes: -5) }
    @objc private func setMode(_ s: NSMenuItem) { if let r = s.representedObject as? String, let m = SessionMode(rawValue: r) { vm.setMode(m) } }
    @objc private func setSize(_ s: NSMenuItem) { if let r = s.representedObject as? String, let z = WidgetSize(rawValue: r) { actions.setSize(z) } }
    @objc private func applyPreset(_ s: NSMenuItem) {
        if let r = s.representedObject as? String, let id = UUID(uuidString: r), let p = store.settings.preset(id: id) { store.apply(preset: p) }
    }
    @objc private func selectTask(_ s: NSMenuItem) { if let t = s.representedObject as? String { vm.selectTask(t) } }
    @objc private func newTask() { actions.promptTask() }
    @objc private func clearTask() { vm.selectTask("") }
    @objc private func toggleWidget() { toggleVisibility() }
    @objc private func toggleTop() { store.settings.window.alwaysOnTop.toggle() }
    @objc private func toggleLock() { store.settings.window.locked.toggle() }
    @objc private func openStats() { actions.openSettings(.stats) }
    @objc private func openSettings() { actions.openSettings(nil) }
    @objc private func quit() { actions.quit() }
}
