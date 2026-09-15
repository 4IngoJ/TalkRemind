import Foundation

// MARK: - Clock

/// Injectable time source so the pure logic in this module never calls
/// `Date()` directly. Makes every test deterministic.
public protocol Clock {
    func now() -> Date
}

public struct SystemClock: Clock {
    public init() {}
    public func now() -> Date { Date() }
}

public final class TestClock: Clock {
    public private(set) var current: Date
    public init(_ date: Date = Date(timeIntervalSince1970: 0)) { current = date }
    public func now() -> Date { current }
    public func advance(_ seconds: TimeInterval) { current = current.addingTimeInterval(seconds) }
    public func set(_ date: Date) { current = date }
}

// MARK: - Keystroke classification (F-KEY)

/// What a single observed keystroke means for a typing run, per F-KEY-3/5.
public enum KeystrokeKind: String, Codable {
    case character   // printable char, space, enter — counts toward a run
    case deletion     // backspace/delete — resets pause timer, doesn't count
    case navigation   // arrows, tab, esc, home/end — doesn't count
    case modifierCombo // any Cmd/Ctrl/Alt+key — doesn't count
    case autorepeat   // key-repeat — doesn't count
}

/// Whether a CGEvent originated from real hardware or was injected by
/// another process (F-KEY-3/4). This is the single most important
/// classification in the whole system — everything else builds on it.
public enum KeystrokeSource: String, Codable {
    case human
    case injected
}

public struct ClassifiedKeystroke {
    public let at: Date
    public let bundleID: String
    public let kind: KeystrokeKind
    public let source: KeystrokeSource
    /// PID of the injecting process, if `source == .injected` and resolvable.
    public let injectingPID: Int32?

    public init(at: Date, bundleID: String, kind: KeystrokeKind, source: KeystrokeSource, injectingPID: Int32? = nil) {
        self.at = at
        self.bundleID = bundleID
        self.kind = kind
        self.source = source
        self.injectingPID = injectingPID
    }
}

// MARK: - Field / context (F-CTX, F-CNT)

public enum FieldKind: String, Codable {
    case area     // AXTextArea — multi-line
    case field    // AXTextField — single-line
    case unknown
}

public struct Context: Codable {
    public var bundleID: String
    public var fieldKind: FieldKind
    public var secureInputActive: Bool
    public var isExemptApp: Bool
    public var microphoneHeldByConferenceApp: Bool
    public var presentationOrScreenShareActive: Bool
    public var systemMuted: Bool

    public init(
        bundleID: String,
        fieldKind: FieldKind = .unknown,
        secureInputActive: Bool = false,
        isExemptApp: Bool = false,
        microphoneHeldByConferenceApp: Bool = false,
        presentationOrScreenShareActive: Bool = false,
        systemMuted: Bool = false
    ) {
        self.bundleID = bundleID
        self.fieldKind = fieldKind
        self.secureInputActive = secureInputActive
        self.isExemptApp = isExemptApp
        self.microphoneHeldByConferenceApp = microphoneHeldByConferenceApp
        self.presentationOrScreenShareActive = presentationOrScreenShareActive
        self.systemMuted = systemMuted
    }
}

// MARK: - Typing run (F-RUN, erkennungsdynamik 2.4)

public enum RunState: String, Codable {
    case idle, active, paused, ended
}

public struct TypingRun: Codable, Identifiable {
    public var id: UUID
    public var bundleID: String
    public var startedAt: Date
    public var lastCharAt: Date
    public var charCount: Int
    public var fieldKind: FieldKind
    public var state: RunState
    public var nudgeShownInThisRun: Bool
    public var isCorrectionAfterPaste: Bool

