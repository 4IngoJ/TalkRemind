import Foundation

/// V1: persists `Settings` to disk. This is the fix for the single most
/// damaging bug found in review-und-verbesserungen.md §1.1 — until now,
/// `RunCoordinator` held `Settings` only in memory, so every change made
/// in the Settings window (sensitivity, style, and worst of all the
/// exemption list) silently reverted on the next launch.
///
/// Pure I/O, no decision logic — kept in Core because `Settings` already
/// lives here and is already `Codable`; there is nothing app-layer about
/// "read this JSON file, write this JSON file."
public enum SettingsStore {
    private static let filename = "settings.json"

    public static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("TalkRemind", isDirectory: true).appendingPathComponent(filename)
    }

    /// Lets a caller distinguish "this is truly the first launch" from
    /// "the file failed to decode" — the two `load()` treats identically
    /// (both fall back to `.default`), but a caller like onboarding's
    /// one-time style application needs to know which actually happened,
    /// so it never re-applies on every subsequent launch and clobbers
    /// whatever the user has since changed in Settings.
    public static func fileExists(at url: URL = defaultFileURL()) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// Returns `Settings.default` if no file exists yet (first launch) or
    /// if the file can't be decoded (corrupted, or from an incompatible
    /// future/past version) — a missing or bad settings file must never
    /// crash the app or block it from starting.
    public static func load(from url: URL = defaultFileURL()) -> Settings {
        guard let data = try? Data(contentsOf: url) else {
            TLog.info(.settings, "no settings file yet — using defaults", fields: ["path": url.path])
            return .default
        }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let settings = try decoder.decode(Settings.self, from: data)
            TLog.info(.settings, "settings loaded", fields: ["path": url.path])
            return settings
        } catch {
            TLog.error(.settings, "settings file exists but failed to decode — falling back to defaults rather than crashing", fields: [
                "path": url.path, "error": String(describing: error)
            ])
            return .default
        }
    }

    /// Atomic write (via a temp file + rename) so a crash mid-write never
    /// leaves a half-written, undecodable settings file behind.
    public static func save(_ settings: Settings, to url: URL = defaultFileURL()) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(settings)
            try data.write(to: url, options: .atomic)
        } catch {
            TLog.error(.settings, "failed to save settings", fields: ["path": url.path, "error": String(describing: error)])
        }
    }
}
