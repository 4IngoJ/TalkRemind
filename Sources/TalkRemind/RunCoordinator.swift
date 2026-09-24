import AppKit
import Foundation
import TalkRemindCore
import TalkRemindSensing

/// Wires the sensing layer to the pure decision logic and back out to a
/// nudge. This is the "Engine" layer from bauplan §2, collapsed into one
/// coordinator for Etappe 1/2 — it will likely split into TriggerEvaluator-
/// facing pieces once the diagnostics prove the pipeline out.
///
/// Everything this class does gets logged, per the user's ask: this is the
/// mechanism that lets functioning and failure be recognized from the log
/// file alone, without attaching a debugger or watching the screen.
/// F-STAT-6 diagnostics table (docs/design-brief.md §3.6): one entry per
/// trigger decision worth showing a person, oldest first. Deliberately
/// in-memory and capped rather than parsed back out of the JSONL log —
/// exact and decoupled from log-line formatting.
struct TriggerCheckRecord {
    let time: Date
    let bundleID: String
    let charCount: Int
    let result: String
}

final class RunCoordinator {
    private var keystrokeTap: KeystrokeTap!
    private let focusProbe = FocusProbe()
    private let audioProbe = AudioProbe()
    private let conferenceProbe: ConferenceContextProbe
    private let dictationDetector: DictationDetector
    private let catalog: DictationAppsCatalog

    private var runMachines: [String: TypingRunMachine] = [:]
    private var currentBundleID: String = "unknown"
    // V1: loaded from disk at init, not just Settings.default — this is
    // the fix for review-und-verbesserungen.md §1.1 (settings silently
    // reverting on every relaunch).
    private var settings: Settings
    private var history = NudgeHistory()
    private let database: TalkRemindDatabase?

    private var tickTimer: Timer?
    private var audioPollTimer: Timer?
    private var charCountPollTimer: Timer?
    private var lastKnownCharCount: [String: Int] = [:]

    /// F-TRG-2: rolling 5-minute window of human characters typed per app,
    /// accumulated independently of any single `TypingRun` — this is what
    /// lets a steady-but-bursty typist (never one long enough run to hit
    /// the main F-TRG-1 threshold) still get caught.
    private struct SlowWriterAccumulator {
        var windowStart: Date
        var chars: Int = 0
        var activeSeconds: TimeInterval = 0
        var lastCharAt: Date?
    }
    private var slowWriterAccumulators: [String: SlowWriterAccumulator] = [:]
    private var lastSlowWriterNudgeAt: [String: Date] = [:]
    private static let slowWriterWindow: TimeInterval = 300

    /// Refreshed on the existing 2s `pollAudio()` cadence rather than
    /// queried fresh on every keystroke: `makeContext` used to call
    /// `conferenceProbe.isConferenceAppHoldingMicrophone()` directly, which
    /// enumerates CoreAudio's process list — up to several times a second
    /// while typing (once from `evaluateTrigger`, once more from
    /// `accumulateSlowWriter`, both per keystroke). This value changes on
    /// the order of seconds (a call starting/ending), not per keystroke, so
    /// polling it at typing speed bought nothing but battery.
    private var cachedConferenceAppHoldingMic = false
    private var triggerLog: [TriggerCheckRecord] = []
    private static let triggerLogCap = 50
    var recentTriggerChecks: [TriggerCheckRecord] { triggerLog }

    /// Root cause of 8k+ near-duplicate `nudges` rows observed live in one
    /// session: `dictationCooldown`/`correctionWindow`/etc. are checked
    /// before the char-threshold guard in `TriggerEvaluator`, so they
    /// re-fire on *every* keystroke of a run for the whole cooldown window
    /// — unlike `belowThreshold`/`notRecentEnough`/`alreadyNudgedInRun`,
    /// which are already excluded below because they're keystroke-frequent
    /// by nature. Logging only on a reason *transition* (not on every
    /// keystroke that still has the same reason) fixes every current and
    /// future block reason at once, not just the one that happened to spam
    /// today.
    private var lastLoggedSuppressionReason: [String: BlockReason] = [:]

