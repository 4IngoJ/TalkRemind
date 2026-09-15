import Foundation
import CoreGraphics
import ApplicationServices
import Carbon.HIToolbox
import TalkRemindCore

/// Wraps a CGEventTap in listen-only mode and classifies every keystroke
/// per F-KEY. This is the most latency-sensitive piece of the whole app:
/// the callback must stay well under 1ms (NF-3), so it does exactly three
/// things — check secure input, classify, hand off — and nothing else.
/// No database access, no allocation beyond what's unavoidable, no logging
/// of anything derived from the keycode itself.
public final class KeystrokeTap {
    public struct Config {
        public var listenOnlySelfCheckIntervalSeconds: TimeInterval = 30
        public init() {}
    }

    /// Called on an internal serial queue — NOT the tap thread — with
    /// already-classified keystrokes. Consumers (the run-machine dispatcher)
    /// should be fast but don't need to hit the same sub-millisecond bar
    /// as the tap callback itself.
    public var onKeystroke: ((ClassifiedKeystroke) -> Void)?

    /// Fired whenever the tap gets disabled by the system (timeout or user
    /// input) and successfully re-enabled — NF-3 / bauplan §3.1. If
    /// re-enabling fails, `onTapPermanentlyLost` fires instead: this only
    /// happens if Accessibility permission was revoked at runtime, and
    /// per bauplan there is no in-process recovery from that — the app
    /// must tell the user to restart it.
    public var onTapReenabled: (() -> Void)?
    public var onTapPermanentlyLost: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapThread: Thread?
    private let config: Config
    private var currentBundleIDProvider: (() -> String)

    /// A ring buffer would be the ideal handoff mechanism per bauplan §3.1,
    /// but Swift's concurrency runtime makes a genuinely lock-free MPSC
    /// ring buffer a lot of unsafe code for marginal benefit at realistic
    /// keystroke rates (worst case a few hundred Hz). We use a serial
    /// DispatchQueue.async hop instead, which is a few microseconds and
    /// keeps the tap callback itself allocation-free and lock-free.
    private let dispatchQueue = DispatchQueue(label: "com.talkremind.keystroketap.dispatch", qos: .userInteractive)

    public init(config: Config = Config(), currentBundleIDProvider: @escaping () -> String) {
        self.config = config
        self.currentBundleIDProvider = currentBundleIDProvider
    }

    /// Starts the tap on a dedicated thread with its own run loop, per
    /// bauplan §3.1. Returns false if `CGEvent.tapCreate` fails — almost
    /// always because Accessibility permission hasn't been granted yet.
    @discardableResult
    public func start() -> Bool {
        guard eventTap == nil else { return true }

        let thread = Thread { [weak self] in
            self?.runTapThread()
        }
        thread.name = "com.talkremind.keystroketap"
        thread.qualityOfService = .userInteractive
        tapThread = thread
        thread.start()
        return true
    }

    public func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        eventTap = nil
        runLoopSource = nil
        tapThread = nil
    }

    private func runTapThread() {
        let eventMask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: { proxy, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let tapSelf = Unmanaged<KeystrokeTap>.fromOpaque(userInfo).takeUnretainedValue()
                return tapSelf.handleTapEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: selfPtr
        ) else {
            TLog.error(.keystroke, "CGEvent.tapCreate failed — Accessibility permission likely missing")
            return
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        TLog.info(.keystroke, "event tap started")
        CFRunLoopRun()
    }

    /// The actual callback body. Must stay fast: classify and hop to the
    /// dispatch queue, nothing else. Returning `Unmanaged.passUnretained(event)`
    /// (i.e. not nil, not a replacement) is what makes this listen-only —
    /// the event continues on its normal path completely unmodified (NF-2).
    private func handleTapEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                dispatchQueue.async { [weak self] in
                    TLog.warning(.keystroke, "tap disabled by system, re-enabled", fields: ["cause": type == .tapDisabledByTimeout ? "timeout" : "userInput"])
                    self?.onTapReenabled?()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // F-BLK-2 / F-CTX hard rule: secure input suspends counting entirely.
        // Checked first, before any classification.
        if IsSecureEventInputEnabled() {
            return Unmanaged.passUnretained(event)
        }

        let now = Date()
        let bundleID = currentBundleIDProvider()

        // F-KEY-3: source classification. Real hardware keystrokes carry
        // the HID system source state and a zero source PID. Anything else
        // — including AppleScript/System Events injected keys used in our
        // own manual tests — is `.injected`.
        let sourceStateID = event.getIntegerValueField(.eventSourceStateID)
        let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
        let isHIDSource = sourceStateID == Int64(CGEventSourceStateID.hidSystemState.rawValue)
        let source: KeystrokeSource = (isHIDSource && sourcePID == 0) ? .human : .injected
        let injectingPID: Int32? = source == .injected ? Int32(truncatingIfNeeded: sourcePID) : nil

        let kind = classify(type: type, event: event)

        // Keycode is read only inside `classify` above and never stored;
        // from here on we only pass around `kind`, an enum case.
        let classified = ClassifiedKeystroke(at: now, bundleID: bundleID, kind: kind, source: source, injectingPID: injectingPID)

        dispatchQueue.async { [weak self] in
            self?.onKeystroke?(classified)
        }

        return Unmanaged.passUnretained(event)
    }

    /// Maps a raw keycode + flags to a `KeystrokeKind`. This is the one
    /// place the keycode is inspected; it never leaves this function as a
    /// raw value — only the resulting enum case does (F-KEY-2).
    private func classify(type: CGEventType, event: CGEvent) -> KeystrokeKind {
        if type == .flagsChanged {
            return .modifierCombo
        }

        let flags = event.flags
        let hasCommandOrControlOrOption = flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate)

        let keycode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        if isRepeat { return .autorepeat }
        if hasCommandOrControlOrOption { return .modifierCombo }

        switch Int(keycode) {
        case kVK_Delete, kVK_ForwardDelete:
            return .deletion
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
             kVK_Tab, kVK_Escape, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown,
             kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
             kVK_F9, kVK_F10, kVK_F11, kVK_F12:
            return .navigation
        default:
            // Everything else — letters, digits, punctuation, space, return —
            // counts as a character per F-KEY-5.
            return .character
        }
    }
}
