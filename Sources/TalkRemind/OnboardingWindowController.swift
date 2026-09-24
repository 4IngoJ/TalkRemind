import AppKit
import SwiftUI
import TalkRemindCore
import TalkRemindSensing

/// F-ONB-1..5: the four-step onboarding — what the app does, permission
/// with reasoning, confirm dictation app + hotkey, pick a nudge style.
/// The controller owns all behavior (permission checks, the dictation test,
/// persisting choices); `OnboardingView` only renders `OnboardingModel`.
/// Still no Interface Builder dependency (bauplan §1) — the SwiftUI view is
/// hosted in a plain NSWindow.
final class OnboardingWindowController: NSWindowController {
    private static let testDuration: TimeInterval = 20
    private static let permissionPollInterval: TimeInterval = 1

    private let catalog: DictationAppsCatalog
    private let onComplete: () -> Void
    private let model: OnboardingModel

    private var testAudioProbe: AudioProbe?
    private var testTimer: Timer?
    private var permissionPollTimer: Timer?
    private var becomeKeyObserver: NSObjectProtocol?

    init(catalog: DictationAppsCatalog, onComplete: @escaping () -> Void) {
        self.catalog = catalog
        self.onComplete = onComplete

        let installedIndices = catalog.apps.indices.filter {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: catalog.apps[$0].bundleId) != nil
        }
        // V9: with exactly one dictation app installed, don't make the user
        // pick from a list of eleven — say what was found, picker collapsed.
        let detectedName = installedIndices.count == 1 ? catalog.apps[installedIndices[0]].displayName : nil
        self.model = OnboardingModel(
            appOptions: Self.appOptions(for: catalog),
            selectedAppIndex: installedIndices.first ?? 0,
            detectedAppName: detectedName,
            launchAtLoginAvailable: LaunchAtLogin.isAvailable
        )

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: OnboardingView.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.t(.onboardingWindowTitle)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        let hostingView = NSHostingView(rootView: OnboardingView(model: model))
        hostingView.sizingOptions = []
        window.contentView = hostingView
        window.center()

        super.init(window: window)

        model.onRequestPermission = { [weak self] in self?.requestPermission() }
        model.onStartTest = { [weak self] in self?.startDictationTest() }
        model.onPageShown = { [weak self] _ in self?.refreshPermissionStatus() }
        model.onFinish = { [weak self] in self?.finish() }

        // Display-only: pick up a grant made in System Settings as soon as
        // the person comes back to this window.
        becomeKeyObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            self?.refreshPermissionStatus()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private static func appOptions(for catalog: DictationAppsCatalog) -> [OnboardingModel.AppOption] {
        guard !catalog.apps.isEmpty else {
            return [.init(id: 0, title: L10n.t(.onb2DefaultAppName), icon: nil)]
        }
        return catalog.apps.enumerated().map { index, app in
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleId)
            let title = url != nil ? "\(app.displayName)\(L10n.t(.onb2InstalledSuffix))" : app.displayName
            return .init(id: index, title: title, icon: url.map { NSWorkspace.shared.icon(forFile: $0.path) })
        }
    }

    private func finish() {
        stopDictationTest()
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        if let becomeKeyObserver { NotificationCenter.default.removeObserver(becomeKeyObserver) }
        becomeKeyObserver = nil
        if let entry = catalog.apps[safe: model.selectedAppIndex] {
            Preferences.chosenDictationAppBundleID = entry.bundleId
            Preferences.chosenDictationAppHotkeyHint = entry.defaultHotkeyHint ?? L10n.t(.dictationAppGenericFallback)
        }
        Preferences.chosenStyle = model.style
        if LaunchAtLogin.isAvailable {
            LaunchAtLogin.setEnabled(model.launchAtLogin)
        }
        Preferences.onboardingCompleted = true
        TLog.notice(.app, "onboarding completed", fields: [
            "chosenApp": Preferences.chosenDictationAppBundleID ?? "none",
            "style": model.style.rawValue
        ])
        window?.close()
        onComplete()
    }

    // MARK: - Permission (F-ONB-2)

    private func requestPermission() {
        // AppDelegate already spent the once-per-launch system prompt, so
        // after that the prompt call is a no-op — open Settings directly.
        if !Permissions.requestAccessibilityIfNeeded(), let url = Permissions.accessibilitySettingsURL {
            NSWorkspace.shared.open(url)
        }
        refreshPermissionStatus()
    }

    private func refreshPermissionStatus() {
        let trusted = Permissions.isAccessibilityTrusted()
        if trusted != model.permissionGranted { model.permissionGranted = trusted }
        updatePermissionPolling()
    }

    /// While the permission page is open and access is missing, poll so the
    /// status flips the moment the toggle in System Settings is switched.
    private func updatePermissionPolling() {
        let shouldPoll = model.page == 1 && !model.permissionGranted && window?.isVisible == true
        if shouldPoll, permissionPollTimer == nil {
            permissionPollTimer = Timer.scheduledTimer(withTimeInterval: Self.permissionPollInterval, repeats: true) { [weak self] _ in
                self?.refreshPermissionStatus()
            }
        } else if !shouldPoll {
            permissionPollTimer?.invalidate()
            permissionPollTimer = nil
        }
    }

    // MARK: - Dictation test (F-ONB-3)

    private func startDictationTest() {
        guard let entry = catalog.apps[safe: model.selectedAppIndex] else { return }
        stopDictationTest()

        let probe = AudioProbe()
        testAudioProbe = probe
        let startedAt = Date()
        let deadline = startedAt.addingTimeInterval(Self.testDuration)
        model.test = .running(
            message: String(format: L10n.t(.onb2LoadingFormat), entry.displayName),
            start: startedAt,
            deadline: deadline
        )

        testTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }

            let holders = probe.currentInputProcesses().compactMap(\.bundleID)
            if holders.contains(entry.bundleId) {
                let elapsed = Date().timeIntervalSince(startedAt)
                TLog.notice(.dictation, "onboarding test: confirmed via Tier-3 mic occupancy", fields: ["app": entry.bundleId, "elapsedSeconds": String(format: "%.1f", elapsed)])
                self.model.test = .success(Self.successMessage(appName: entry.displayName, elapsedSeconds: elapsed))
                self.stopDictationTest()
                return
            }

            if Date() >= deadline {
                TLog.warning(.dictation, "onboarding test: not confirmed within 20s", fields: ["app": entry.bundleId])
                self.model.test = .timeout
                self.stopDictationTest()
            }
        }
    }

    /// V10: turn a bare "erkannt" into a first, real success moment — the
    /// numbers are estimates (we only observe how long the microphone was
    /// held, not a transcript), so they're labeled as such rather than
    /// presented as measured fact. Speaking-rate and typing-rate constants
    /// are literature defaults (erkennungsdynamik.md / Stanford 2016);
    /// F-STAT-2 replaces both with the person's own measured speeds once
    /// enough real usage exists.
    private static func successMessage(appName: String, elapsedSeconds: TimeInterval) -> String {
        let assumedSpeakingWordsPerSecond = 2.3 // ~140 wpm
        let assumedTypingWordsPerSecond = 0.67  // ~40 wpm
        let estimatedWords = max(1, Int((elapsedSeconds * assumedSpeakingWordsPerSecond).rounded()))
        let typingSeconds = Double(estimatedWords) / assumedTypingWordsPerSecond
        return String(format: L10n.t(.onb2SuccessMessageFormat), appName, elapsedSeconds, estimatedWords, typingSeconds)
    }

    private func stopDictationTest() {
        testTimer?.invalidate()
        testTimer = nil
        testAudioProbe = nil
    }
}

