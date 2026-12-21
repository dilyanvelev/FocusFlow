import AppKit
import Carbon.HIToolbox
import FocusFlowCore

enum HotkeyStatus: Equatable {
    case active, disabled, duplicate, taken
}

/// Global shortcuts through Carbon's RegisterEventHotKey: works while any other app is active and
/// needs no Accessibility permission. A combination owned by another app is reported as `.taken`.
@MainActor
final class HotkeyService: ObservableObject {
    @Published private(set) var statuses: [HotkeyAction: HotkeyStatus] = [:]
    var handler: ((HotkeyAction) -> Void)?

    private var refs: [HotkeyAction: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    private static var instance: HotkeyService?
    private let signature: OSType = 0x46464C57   // 'FFLW'

    init() {
        Self.instance = self
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = Int(hk.id)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let svc = HotkeyService.instance, id < HotkeyAction.allCases.count else { return }
                    svc.handler?(HotkeyAction.allCases[id])
                }
            }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }

    /// Re-registers everything. Returns the per-action outcome (also published).
    @discardableResult
    func update(_ bindings: [HotkeyAction: HotkeyBinding]) -> [HotkeyAction: HotkeyStatus] {
        for (_, ref) in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        let dups = HotkeyBinding.duplicates(in: bindings)
        var result: [HotkeyAction: HotkeyStatus] = [:]
        for (index, action) in HotkeyAction.allCases.enumerated() {
            guard let b = bindings[action], b.enabled else { result[action] = .disabled; continue }
            if dups.contains(action) { result[action] = .duplicate; continue }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(b.keyCode, b.modifiers, EventHotKeyID(signature: signature, id: UInt32(index)),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs[action] = ref; result[action] = .active } else { result[action] = .taken }
        }
        statuses = result
        return result
    }

    func unregisterAll() { for (_, ref) in refs { UnregisterEventHotKey(ref) }; refs.removeAll() }
}
