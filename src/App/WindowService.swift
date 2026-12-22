import AppKit
import SwiftUI
import Combine
import FocusFlowCore

/// Borderless panel that never takes focus from the active app.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Holds the widget's background material and content; dragging it moves the (never key) panel.
final class WidgetContainerView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}
final class BlurBackgroundView: NSVisualEffectView {
    override var mouseDownCanMoveWindow: Bool { true }
}

enum LiquidGlass {
    /// Apple's Liquid Glass material exists from macOS 26.
    static var isAvailable: Bool { if #available(macOS 26.0, *) { return true } else { return false } }
}

@MainActor
final class WindowService: NSObject {
    static let snapThreshold: CGFloat = 20
    static let snapMargin: CGFloat = 6

    let panel: FloatingPanel
    let container = WidgetContainerView()
    private let blur = BlurBackgroundView()
    private var glassView: NSView?                    // NSGlassEffectView, created on first use (macOS 26+)
    private let host: NSView
    /// True while the Liquid Glass material is what is actually shown.
    private(set) var isGlassActive = false
    private let store: SettingsStore
    private let vm: TimerViewModel
    private var cancellables = Set<AnyCancellable>()
    private var moveDebounce: DispatchWorkItem?
    private var programmatic = false
    private(set) var currentSize: WidgetSize

    init<Root: View>(store: SettingsStore, vm: TimerViewModel, root: Root, menu: NSMenu) {
        self.store = store; self.vm = vm
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        host = hosting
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

        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.frame = container.bounds
        blur.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        container.menu = menu
        container.addSubview(blur)

        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        host.menu = menu
        container.addSubview(host)
        panel.contentView = container
        applyGlass(store.settings.appearance.liquidGlass)
        updateCorner()

        placeInitially()
        applySettings()
        panel.alphaValue = CGFloat(store.settings.appearance.opacity)

        store.$settings.map(\.window).removeDuplicates().sink { [weak self] w in self?.apply(window: w) }.store(in: &cancellables)
        store.$settings.map(\.appearance).removeDuplicates().sink { [weak self] a in
            self?.panel.alphaValue = CGFloat(a.opacity)
            self?.applyGlass(a.liquidGlass)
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
    /// The content covers the whole widget (used by the self-test).
    var contentFillsPanel: Bool { host.convert(host.bounds, to: nil).equalTo(container.convert(container.bounds, to: nil)) }
    func show() { panel.orderFrontRegardless() }
    func hide() { panel.orderOut(nil) }
    func toggleVisibility() { isVisible ? hide() : show() }

    private var cornerRadius: CGFloat { currentSize == .mini ? 22 : currentSize == .compact ? 22 : 30 }

    private func updateCorner() {
        let r = cornerRadius
        container.layer?.cornerRadius = r
        container.layer?.cornerCurve = .continuous
        if #available(macOS 26.0, *), let g = glassView as? NSGlassEffectView { g.cornerRadius = r }
        panel.invalidateShadow()
    }

    /// Switches between the classic frosted blur and Apple's Liquid Glass (macOS 26+). The widget content is
    /// moved into the glass view so the material adapts to it as Apple intends; on older systems nothing changes.
    private func applyGlass(_ wanted: Bool) {
        let on = wanted && LiquidGlass.isAvailable
        guard on != isGlassActive || (!on && host.superview == nil) else { return }
        isGlassActive = on
        if #available(macOS 26.0, *) {
            if on {
                let g = (glassView as? NSGlassEffectView) ?? NSGlassEffectView()
                if glassView == nil {
                    g.frame = container.bounds
                    g.autoresizingMask = [.width, .height]
                    g.style = .regular
                    glassView = g
                    container.addSubview(g, positioned: .above, relativeTo: blur)
                }
                g.isHidden = false
                host.removeFromSuperview()
                g.contentView = host
                blur.isHidden = true
            } else if let g = glassView as? NSGlassEffectView {
                g.contentView = nil
                g.isHidden = true
                blur.isHidden = false
                host.translatesAutoresizingMaskIntoConstraints = true   // the glass view turned it off; without it the content stops resizing
                host.frame = container.bounds
                host.autoresizingMask = [.width, .height]
                container.addSubview(host)
            }
        }
        updateCorner()
        panel.invalidateShadow()
    }

    // MARK: Geometry

    func setSize(_ size: WidgetSize, animated: Bool) {
        guard size != currentSize || panel.frame.size.height != CGFloat(size.points.height) else { return }
        currentSize = size
        vm.overlay = .none
        resize(to: size, animated: animated)
        updateCorner()
        savePosition()
    }

    /// `home`: where the widget was put before its size changed, and which of its corners stays in place.
    /// `last`: the frame after the latest size change; if the panel is elsewhere now, it was moved since.
    private struct Anchor { let home: NSRect; let right: Bool; let top: Bool; var last: NSRect }
    private var anchor: Anchor?

    /// Resizes from the corner nearest to the screen's own corner, so the widget grows towards the middle.
    /// The corner is remembered until the widget is moved: going back to a size restores its exact position.
    private func resize(to size: WidgetSize, animated: Bool) {
        let cur = panel.frame
        let w = CGFloat(size.points.width), h = CGFloat(size.points.height)
        var a: Anchor
        if let known = anchor, known.last == cur { a = known } else {
            let vf = screenFor(cur)?.visibleFrame ?? cur
            let right = cur.midX > vf.midX, top = cur.midY >= vf.midY
            a = Anchor(home: cur, right: right, top: top, last: cur)
        }
        // The original size goes back untouched, even over the Dock area that `clamp` avoids.
        let f = a.home.size == NSSize(width: w, height: h) ? a.home
            : clamp(NSRect(x: a.right ? a.home.maxX - w : a.home.minX, y: a.top ? a.home.maxY - h : a.home.minY, width: w, height: h))
        programmatic = true
        panel.setFrame(f, display: true, animate: animated)
        a.last = panel.frame
        anchor = a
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
        let o = panel.frame.origin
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