    public init(
        id: UUID = UUID(),
        bundleID: String,
        startedAt: Date,
        lastCharAt: Date,
        charCount: Int = 0,
        fieldKind: FieldKind = .unknown,
        state: RunState = .active,
        nudgeShownInThisRun: Bool = false,
        isCorrectionAfterPaste: Bool = false
    ) {
        self.id = id
        self.bundleID = bundleID
        self.startedAt = startedAt
        self.lastCharAt = lastCharAt
        self.charCount = charCount
        self.fieldKind = fieldKind
        self.state = state
        self.nudgeShownInThisRun = nudgeShownInThisRun
        self.isCorrectionAfterPaste = isCorrectionAfterPaste
    }

    public var duration: TimeInterval { lastCharAt.timeIntervalSince(startedAt) }
}

// MARK: - Dictation detection (F-DICT)

public enum DetectionTier: Int, Codable {
    case tier1CharCountJump = 1
    case tier2SyntheticPaste = 2
    case tier3MicOccupancy = 3
}

public struct DictationEvent: Codable {
    public var at: Date
    public var targetBundleID: String
    public var sourceApp: String
    public var estimatedWords: Int
    public var tier: DetectionTier
    public var confidence: Double // 0...1, decreasing from tier 1 to tier 3

    public init(at: Date, targetBundleID: String, sourceApp: String, estimatedWords: Int, tier: DetectionTier, confidence: Double) {
        self.at = at
        self.targetBundleID = targetBundleID
        self.sourceApp = sourceApp
        self.estimatedWords = estimatedWords
        self.tier = tier
        self.confidence = confidence
    }
}

// MARK: - Nudge styles (F-STY)

public enum NudgeStyle: String, Codable, CaseIterable {
    case subtle     // Dezent
    case notable    // Merklich
    case textfield  // Textfield
    case screenBlock // ScreenBlock
}

// MARK: - Settings (F-SET)

public enum SensitivityPreset: String, Codable, CaseIterable {
    case relaxed   // Entspannt
    case normal    // Normal
    case vigilant  // Wachsam
    case strict    // Streng
    case custom

    public var defaults: SensitivitySettings? {
        switch self {
        case .relaxed:  return SensitivitySettings(charThreshold: 400, minDuration: 8,  pauseTolerance: 3.0, slowWriterDuration: 180, minGapMinutes: 20, dailyCap: 4)
        case .normal:   return SensitivitySettings(charThreshold: 200, minDuration: 5,  pauseTolerance: 3.0, slowWriterDuration: 120, minGapMinutes: 10, dailyCap: 8)
        case .vigilant: return SensitivitySettings(charThreshold: 120, minDuration: 4,  pauseTolerance: 2.5, slowWriterDuration: 90,  minGapMinutes: 5,  dailyCap: 14)
        case .strict:   return SensitivitySettings(charThreshold: 60,  minDuration: 3,  pauseTolerance: 2.0, slowWriterDuration: 60,  minGapMinutes: 3,  dailyCap: 25)
        case .custom:   return nil
        }
    }
}

public struct SensitivitySettings: Codable, Equatable {
    public var charThreshold: Int
    public var minDuration: TimeInterval
    public var pauseTolerance: TimeInterval
    public var slowWriterDuration: TimeInterval
    public var minGapMinutes: Int
    public var dailyCap: Int

    public init(charThreshold: Int, minDuration: TimeInterval, pauseTolerance: TimeInterval, slowWriterDuration: TimeInterval, minGapMinutes: Int, dailyCap: Int) {
        self.charThreshold = charThreshold
        self.minDuration = minDuration
        self.pauseTolerance = pauseTolerance
        self.slowWriterDuration = slowWriterDuration
        self.minGapMinutes = minGapMinutes
        self.dailyCap = dailyCap
    }
}

