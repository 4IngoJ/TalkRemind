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
    /// V11: true when `bundleID` is a known AI-chat context (Claude Desktop,
    /// ChatGPT, Perplexity, IDE chat sidebars, …) per
    /// review-und-verbesserungen.md §2.2 — prompts are the single most
    /// dictation-friendly text a person writes (long, informal, formatting
    /// never matters, typos are harmless), so the char threshold there is
    /// deliberately lower than everywhere else. See `TriggerEvaluator`.
    public var isAIChatContext: Bool

    public init(
        bundleID: String,
        fieldKind: FieldKind = .unknown,
        secureInputActive: Bool = false,
        isExemptApp: Bool = false,
        microphoneHeldByConferenceApp: Bool = false,
        presentationOrScreenShareActive: Bool = false,
        systemMuted: Bool = false,
        isAIChatContext: Bool = false
    ) {
        self.bundleID = bundleID
        self.fieldKind = fieldKind
        self.secureInputActive = secureInputActive
        self.isExemptApp = isExemptApp
        self.microphoneHeldByConferenceApp = microphoneHeldByConferenceApp
        self.presentationOrScreenShareActive = presentationOrScreenShareActive
        self.systemMuted = systemMuted
        self.isAIChatContext = isAIChatContext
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
    /// V13: how long the microphone was actually held for this event.
    /// Only Tier 3 observes this directly (onset-to-offset); Tiers 1/2
    /// fire on an instantaneous paste, so this is `0` there — a real,
    /// observed duration is what makes a `speed_samples` row honest
    /// rather than a second layer of guessing on top of `estimatedWords`.
    public var durationSeconds: TimeInterval

    public init(at: Date, targetBundleID: String, sourceApp: String, estimatedWords: Int, tier: DetectionTier, confidence: Double, durationSeconds: TimeInterval = 0) {
        self.at = at
        self.targetBundleID = targetBundleID
        self.sourceApp = sourceApp
        self.estimatedWords = estimatedWords
        self.tier = tier
        self.confidence = confidence
        self.durationSeconds = durationSeconds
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
    /// F-BLK-7's per-app-per-hour ceiling — was a hardcoded `2` in
    /// `TriggerEvaluator.checkFrequencyCaps` until a conditioning-style
    /// alpha-test workflow (a nudge on every ~10 typed words) needed it
    /// much higher than any of the four fixed presets would ever want.
    public var maxNudgesPerAppPerHour: Int

    public init(charThreshold: Int, minDuration: TimeInterval, pauseTolerance: TimeInterval, slowWriterDuration: TimeInterval, minGapMinutes: Int, dailyCap: Int, maxNudgesPerAppPerHour: Int = 2) {
        self.charThreshold = charThreshold
        self.minDuration = minDuration
        self.pauseTolerance = pauseTolerance
        self.slowWriterDuration = slowWriterDuration
        self.minGapMinutes = minGapMinutes
        self.dailyCap = dailyCap
        self.maxNudgesPerAppPerHour = maxNudgesPerAppPerHour
    }

    /// Custom decoding so an existing `settings.json` from before this
    /// field existed still loads — a missing key defaults to `2`, matching
    /// the hardcoded value every user's settings file was already living
    /// under. Without this, `SettingsStore.load()`'s decode would fail on
    /// every pre-existing settings file and silently reset ALL settings
    /// (exempt apps, style, everything) back to `.default`, not just this
    /// one field.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        charThreshold = try container.decode(Int.self, forKey: .charThreshold)
        minDuration = try container.decode(TimeInterval.self, forKey: .minDuration)
        pauseTolerance = try container.decode(TimeInterval.self, forKey: .pauseTolerance)
        slowWriterDuration = try container.decode(TimeInterval.self, forKey: .slowWriterDuration)
        minGapMinutes = try container.decode(Int.self, forKey: .minGapMinutes)
        dailyCap = try container.decode(Int.self, forKey: .dailyCap)
        maxNudgesPerAppPerHour = try container.decodeIfPresent(Int.self, forKey: .maxNudgesPerAppPerHour) ?? 2
    }
}

/// V3: a daily quiet window ("vor 9 Uhr und nach 18 Uhr still"). Handles
/// wraparound (e.g. 22:00–07:00) so a single overnight window doesn't need
/// two entries. Minutes are minutes-since-midnight in the user's local time.
public struct QuietHours: Codable, Equatable {
    public var enabled: Bool
    public var startMinute: Int // 0...1439
    public var endMinute: Int   // 0...1439

    public init(enabled: Bool, startMinute: Int, endMinute: Int) {
        self.enabled = enabled
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    public static let disabled = QuietHours(enabled: false, startMinute: 22 * 60, endMinute: 7 * 60)

    /// Pure function, deliberately taking a `Calendar` and `Date` rather
    /// than reading the system calendar itself — keeps it testable without
    /// a time-zone-dependent environment.
    public func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        guard enabled else { return false }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if startMinute == endMinute { return false } // a zero-length window is "never"
        if startMinute < endMinute {
            return minuteOfDay >= startMinute && minuteOfDay < endMinute
        } else {
            // Wraps past midnight, e.g. 22:00–07:00.
            return minuteOfDay >= startMinute || minuteOfDay < endMinute
        }
    }
}

