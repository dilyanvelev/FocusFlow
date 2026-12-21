import AppKit
import SwiftUI
import Combine
import FocusFlowCore

/// Borderless panel that never takes focus from the active app.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Frosted-glass background that also reports hover (works even though the panel is never key).
final class WidgetContainerView: NSVisualEffectView {
    var onHover: ((Bool) -> Void)?
    private var area: NSTrackingArea?
    override var mouseDownCanMoveWindow: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

@MainActor
final class WindowService: NSObject {
    static let miniHoverExtra: CGFloat = 72
    static let snapThreshold: CGFloat = 20
    static let snapMargin: CGFloat = 6

    let panel: FloatingPanel
    let container = WidgetContainerView()
    private let store: SettingsStore
    private let vm: TimerViewModel
    private var cancellables = Set<AnyCancellable>()
    private var moveDebounce: DispatchWorkItem?
    private var programmatic = false
    private var hoverExpanded = false
    private(set) var currentSize: WidgetSize

    init<Root: View>(store: SettingsStore, vm: TimerViewModel, root: Root, menu: NSMenu) {
        self.store = store; self.vm = vm
        currentSize = store.settings.appearance.size
        let pts = currentSize.points
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: pts.width, height: pts.height),
                              styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init()
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.canHide = false
        panel.title = "FocusFlow"
        panel.setAccessibilityLabel("FocusFlow")

        container.material = .popover
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        container.menu = menu
        container.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        pointerIsInside = { [weak self] in
            guard let self else { return false }
            return self.panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        }

        let host = NSHostingView(rootView: root)
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        host.menu = menu
        host.sizingOptions = []
        container.addSubview(host)
        panel.contentView = container
        updateCorner()

        placeInitially()
        applySettings()
        panel.alphaValue = CGFloat(store.settings.appearance.opacity)