public struct Settings: Codable {
    public var preset: SensitivityPreset
    public var sensitivity: SensitivitySettings
    public var style: NudgeStyle
    public var dictationCooldownMinutes: Int    // F-DICT-4, default 10
    public var correctionWindowSeconds: TimeInterval // F-DICT-5, default 60
    public var abandonWindowSeconds: TimeInterval // fixed 8s abort window (F-RUN-2), exposed for tests
    public var lastCharRecencySeconds: TimeInterval // F-TRG-1.3, default 1.5
    public var globallyPaused: Bool
    public var quietHoursActive: Bool
    public var muteWhenSystemMuted: Bool
    public var targetDictationShare: Double // F-ADP-2, default 0.6
    public var exemptBundleIDs: Set<String>

    public static let `default` = Settings(
        preset: .normal,
        sensitivity: SensitivityPreset.normal.defaults!,
        style: .notable,
        dictationCooldownMinutes: 10,
        correctionWindowSeconds: 60,
        abandonWindowSeconds: 8,
        lastCharRecencySeconds: 1.5,
        globallyPaused: false,
        quietHoursActive: false,
        muteWhenSystemMuted: true,
        targetDictationShare: 0.6,
        exemptBundleIDs: Settings.defaultExemptBundleIDs
    )

    public static let defaultExemptBundleIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm",
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", // Cursor
        "com.apple.dt.Xcode", "app.zed.Zed", "com.sublimetext.4",
        "com.agilebits.onepassword7", "com.1password.1password",
        "com.bitwarden.desktop", "com.apple.keychainaccess"
    ]
}

// MARK: - Trigger decision (F-TRG, F-BLK)

public enum BlockReason: String, Codable {
    case globallyPausedOrQuietHours
    case secureInput
    case exemptApp
    case dictationCooldown
    case correctionWindow
    case conferenceOrPresentation
    case systemMutedAndQuiet
    case frequencyCap
    case habituationDamped
    case targetAlreadyMet
    case belowThreshold
    case alreadyNudgedInRun
    case notRecentEnough
}

public enum TriggerDecision: Equatable {
    case silent(reason: BlockReason)
    case nudge(style: NudgeStyle, forcedBySlowWriter: Bool)

    public static func == (lhs: TriggerDecision, rhs: TriggerDecision) -> Bool {
        switch (lhs, rhs) {
        case (.silent(let a), .silent(let b)): return a == b
        case (.nudge(let sa, let fa), .nudge(let sb, let fb)): return sa == sb && fa == fb
        default: return false
        }
    }
}

// MARK: - Nudge history (F-BLK-7, F-ADP)

public struct NudgeRecord: Codable {
    public var at: Date
    public var bundleID: String
    public var style: NudgeStyle
    public var followed: Bool?

    public init(at: Date, bundleID: String, style: NudgeStyle, followed: Bool? = nil) {
        self.at = at
        self.bundleID = bundleID
        self.style = style
        self.followed = followed
    }
}

/// Rolling history the BlockChain and AdaptivePolicy consult. Kept small
/// and in-memory; the database is the durable record, this is the working
/// set needed to make the next decision.
public struct NudgeHistory {
    public var recentNudges: [NudgeRecord]      // last 24h, for frequency caps
    public var lastDictationAt: [String: Date]  // per bundleID
    public var lastPasteAt: [String: Date]      // per bundleID, for correction window
    public var frequencyDamped: Bool            // F-ADP-1 habituation
    public var consecutiveIgnored: Int
    public var consecutiveFollowed: Int
    public var todayDictationShare: Double?     // nil until enough data

    public init(
        recentNudges: [NudgeRecord] = [],
        lastDictationAt: [String: Date] = [:],
        lastPasteAt: [String: Date] = [:],
        frequencyDamped: Bool = false,
        consecutiveIgnored: Int = 0,
        consecutiveFollowed: Int = 0,
        todayDictationShare: Double? = nil
    ) {
        self.recentNudges = recentNudges
        self.lastDictationAt = lastDictationAt
        self.lastPasteAt = lastPasteAt
        self.frequencyDamped = frequencyDamped
        self.consecutiveIgnored = consecutiveIgnored
        self.consecutiveFollowed = consecutiveFollowed
        self.todayDictationShare = todayDictationShare
    }
}