    /// Calibration counterpart to `alreadyNudgedInRun`: during the first 24h
    /// no nudge enters `history`, so the evaluator keeps answering `.nudge`
    /// for every further keystroke of the same run — which wrote 600+
    /// "would have nudged" rows in a single day. One row per run (keyed by
    /// the run's start) is the accurate count and all the data we need.
    private var calibrationLoggedRunStart: [String: Date] = [:]

    var onNudge: ((String, NudgeStyle, String, CGRect?) -> Void)?
    var onCalibrationSuggestion: ((CalibrationPolicy.Suggestion) -> Void)?
    var onExemptionSuggestion: ((String) -> Void)?
    private var exemptionSuggestionShownFor: Set<String> = []
    var db: TalkRemindDatabase? { database }
    var currentSettings: Settings {
        get { settings }
        set {
            settings = newValue
            SettingsStore.save(settings) // V1 — every change is persisted immediately, not just held in memory
            TLog.info(.settings, "settings updated", fields: ["preset": settings.preset.rawValue, "style": settings.style.rawValue])
        }
    }

    static func loadCatalog() -> DictationAppsCatalog {
        guard let url = Bundle.module.url(forResource: "dictation-apps", withExtension: "json") else {
            TLog.error(.dictation, "dictation-apps.json not found in bundle")
            return DictationAppsCatalog(apps: [])
        }
        return DictationAppsCatalog.load(from: url)
    }

    init() {
        do {
            database = try TalkRemindDatabase.openDefault()
        } catch {
            TLog.error(.stats, "failed to open database — stats/simulator will be unavailable this session", fields: ["error": String(describing: error)])
            database = nil
        }

        catalog = Self.loadCatalog()
        dictationDetector = DictationDetector(catalog: catalog, audioProbe: audioProbe)
        conferenceProbe = ConferenceContextProbe(audioProbe: audioProbe)

        // V1: load persisted settings rather than always starting from
        // Settings.default. Only on a genuinely first launch (no settings
        // file yet) do we seed the style from what onboarding recorded in
        // Preferences and persist that as the initial settings.json —
        // every launch after that treats settings.json as authoritative,
        // full stop, so a later change in the Settings window is never
        // silently reverted.
        let isFirstLaunch = !SettingsStore.fileExists()
        settings = SettingsStore.load()
        if isFirstLaunch {
            settings.style = Preferences.chosenStyle
            SettingsStore.save(settings)
        }

        keystrokeTap = KeystrokeTap(currentBundleIDProvider: { [weak self] in self?.currentBundleID ?? "unknown" })
        keystrokeTap.onKeystroke = { [weak self] classified in
            self?.handleKeystroke(classified)
        }
        keystrokeTap.onTapReenabled = {
            TLog.warning(.keystroke, "tap was re-enabled after being disabled by the system")
        }

        dictationDetector.onDictationDetected = { [weak self] event in
            self?.handleDictationEvent(event)
        }
    }

