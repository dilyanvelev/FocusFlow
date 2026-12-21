import Foundation
import AVFoundation

/// User-imported audio files (MP3, WAV, M4A), copied into Application Support so they survive moves of the original.
@MainActor
final class CustomSoundLibrary: ObservableObject {
    @Published private(set) var files: [String] = []
    let directory: URL
    static let allowedExtensions = ["mp3", "wav", "m4a"]

    init(directory: URL? = nil) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directory = directory ?? base.appendingPathComponent("FocusFlow/Sounds", isDirectory: true)
        refresh()
    }

    func refresh() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        files = names.filter { Self.allowedExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    func url(for fileName: String) -> URL { directory.appendingPathComponent(fileName) }

    enum ImportError: LocalizedError {
        case unsupported(String), unreadable(String), copyFailed(String)
        var errorDescription: String? {
            switch self {
            case .unsupported(let n): return L("sounds.import.unsupported", n)
            case .unreadable(let n): return L("sounds.import.unreadable", n)
            case .copyFailed(let n): return L("sounds.import.copyFailed", n)
            }
        }
    }

    /// Validates the file can be decoded, copies it in and returns the stored file name.
    func importFile(at source: URL) throws -> String {
        let name = source.lastPathComponent
        guard Self.allowedExtensions.contains(source.pathExtension.lowercased()) else { throw ImportError.unsupported(name) }
        guard let f = try? AVAudioFile(forReading: source), f.length > 0 else { throw ImportError.unreadable(name) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var target = url(for: name)
            var n = 2
            while FileManager.default.fileExists(atPath: target.path) {
                let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
                target = url(for: "\(base) \(n).\(ext)"); n += 1
            }
            try FileManager.default.copyItem(at: source, to: target)
            refresh()
            return target.lastPathComponent
        } catch { throw ImportError.copyFailed(name) }
    }
    func remove(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
        refresh()
    }
    func exists(_ fileName: String) -> Bool { FileManager.default.fileExists(atPath: url(for: fileName).path) }
}