/// V15: per-app overrides for style and/or sensitivity (F-STY-6). Any
/// `nil` field falls back to the global setting — this is additive, never
/// a full replacement of `Settings`.
public struct AppOverride: Codable, Equatable {
    public var style: NudgeStyle?
    public var preset: SensitivityPreset?
    public var disabled: Bool // fully silences this app, distinct from the exempt list so it can be toggled without losing the rest of the override

    public init(style: NudgeStyle? = nil, preset: SensitivityPreset? = nil, disabled: Bool = false) {
        self.style = style
        self.preset = preset
        self.disabled = disabled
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
    /// V7: replaces the old plain `globallyPaused: Bool`. `nil` = not
    /// paused; a date = paused until then. A pause menu with fixed options
    /// (30 min / 2 h / heute / bis auf Weiteres) and the emergency hotkey
    /// both just set this to a computed date — one mechanism for both.
    public var pausedUntil: Date?
    public var quietHours: QuietHours
    public var muteWhenSystemMuted: Bool
    public var targetDictationShare: Double // F-ADP-2, default 0.6
    public var exemptBundleIDs: Set<String>
    /// V5: "in dieser App heute nicht mehr" / "in dieser App nie mehr"
    /// resolve to a snooze-until date per bundle ID — nie mehr is
    /// represented as `.distantFuture`, which also makes it show up
    /// exactly like a long snooze everywhere else in the logic.
    public var snoozedUntil: [String: Date]
    /// V11: AI-chat contexts get a lower effective threshold. See `Context.isAIChatContext`.
    public var aiChatBundleIDs: Set<String>
    public var aiChatThresholdMultiplier: Double // < 1.0 lowers the bar; 0.5 default
    /// V15: per-app style/sensitivity overrides (F-STY-6).
    public var perAppOverrides: [String: AppOverride]

    public static let `default` = Settings(
        preset: .normal,
        sensitivity: SensitivityPreset.normal.defaults!,
        style: .notable,
        dictationCooldownMinutes: 10,
        correctionWindowSeconds: 60,
        abandonWindowSeconds: 8,
        lastCharRecencySeconds: 1.5,
        pausedUntil: nil,
        quietHours: .disabled,
        muteWhenSystemMuted: true,
        targetDictationShare: 0.6,
        exemptBundleIDs: Settings.defaultExemptBundleIDs,
        snoozedUntil: [:],
        aiChatBundleIDs: Settings.defaultAIChatBundleIDs,
        aiChatThresholdMultiplier: 0.5,
        perAppOverrides: [:]
    )

    public static let defaultExemptBundleIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.WebStorm",
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", // Cursor
        "com.apple.dt.Xcode", "app.zed.Zed", "com.sublimetext.4",
        "com.agilebits.onepassword7", "com.1password.1password",
        "com.bitwarden.desktop", "com.apple.keychainaccess"
    ]

    /// V11: known AI-chat surfaces. Deliberately narrow — an IDE with a
    /// chat sidebar (Cursor, VS Code+Copilot) is already on the exempt
    /// list above for its normal editing use, so it's left out here too
    /// rather than trying to distinguish "typing code" from "typing a
    /// prompt" within the same app, which the sensing layer cannot do.
    public static let defaultAIChatBundleIDs: Set<String> = [
        "com.anthropic.claudefordesktop",
        "com.openai.chat",
        "ai.perplexity.mac",
    ]

    /// Resolves the effective override for one app, or `nil` if none is
    /// set — callers fall back to the global settings in that case.
    public func override(for bundleID: String) -> AppOverride? {
        perAppOverrides[bundleID]
    }
}

// MARK: - Trigger decision (F-TRG, F-BLK)

public enum BlockReason: String, Codable {
    case paused              // V7: was `globallyPausedOrQuietHours`, split for clearer diagnostics (V17)
    case quietHours          // V3
    case appSnoozed          // V5
    case appDisabledByOverride // V15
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

    /// Human-readable German sentence for the diagnostics view (V17) and
    /// for the log — one place that knows how to phrase every reason,
    /// instead of scattering ad-hoc strings across the UI layer.
    public var explanation: String {
        switch self {
        case .paused: return "TalkRemind ist pausiert"
        case .quietHours: return "Ruhezeit ist aktiv"
        case .appSnoozed: return "Diese App wurde vom Nutzer stummgeschaltet"
        case .appDisabledByOverride: return "Diese App ist per App-Einstellung abgeschaltet"
        case .secureInput: return "Passwortfeld aktiv"
        case .exemptApp: return "App ist auf der Ausnahmeliste"
        case .dictationCooldown: return "Kürzlich diktiert — Ruhezeit läuft noch"
        case .correctionWindow: return "Nachkorrektur eines Diktats"
        case .conferenceOrPresentation: return "Konferenz- oder Präsentationsmodus aktiv"
        case .systemMutedAndQuiet: return "System ist stummgeschaltet"
        case .frequencyCap: return "Frequenzdeckel erreicht"
        case .habituationDamped: return "Gewöhnungsschutz aktiv"
        case .targetAlreadyMet: return "Tagesziel bereits erreicht"
        case .belowThreshold: return "Zeichenschwelle noch nicht erreicht"
        case .alreadyNudgedInRun: return "In diesem Tipplauf schon gezeigt"
        case .notRecentEnough: return "Letzter Tastendruck liegt zu lange zurück"
        }
    }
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
