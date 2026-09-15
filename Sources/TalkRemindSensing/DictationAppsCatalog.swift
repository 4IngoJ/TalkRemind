import Foundation
import TalkRemindCore

public struct DictationAppEntry: Codable {
    public let bundleId: String
    public let displayName: String
    public let defaultHotkeyHint: String
    public let insertsVia: String
}

public struct DictationAppsCatalog: Codable {
    public let apps: [DictationAppEntry]

    public init(apps: [DictationAppEntry]) {
        self.apps = apps
    }

    public static func load(from url: URL) -> DictationAppsCatalog {
        guard let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(DictationAppsCatalog.self, from: data) else {
            TLog.error(.dictation, "failed to load dictation-apps.json", fields: ["url": url.path])
            return DictationAppsCatalog(apps: [])
        }
        return catalog
    }

    public func entry(forBundleID bundleID: String) -> DictationAppEntry? {
        apps.first { $0.bundleId == bundleID }
    }

    public func isKnownDictationApp(_ bundleID: String) -> Bool {
        entry(forBundleID: bundleID) != nil
    }
}