/// Everything the onboarding view shows or edits. Behavior is injected as
/// closures by `OnboardingWindowController`.
final class OnboardingModel: ObservableObject {
    enum TestState: Equatable {
        case idle
        case running(message: String, start: Date, deadline: Date)
        case success(String)
        case timeout
    }

    struct AppOption: Identifiable {
        let id: Int
        let title: String
        let icon: NSImage?
    }

    static let pageCount = 4

    /// The didact brand intro sits in front of the four setup steps and is
    /// not one of them (no page dot, no Back target).
    @Published private(set) var hasStarted = false
    @Published private(set) var page = 0
    @Published private(set) var isMovingForward = true
    @Published var permissionGranted = false
    @Published var selectedAppIndex: Int
    @Published var isAppPickerRevealed: Bool
    @Published var test: TestState = .idle
    @Published var style: NudgeStyle = .notable
    // V2: suggested on by default — a background app that needs to be
    // started by hand after every restart won't be running when it matters.
    @Published var launchAtLogin: Bool

    let appOptions: [AppOption]
    let detectedAppName: String?
    let launchAtLoginAvailable: Bool

    var onRequestPermission: () -> Void = {}
    var onStartTest: () -> Void = {}
    var onPageShown: (Int) -> Void = { _ in }
    var onFinish: () -> Void = {}

    init(appOptions: [AppOption], selectedAppIndex: Int, detectedAppName: String?, launchAtLoginAvailable: Bool) {
        self.appOptions = appOptions
        self.selectedAppIndex = selectedAppIndex
        self.detectedAppName = detectedAppName
        self.isAppPickerRevealed = detectedAppName == nil
        self.launchAtLoginAvailable = launchAtLoginAvailable
        self.launchAtLogin = launchAtLoginAvailable
    }

    var isLastPage: Bool { page == Self.pageCount - 1 }

    func start() {
        withAnimation(.spring(response: 0.6, dampingFraction: 0.88)) { hasStarted = true }
    }

    func next() {
        if isLastPage { onFinish(); return }
        go(to: page + 1)
    }

    func back() {
        guard page > 0 else { return }
        go(to: page - 1)
    }

    private func go(to index: Int) {
        // Direction is set one run-loop turn before the page swaps so the
        // outgoing page's removal transition already sees the new direction.
        isMovingForward = index > page
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { self.page = index }
            self.onPageShown(index)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
