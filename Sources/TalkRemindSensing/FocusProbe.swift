import Foundation
import AppKit
import ApplicationServices
import Carbon.HIToolbox
import TalkRemindCore

/// Reads which app is frontmost and what kind of field is focused —
/// F-CTX-1/2, F-CNT-1. Everything here is asynchronous and cached for up
/// to 2 seconds (bauplan §3.2) so it never sits in the CGEventTap thread's
/// critical path.
///
/// Hard invariant: this file calls `kAXNumberOfCharactersAttribute` and
/// nothing else that could return text. `kAXValueAttribute` must never
/// appear here or anywhere else in the project — see the lint check in
/// `Tests/TalkRemindCoreTests/NoTextAttributeLintTests.swift`.
public final class FocusProbe {
    public struct Snapshot {
        public let bundleID: String
        public let fieldKind: FieldKind
        public let secureInputActive: Bool
        public let numberOfCharacters: Int?
        public let insertionPointBounds: CGRect?
        public let capturedAt: Date
        /// True when the focused AX element differs from the one seen on
        /// the previous successful capture — a field/document switch, not
        /// the same field growing. F-CNT/Stufe 1 (erkennungsdynamik.md §3)
        /// is specifically defined as "das fokussierte Element... springt":
        /// a character-count comparison only means something when it's the
        /// *same* element on both sides. Callers must not run jump
        /// detection when this is true, or switching between two emails,
        /// chat messages, or browser tabs reads as a multi-hundred-word
        /// "dictation" the instant the new field has more text than the
        /// old baseline happened to have.
        public let focusChanged: Bool
    }

    private let queue = DispatchQueue(label: "com.talkremind.focusprobe", qos: .utility)
    private var cache: Snapshot?
    private let cacheLifetime: TimeInterval = 2.0
    private let systemWideElement = AXUIElementCreateSystemWide()
    /// Identity of the focused element as of the last successful capture —
    /// AXUIElement supports CFEqual, which is the only reliable way to
    /// tell "still the same field" from "a different field that happens to
    /// be focused now" (fieldKind/role alone can't: two AXTextAreas are
    /// indistinguishable by role).
    private var lastFocusedElement: AXUIElement?

    public init() {}

    public func currentFrontmostBundleID() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
    }

    /// Synchronous, cache-aware snapshot. The first call after cache
    /// expiry does the AX round-trip inline on the calling (utility) queue
    /// — never on the event-tap thread, always from the run-machine
    /// dispatcher which already hops off that thread.
    public func snapshot(bundleID: String) -> Snapshot {
        if let cached = cache, cached.bundleID == bundleID, Date().timeIntervalSince(cached.capturedAt) < cacheLifetime {
            return cached
        }
        let fresh = captureSnapshot(bundleID: bundleID)
        cache = fresh
        return fresh
    }

    private func captureSnapshot(bundleID: String) -> Snapshot {
        let secureInput = IsSecureEventInputEnabled()

        guard !secureInput, Permissions.isAccessibilityTrusted() else {
            lastFocusedElement = nil
            return Snapshot(bundleID: bundleID, fieldKind: .unknown, secureInputActive: secureInput,
                             numberOfCharacters: nil, insertionPointBounds: nil, capturedAt: Date(), focusChanged: true)
        }

        var focusedElementRef: CFTypeRef?
        let focusResult = AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedUIElementAttribute as CFString, &focusedElementRef)

        guard focusResult == .success, let focusedElementRef, CFGetTypeID(focusedElementRef) == AXUIElementGetTypeID() else {
            TLog.debug(.focus, "no focused AX element resolvable", fields: ["bundleID": bundleID])
            lastFocusedElement = nil
            return Snapshot(bundleID: bundleID, fieldKind: .unknown, secureInputActive: secureInput,
                             numberOfCharacters: nil, insertionPointBounds: nil, capturedAt: Date(), focusChanged: true)
        }
        // Safe: type-checked above via CFGetTypeID.
        let focusedElement = focusedElementRef as! AXUIElement

        let focusChanged = lastFocusedElement.map { !CFEqual($0, focusedElement) } ?? true
        lastFocusedElement = focusedElement

        let fieldKind = resolveFieldKind(focusedElement)
        let charCount = readCharacterCount(focusedElement)
        let caretBounds = readInsertionPointBounds(focusedElement)

        TLog.debug(.charcount, "AX snapshot", fields: [
            "bundleID": bundleID,
            "fieldKind": fieldKind.rawValue,
            "charCountAvailable": String(charCount != nil),
            "charCount": charCount.map(String.init) ?? "nil",
            "caretBoundsAvailable": String(caretBounds != nil),
            "focusChanged": String(focusChanged)
        ])

        return Snapshot(bundleID: bundleID, fieldKind: fieldKind, secureInputActive: secureInput,
                         numberOfCharacters: charCount, insertionPointBounds: caretBounds, capturedAt: Date(), focusChanged: focusChanged)
    }

    private func resolveFieldKind(_ element: AXUIElement) -> FieldKind {
        var roleRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
              let role = roleRef as? String else {
            return .unknown
        }
        switch role {
        case kAXTextAreaRole: return .area
        case kAXTextFieldRole: return .field
        default: return .unknown
        }
    }

    /// Reads ONLY the character count — a number, never the string itself.
    /// This is the load-bearing privacy guarantee of F-CNT-1: the app knows
    /// a field grew by 180 characters without ever seeing what those
    /// characters were.
    private func readCharacterCount(_ element: AXUIElement) -> Int? {
        var countRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &countRef)
        guard result == .success, let number = countRef as? NSNumber else { return nil }
        return number.intValue
    }

    /// Best-effort caret position for the `.textfield` nudge style
    /// (F-STY-3). Deliberately allowed to fail silently and often — the
    /// caller enforces the 120ms/plausibility fallback to `.notable`.
    private func readInsertionPointBounds(_ element: AXUIElement) -> CGRect? {
        var lineRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXInsertionPointLineNumberAttribute as CFString, &lineRef) == .success else {
            return nil
        }

        var rangeValueRef: CFTypeRef?
        var range = CFRange(location: 0, length: 0)
        guard let axRangeValue = AXValueCreate(.cfRange, &range) else { return nil }
        rangeValueRef = axRangeValue

        var boundsRef: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValueRef as CFTypeRef,
            &boundsRef
        )
        guard result == .success, let boundsRef, CFGetTypeID(boundsRef) == AXValueGetTypeID() else { return nil }
        let axValue = boundsRef as! AXValue
        var rect = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &rect) else { return nil }
        guard rect.width.isFinite, rect.height.isFinite, rect.origin.x.isFinite, rect.origin.y.isFinite else { return nil }
        return rect
    }
}
