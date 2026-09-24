import Foundation
import ApplicationServices

/// Accessibility permission handling. Per bauplan §6, `AXIsProcessTrustedWithOptions`
/// with the prompt option must be called at most once per launch — calling
/// it repeatedly reopens System Settings each time, which is exactly the
/// kind of thing that makes people distrust an app immediately.
public enum Permissions {

    /// Deep link to System Settings › Privacy & Security › Accessibility.
    /// Opening it is fine on an explicit click — the once-per-launch rule
    /// only concerns the unsolicited prompt below.
    public static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    public static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    private static var didPromptThisLaunch = false

    /// Prompts the user once per launch if not already trusted. Safe to
    /// call multiple times — only the first call with `prompt: true`
    /// actually triggers the system dialog.
    @discardableResult
    public static func requestAccessibilityIfNeeded() -> Bool {
        if isAccessibilityTrusted() { return true }
        guard !didPromptThisLaunch else { return false }
        didPromptThisLaunch = true
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(options)
    }
}