        store.$settings.map(\.window).removeDuplicates().sink { [weak self] w in self?.apply(window: w) }.store(in: &cancellables)
        store.$settings.map(\.appearance).removeDuplicates().sink { [weak self] a in
            self?.panel.alphaValue = CGFloat(a.opacity)
            self?.setSize(a.size, animated: true)
        }.store(in: &cancellables)
        NotificationCenter.default.addObserver(self, selector: #selector(windowMoved), name: NSWindow.didMoveNotification, object: panel)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Behaviour

    func applySettings() { apply(window: store.settings.window) }

    /// Takes the new value explicitly: @Published publishes before the stored value changes.
    func apply(window w: WindowSettings) {
        panel.level = w.alwaysOnTop ? .statusBar : .normal
        // Visible on every Space and next to full-screen apps; never shown in Mission Control / app cycling.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovableByWindowBackground = !w.locked
    }

    var isVisible: Bool { panel.isVisible }
    func show() { panel.orderFrontRegardless() }
    func hide() { panel.orderOut(nil) }
    func toggleVisibility() { isVisible ? hide() : show() }

    private func updateCorner() {
        let r: CGFloat = currentSize == .mini ? 22 : currentSize == .compact ? 22 : 30
        container.layer?.cornerRadius = r
        container.layer?.cornerCurve = .continuous
        panel.invalidateShadow()
    }

    // MARK: Geometry

    private func width(for size: WidgetSize, hover: Bool) -> CGFloat {
        CGFloat(size.points.width) + (size == .mini && hover ? Self.miniHoverExtra : 0)
    }

    func setSize(_ size: WidgetSize, animated: Bool) {
        guard size != currentSize || panel.frame.size.height != CGFloat(size.points.height) else { return }
        currentSize = size
        hoverExpanded = false
        vm.overlay = .none
        resize(to: size, hover: false, animated: animated)
        updateCorner()
        savePosition()
    }

    /// Whether the mouse pointer really is over the panel. Replaceable so the self-test can fake it.
    var pointerIsInside: () -> Bool = { false }

    private var hoverWork: DispatchWorkItem?

    /// Enter/exit events are not trusted as they are: while the panel resizes under a stationary pointer, macOS
    /// emits synthetic exit/enter pairs, which made the mini widget expand and collapse in a loop for a few
    /// seconds. Instead the events only trigger a check of where the pointer really is, after a short delay
    /// and never while a resize animation is running.
    private func hoverChanged(_ inside: Bool) {
        hoverWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settleHover() }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.04 : 0.25), execute: work)
    }

    private func settleHover() {
        if programmatic {   // a resize is still animating: look again when it is done
            let work = DispatchWorkItem { [weak self] in self?.settleHover() }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
            return
        }
        let inside = pointerIsInside()
        if vm.isHovering != inside { vm.isHovering = inside }
        guard currentSize == .mini, inside != hoverExpanded else { return }
        hoverExpanded = inside
        resize(to: .mini, hover: inside, animated: true)
    }

    /// Resizes keeping the top edge fixed. On the right half of a screen, growth goes to the left.
    private func resize(to size: WidgetSize, hover: Bool, animated: Bool) {
        let cur = panel.frame
        let w = width(for: size, hover: hover), h = CGFloat(size.points.height)
        let screen = panel.screen ?? NSScreen.main
        let rightHalf = screen.map { cur.midX > $0.visibleFrame.midX } ?? false
        var x = rightHalf && size == .mini ? cur.maxX - w : cur.minX
        if size != .mini || !hover && !rightHalf { x = cur.minX }
        var f = NSRect(x: x, y: cur.maxY - h, width: w, height: h)
        f = clamp(f)
        programmatic = true
        panel.setFrame(f, display: true, animate: animated)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.programmatic = false
            self?.panel.invalidateShadow()
        }
    }

    private func screenFor(_ frame: NSRect) -> NSScreen? {
        NSScreen.screens.max { a, b in a.frame.intersection(frame).area < b.frame.intersection(frame).area }
            .flatMap { $0.frame.intersection(frame).area > 0 ? $0 : nil } ?? NSScreen.main
    }
    private func clamp(_ f: NSRect) -> NSRect {
        guard let vf = screenFor(f)?.visibleFrame else { return f }
        var r = f
        r.origin.x = min(max(r.origin.x, vf.minX), max(vf.minX, vf.maxX - r.width))
        r.origin.y = min(max(r.origin.y, vf.minY), max(vf.minY, vf.maxY - r.height))
        return r
    }

    private func placeInitially() {
        let pts = currentSize.points
        let size = NSSize(width: pts.width, height: pts.height)
        var origin: NSPoint
        if let x = store.settings.window.originX, let y = store.settings.window.originY,
           NSScreen.screens.contains(where: { $0.visibleFrame.intersects(NSRect(origin: NSPoint(x: x, y: y), size: size)) }) {
            origin = NSPoint(x: x, y: y)
        } else {
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            origin = NSPoint(x: vf.maxX - size.width - 24, y: vf.maxY - size.height - 24)
        }
        programmatic = true
        panel.setFrame(clamp(NSRect(origin: origin, size: size)), display: true)
        programmatic = false
    }

    @objc private func windowMoved() {
        guard !programmatic else { return }
        moveDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.movementEnded() } }
        moveDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func movementEnded() {
        if NSEvent.pressedMouseButtons & 1 != 0 { windowMoved(); return }   // still dragging
        if store.settings.window.snapToEdges { snapToEdges() }
        savePosition()
    }

    func snapToEdges() {
        guard let vf = screenFor(panel.frame)?.visibleFrame else { return }
        var f = panel.frame
        let t = Self.snapThreshold, m = Self.snapMargin
        if abs(f.minX - vf.minX) < t { f.origin.x = vf.minX + m }
        else if abs(f.maxX - vf.maxX) < t { f.origin.x = vf.maxX - f.width - m }
        if abs(f.maxY - vf.maxY) < t { f.origin.y = vf.maxY - f.height - m }
        else if abs(f.minY - vf.minY) < t { f.origin.y = vf.minY + m }
        guard f.origin != panel.frame.origin else { return }
        programmatic = true
        panel.setFrame(f, display: true, animate: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.programmatic = false }
    }

    private func savePosition() {
        // Store the collapsed frame so a hover-expanded mini widget does not move the saved position.
        var o = panel.frame.origin
        if currentSize == .mini && hoverExpanded {
            let screen = panel.screen ?? NSScreen.main
            if let s = screen, panel.frame.midX > s.visibleFrame.midX { o.x = panel.frame.maxX - CGFloat(WidgetSize.mini.points.width) }
        }
        DispatchQueue.main.async { [store] in   // never mutate settings from inside a settings sink
            if store.settings.window.originX != Double(o.x) { store.settings.window.originX = Double(o.x) }
            if store.settings.window.originY != Double(o.y) { store.settings.window.originY = Double(o.y) }
        }
    }

    @objc private func screensChanged() {
        programmatic = true
        panel.setFrame(clamp(panel.frame), display: true)
        programmatic = false
        savePosition()
    }
}

private extension NSRect { var area: CGFloat { isNull || isEmpty ? 0 : width * height } }
