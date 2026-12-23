import CoreAudio
import Foundation

/// Bundle ids of the other apps that are playing sound now. Reads only this state, never the sound, and needs no permission.
@MainActor
final class AudioActivityMonitor {
    var onChange: (() -> Void)?
    private var processes: Set<AudioObjectID> = []
    private var listener: AudioObjectPropertyListenerBlock?
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    func start() {
        guard listener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.syncProcesses(); self?.onChange?() }
        }
        listener = block
        var a = Self.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(Self.system, &a, .main, block)
        syncProcesses()
    }

    func stop() {
        guard let block = listener else { return }
        var a = Self.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectRemovePropertyListenerBlock(Self.system, &a, .main, block)
        a = Self.address(kAudioProcessPropertyIsRunning)
        for id in processes { AudioObjectRemovePropertyListenerBlock(id, &a, .main, block) }
        processes = []
        listener = nil
    }

    func playingApps() -> Set<String> {
        let own = getpid()
        return Set(processes.compactMap { id in
            guard Self.read(id, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1,
                  Self.read(id, kAudioProcessPropertyPID, pid_t(0)) != own else { return nil }
            let bundle = Self.bundleID(id)
            return bundle.isEmpty ? nil : bundle
        })
    }

    private func syncProcesses() {
        guard let block = listener else { return }
        let current = Self.processList()
        // macOS announces changes of IsRunning only; IsRunningOutput has the right value but sends nothing.
        var a = Self.address(kAudioProcessPropertyIsRunning)
        for id in current.subtracting(processes) { AudioObjectAddPropertyListenerBlock(id, &a, .main, block) }
        processes = current   // listeners of a finished process go away with its object
    }

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private static func processList() -> Set<AudioObjectID> {
        var a = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return Set(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }
    private static func read<T: BitwiseCopyable>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ fallback: T) -> T {
        var a = address(s), size = UInt32(MemoryLayout<T>.size), value = fallback
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr ? value : fallback
    }
    private static func bundleID(_ id: AudioObjectID) -> String {
        var a = address(kAudioProcessPropertyBundleID), size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }
}