    func start() {
        currentBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        TLog.info(.app, "run coordinator starting", fields: ["frontmostApp": currentBundleID, "knownDictationApps": String(catalog.apps.count)])

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontmostAppChanged),
            name: NSWorkspace.didActivateApplicationNotification, object: nil
        )

        keystrokeTap.start()

        let audioProcesses = audioProbe.currentInputProcesses()
        TLog.info(.audio, "initial CoreAudio process-object probe", fields: [
            "resolvableProcessCount": String(audioProcesses.count),
            "note": "empty is normal if nothing currently holds audio input; check for OSStatus errors above if this stays empty while a dictation app is actively listening"
        ])

        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        audioPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.pollAudio()
        }
        charCountPollTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.pollCharCount()
        }
    }

    func stop() {
        keystrokeTap.stop()
        tickTimer?.invalidate()
        audioPollTimer?.invalidate()
        charCountPollTimer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func frontmostAppChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let newBundleID = app.bundleIdentifier ?? "unknown"
        guard newBundleID != currentBundleID else { return }

        TLog.debug(.focus, "frontmost app changed", fields: ["from": currentBundleID, "to": newBundleID])
        let previous = currentBundleID
        currentBundleID = newBundleID

        if let machine = runMachines[previous] {
            let output = machine.handle(.focusChanged(bundleID: newBundleID, fieldKind: .unknown, at: Date()))
            logRunOutput(output, bundleID: previous)
        }
    }

    private func machine(for bundleID: String) -> TypingRunMachine {
        if let existing = runMachines[bundleID] { return existing }
        let created = TypingRunMachine(
            bundleID: bundleID,
            pauseTolerance: settings.sensitivity.pauseTolerance,
            abandonWindow: settings.abandonWindowSeconds
        )
        runMachines[bundleID] = created
        return created
    }

    private func handleKeystroke(_ ks: ClassifiedKeystroke) {
        let m = machine(for: ks.bundleID)
        let output = m.handle(.keystroke(ks))
        logRunOutput(output, bundleID: ks.bundleID)

        if case .updated(let run) = output {
            evaluateTrigger(run: run, bundleID: ks.bundleID)
        } else if case .started(let run) = output {
            evaluateTrigger(run: run, bundleID: ks.bundleID)
        }

        if ks.kind == .character, ks.source == .human {
            accumulateSlowWriter(ks)
        }
    }

    /// F-TRG-2: updates the rolling accumulator for `ks.bundleID` and
    /// checks the slow-writer trigger on every qualifying human keystroke.
    private func accumulateSlowWriter(_ ks: ClassifiedKeystroke) {
        var acc = slowWriterAccumulators[ks.bundleID] ?? SlowWriterAccumulator(windowStart: ks.at)
        if ks.at.timeIntervalSince(acc.windowStart) > Self.slowWriterWindow {
            acc = SlowWriterAccumulator(windowStart: ks.at)
        }
        if let last = acc.lastCharAt {
            let gap = ks.at.timeIntervalSince(last)
            if gap < settings.sensitivity.pauseTolerance {
                acc.activeSeconds += gap
            }
        }
        acc.chars += 1
        acc.lastCharAt = ks.at
        slowWriterAccumulators[ks.bundleID] = acc

        let snapshot = focusProbe.snapshot(bundleID: ks.bundleID)
        let context = makeContext(bundleID: ks.bundleID, snapshot: snapshot)
        let decision = TriggerEvaluator.evaluateSlowWriter(
            accumulatedChars: acc.chars,
            accumulatedActiveSeconds: acc.activeSeconds,
            context: context,
            history: history,
            settings: settings,
            lastSlowWriterNudgeAt: lastSlowWriterNudgeAt[ks.bundleID],
            now: ks.at
        )

        guard case .nudge(let style, _) = decision else { return }
        if Date() < Preferences.calibrationEndsAt {
            TLog.debug(.trigger, "slow-writer nudge suppressed — calibration window active", fields: ["bundleID": ks.bundleID])
            return
        }

        lastSlowWriterNudgeAt[ks.bundleID] = ks.at
        // Reset so the same accumulated activity can't immediately re-fire
        // once the once-per-hour cap in TriggerEvaluator expires.
        slowWriterAccumulators[ks.bundleID] = SlowWriterAccumulator(windowStart: ks.at)

        let record = NudgeRecord(at: ks.at, bundleID: ks.bundleID, style: style)
        history.recentNudges.append(record)
        database?.recordNudge(record, fellBack: false)
        recordTriggerCheck(bundleID: ks.bundleID, charCount: acc.chars, result: "\(L10n.t(.diagnosticsNudgeShownSlowWriterPrefix)): \(style.rawValue)")
        TLog.notice(.nudge, "NUDGE FIRED (slow writer)", fields: [
            "bundleID": ks.bundleID, "style": style.rawValue, "accumulatedChars": String(acc.chars),
            "accumulatedActiveSeconds": String(format: "%.1f", acc.activeSeconds)
        ])
        onNudge?(ks.bundleID, style, Preferences.chosenDictationAppHotkeyHint, snapshot.insertionPointBounds)
    }

    private func tick() {
        for (bundleID, m) in runMachines {
            let output = m.handle(.tick(at: Date()))
            logRunOutput(output, bundleID: bundleID)
        }
        checkCalibrationCompletion()
        resolvePendingNudgeOutcomes()
    }

    /// F-ADP-4/F-ADP-1/F-ADP-3: a nudge whose 60s follow-up window has
    /// elapsed without a matching dictation event is "ignored." This is
    /// the mirror image of the `followed = true` path in
    /// `handleDictationEvent` — together they resolve every nudge exactly
    /// once, which is what makes the habituation counters meaningful.
    private func resolvePendingNudgeOutcomes() {
        let now = Date()
        for index in history.recentNudges.indices {
            guard history.recentNudges[index].followed == nil else { continue }
            guard now.timeIntervalSince(history.recentNudges[index].at) > 60 else { continue }

            history.recentNudges[index].followed = false
            AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: false)
            TLog.info(.nudge, "nudge marked as ignored", fields: ["bundleID": history.recentNudges[index].bundleID])

            let bundleID = history.recentNudges[index].bundleID
            let recentForApp = history.recentNudges.filter { $0.bundleID == bundleID && $0.followed != nil }
            if AdaptivePolicy.shouldSuggestExemption(recentNudgesForApp: recentForApp), !exemptionSuggestionShownFor.contains(bundleID) {
                exemptionSuggestionShownFor.insert(bundleID)
                TLog.notice(.settings, "exemption suggested", fields: ["bundleID": bundleID])
                onExemptionSuggestion?(bundleID)
            }
        }
    }

    /// F-ONB-4: once the 24h silent window has passed, compute a one-time
    /// suggestion from what was actually observed and surface it exactly
    /// once (`calibrationSuggestionShown` latches so it never repeats).
    private func checkCalibrationCompletion() {
        guard !Preferences.calibrationSuggestionShown, Date() >= Preferences.calibrationEndsAt else { return }
        guard let database else { return }
        let runs = database.recentTypingRuns(days: 2)
        guard let suggestion = CalibrationPolicy.suggestPreset(from: runs) else { return }
        Preferences.calibrationSuggestionShown = true
        TLog.notice(.settings, "calibration suggestion computed", fields: [
            "preset": suggestion.preset.rawValue, "perDayAverage": String(format: "%.1f", suggestion.result.perDayAverage)
        ])
        onCalibrationSuggestion?(suggestion)
    }

    private func pollCharCount() {
        let snapshot = focusProbe.snapshot(bundleID: currentBundleID)
        guard let count = snapshot.numberOfCharacters else { return }
        defer { lastKnownCharCount[currentBundleID] = count }

        // Only meaningful for the SAME focused element on both sides of the
        // comparison (erkennungsdynamik.md §3). Without this guard,
        // switching to a different email/chat message/browser tab reads as
        // a multi-hundred-character jump purely because the newly focused
        // field happens to have more characters than the old baseline.
        guard let previous = lastKnownCharCount[currentBundleID], !snapshot.focusChanged else { return }
        let delta = count - previous
        if delta > 25 {
            // Tier 1 (treating this jump as a *dictation* event) was
            // removed — it couldn't distinguish real dictation from a
            // manual paste or a text-expansion snippet, both of which
            // produce the identical signal. This still ends the run
            // (F-CNT-4/F-RUN-3): a paste-like jump isn't organic typing
            // either way, so it shouldn't count toward "typed" stats.
            if let m = runMachines[currentBundleID] {
                let output = m.handle(.charCountJump(bundleID: currentBundleID, at: Date()))
                logRunOutput(output, bundleID: currentBundleID)
            }
        } else if delta < -10 {
            TLog.debug(.charcount, "large decrease (deletion or field change)", fields: ["bundleID": currentBundleID, "delta": String(delta)])
        }

        if snapshot.fieldKind != .unknown, let m = runMachines[currentBundleID] {
            let output = m.handle(.focusChanged(bundleID: currentBundleID, fieldKind: snapshot.fieldKind, at: Date()))
            logRunOutput(output, bundleID: currentBundleID)
        }
    }

    private func pollAudio() {
        dictationDetector.pollAudioOccupancy(targetBundleID: currentBundleID, now: Date())
        cachedConferenceAppHoldingMic = conferenceProbe.isConferenceAppHoldingMicrophone()
    }

    private func handleDictationEvent(_ event: DictationEvent) {
        history.lastDictationAt[event.targetBundleID] = event.at
        TLog.notice(.dictation, "dictation event recorded", fields: [
            "targetBundleID": event.targetBundleID, "tier": String(event.tier.rawValue),
            "confidence": String(event.confidence), "estimatedWords": String(event.estimatedWords)
        ])
        database?.recordDictationEvent(event)

        // V13: only Tier 3 carries a real observed duration (onset-to-
        // offset mic occupancy) — Tiers 1/2 fire on an instantaneous
        // paste, so recording a "speed" sample there would just be
        // dividing an estimate by zero seconds. A real (words, seconds)
        // pair is what makes `Database.wordsPerSecond` honest.
        if event.durationSeconds > 0 {
            database?.recordSpeedSample(mode: "dictated", words: event.estimatedWords, seconds: event.durationSeconds)
        }

        // If a nudge was recently shown in this app, this dictation likely
        // followed it — feeds the adaptive policy (F-ADP-4/F-ADP-1).
        if let lastNudgeIndex = history.recentNudges.lastIndex(where: { $0.bundleID == event.targetBundleID && $0.followed == nil }) {
            let elapsed = event.at.timeIntervalSince(history.recentNudges[lastNudgeIndex].at)
            if elapsed <= 60 {
                history.recentNudges[lastNudgeIndex].followed = true
                AdaptivePolicy.updateHabituation(history: &history, nudgeFollowed: true)
                TLog.info(.nudge, "nudge marked as followed", fields: ["bundleID": event.targetBundleID, "elapsedSeconds": String(elapsed)])
            }
        }
    }

    private func makeContext(bundleID: String, snapshot: FocusProbe.Snapshot) -> Context {
        Context(
            bundleID: bundleID,
            fieldKind: snapshot.fieldKind,
            secureInputActive: snapshot.secureInputActive,
            isExemptApp: settings.exemptBundleIDs.contains(bundleID),
            microphoneHeldByConferenceApp: cachedConferenceAppHoldingMic,
            presentationOrScreenShareActive: conferenceProbe.isScreenBeingCapturedOrMirrored(),
            systemMuted: false,
            isAIChatContext: settings.aiChatBundleIDs.contains(bundleID)
        )
    }

    private func evaluateTrigger(run: TypingRun, bundleID: String) {
        let snapshot = focusProbe.snapshot(bundleID: bundleID)
        let context = makeContext(bundleID: bundleID, snapshot: snapshot)

        let decision = TriggerEvaluator.evaluate(run: run, context: context, history: history, settings: settings, now: Date())

        // F-ONB-4: first 24h are silent observation only — the run is
        // still recorded (F-RUN-4 handles that unconditionally in
        // logRunOutput), but no nudge is ever shown or added to
        // `history.recentNudges` during this window.
        if case .nudge = decision, Date() < Preferences.calibrationEndsAt {
            guard calibrationLoggedRunStart[bundleID] != run.startedAt else { return }
            calibrationLoggedRunStart[bundleID] = run.startedAt
            TLog.debug(.trigger, "nudge suppressed — calibration window active", fields: ["bundleID": bundleID, "calibrationEndsAt": String(Preferences.calibrationEndsAt.timeIntervalSince1970)])
            database?.recordNudge(NudgeRecord(at: Date(), bundleID: bundleID, style: settings.style), suppressedBy: "calibrationActive")
            return
        }

        switch decision {
        case .silent(let reason):
            TLog.debug(.trigger, "no nudge", fields: ["bundleID": bundleID, "reason": reason.rawValue, "charCount": String(run.charCount)])
            // F-BLK diagnostics: every suppression is logged with its reason
            // (bauplan §3.5), but only worth a DB row (or a diagnostics
            // table row) when the run actually met the trigger threshold —
            // otherwise every keystroke would write a "belowThreshold" row
            // and both the DB table and the on-screen table would be useless.
            // Beyond that, only log on a *transition* to this reason, not
            // on every keystroke that still has the same one (see
            // `lastLoggedSuppressionReason`'s doc comment).
            if reason != .belowThreshold && reason != .notRecentEnough && reason != .alreadyNudgedInRun,
               lastLoggedSuppressionReason[bundleID] != reason {
                lastLoggedSuppressionReason[bundleID] = reason
                database?.recordNudge(NudgeRecord(at: Date(), bundleID: bundleID, style: settings.style), suppressedBy: reason.rawValue)
                recordTriggerCheck(bundleID: bundleID, charCount: run.charCount, result: "\(L10n.t(.diagnosticsNoNudgePrefix)): \(reason.rawValue)")
            }
        case .nudge(let style, let forcedBySlowWriter):
            lastLoggedSuppressionReason[bundleID] = nil
            recordTriggerCheck(bundleID: bundleID, charCount: run.charCount, result: "\(L10n.t(.diagnosticsNudgeShownPrefix)): \(style.rawValue)")
            fireNudge(bundleID: bundleID, style: style, run: run, forcedBySlowWriter: forcedBySlowWriter, caretBounds: snapshot.insertionPointBounds)
        }
    }

    private func recordTriggerCheck(bundleID: String, charCount: Int, result: String) {
        triggerLog.append(TriggerCheckRecord(time: Date(), bundleID: bundleID, charCount: charCount, result: result))
        if triggerLog.count > Self.triggerLogCap {
            triggerLog.removeFirst(triggerLog.count - Self.triggerLogCap)
        }
    }

    private func fireNudge(bundleID: String, style: NudgeStyle, run: TypingRun, forcedBySlowWriter: Bool, caretBounds: CGRect?) {
        runMachines[bundleID]?.markNudgeShown()
        let record = NudgeRecord(at: Date(), bundleID: bundleID, style: style)
        history.recentNudges.append(record)
        database?.recordNudge(record, fellBack: false)

        TLog.notice(.nudge, "NUDGE FIRED", fields: [
            "bundleID": bundleID, "style": style.rawValue, "charCount": String(run.charCount),
            "duration": String(format: "%.1f", run.duration), "forcedBySlowWriter": String(forcedBySlowWriter)
        ])

        let hotkeyHint = Preferences.chosenDictationAppHotkeyHint
        onNudge?(bundleID, style, hotkeyHint, caretBounds)
    }

    private func logRunOutput(_ output: RunOutput, bundleID: String) {
        switch output {
        case .started(let run):
            TLog.debug(.run, "run started", fields: ["bundleID": bundleID, "runID": run.id.uuidString])
        case .updated(let run):
            TLog.debug(.run, "run updated", fields: ["bundleID": bundleID, "charCount": String(run.charCount), "state": run.state.rawValue])
        case .ended(let run):
            TLog.debug(.run, "run ended", fields: ["bundleID": bundleID, "charCount": String(run.charCount), "durationSeconds": String(format: "%.1f", run.duration)])
            // F-RUN-4: every completed run is persisted, nudged or not —
            // this is what the Rückspiel-Simulator (F-SET-3) replays later.
            database?.recordTypingRun(run, nudged: run.nudgeShownInThisRun)
            // V13: only genuine "chose to type" runs count toward the typed
            // speed — a correction-after-paste run is someone fixing a
            // transcription error, not a representative typing speed, and
            // would bias the estimate down.
            if !run.isCorrectionAfterPaste, run.charCount >= 20, run.duration >= 2 {
                let words = max(1, Int(Double(run.charCount) / 5.7))
                database?.recordSpeedSample(mode: "typed", words: words, seconds: run.duration)
            }
        case .none:
            break
        }
    }
}
