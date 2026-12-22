import AppKit

public enum Sound: Int, CaseIterable, Sendable {
    case silent, system, microphone, mixed
    var name: String { UI.audio[rawValue] }
    var usesSystem: Bool { self == .system || self == .mixed }
    var usesMicrophone: Bool { self == .microphone || self == .mixed }
}

enum Preferences {
    private static let store = UserDefaults.standard

    static var hotKey: Int {
        get { let i = store.integer(forKey: "Hotkey"); return Shortcut.choices.indices.contains(i) ? i : 0 }
        set { store.set(newValue, forKey: "Hotkey") }
    }
    static var language: Language {
        get { Language.resolve(store.string(forKey: "Language") ?? Locale.preferredLanguages.first ?? "en") }
        set { store.set(newValue.tag, forKey: "Language") }
    }
    static var folder: URL? {
        get { store.string(forKey: "CaptureDirectory").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { store.set(newValue?.path, forKey: "CaptureDirectory") }
    }
    static var askedForScreen: Bool {
        get { store.bool(forKey: "AskedForScreen") }
        set { store.set(newValue, forKey: "AskedForScreen") }
    }
}

enum CaptureFiles {
    static func folder(movie: Bool) throws -> URL {
        if let chosen = Preferences.folder { return chosen }
        let base = try FileManager.default.url(for: movie ? .moviesDirectory : .picturesDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("QuickShot", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    static func name(movie: Bool, date: Date = Date()) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd_HHmmss_SSS"
        return "QuickShot_\(format.string(from: date)).\(movie ? "mp4" : "png")"
    }
    static func newFile(movie: Bool) throws -> URL {
        try folder(movie: movie).appendingPathComponent(name(movie: movie))
    }
    /// Leave room to finish the file and for the Mac itself.
    static func isAlmostFull(_ file: URL) -> Bool {
        let volume = try? FileManager.default.attributesOfFileSystem(forPath: file.deletingLastPathComponent().path)
        guard let free = volume?[.systemFreeSize] as? NSNumber else { return false }
        // macOS frees purgeable files when space is needed. Some volumes report 0 here.
        let purgeable = try? file.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return max(free.int64Value, purgeable?.volumeAvailableCapacityForImportantUsage ?? 0) < 300_000_000
    }
    static func checkWritable(_ folder: URL) throws {
        let probe = folder.appendingPathComponent(".QuickShot-\(UUID().uuidString).tmp")
        try Data([1]).write(to: probe)
        try FileManager.default.removeItem(at: probe)
    }
}
