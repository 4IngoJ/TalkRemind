import Foundation

/// From the Lemon Squeezy dashboard (Store → Products → TalkRemind →
/// variant's "Buy now" link). This is the *live* checkout — the price and
/// URL only ever come from this hardcoded config, Lemon Squeezy is never
/// queried at runtime, so both must be kept in sync with the dashboard by hand.
enum LemonSqueezyConfig {
    static let checkoutURLString = "https://4ingoj.lemonsqueezy.com/checkout/buy/e41d805f-da5a-44f1-b200-539884c56627"
    static let variantId = "2129273"
    static let priceDisplay = "6,99 €"
}

enum LicenseStatus: Equatable {
    case trial(daysRemaining: Int)
    case trialExpired
    case licensed
    /// The key is still stored locally, but the last background check with
    /// Lemon Squeezy came back "invalid" for it (its activation was removed
    /// during support, the order was refunded, …) — distinct from the key
    /// being deleted outright. The app stays usable in this state; see
    /// `LicenseManager.isUsable`.
    case licenseInvalid
}

/// Trial + license-key state for one Mac. Trial start and the activated key
/// live in the Keychain (survives delete-and-reinstall, unlike
/// UserDefaults) — see KeychainStore's doc comment. Activation talks to
/// Lemon Squeezy's hosted License API (https://docs.lemonsqueezy.com/help/licensing/license-api),
/// so there is no backend of our own to run. Ported from Sideschedule's
/// LicenseManager, minus SwiftUI/Combine — TalkRemind's UI is plain AppKit,
/// so this broadcasts `stateChangedNotification` instead of `@Published`.
/// Not `@MainActor` — TalkRemind doesn't build with strict concurrency
/// checking, and every call site here is already on the main thread
/// (AppKit event handlers, or `Task {}` blocks kicked off from one).
final class LicenseManager {
    static let shared = LicenseManager()

    static let trialLength: TimeInterval = 14 * 24 * 60 * 60

    /// Posted on every status/activation/error/warning change. Any window
    /// showing license state (the Settings "Lizenz" pane, the trial-expired
    /// gate) observes this and re-reads the properties below — a plain
    /// NotificationCenter broadcast rather than Combine's `@Published`,
    /// since more than one window can be observing at once and TalkRemind
    /// has no Combine/SwiftUI dependency anywhere else.
    static let stateChangedNotification = Notification.Name("talkRemindLicenseStateChanged")

    static var checkoutURL: URL {
        URL(string: LemonSqueezyConfig.checkoutURLString) ?? URL(string: "https://lemonsqueezy.com")!
    }

    private(set) var status: LicenseStatus
    private(set) var isActivating = false
    private(set) var activationError: String?
    private(set) var deactivationWarning: String?

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.stateChangedNotification, object: nil)
    }

    private let keychain = KeychainStore(service: "com.talkremind.app.license")

    private var keyFlaggedInvalidByServer = false

    private enum StoreKey: String {
        case firstLaunchDate, licenseKey, instanceID
    }

    private init() {
        status = .trial(daysRemaining: Int(LicenseManager.trialLength / 86400))
        ensureFirstLaunchDateRecorded()
    }

    var isUsable: Bool {
        switch status {
        case .licensed, .trial, .licenseInvalid: return true
        case .trialExpired: return false
        }
    }

    private func ensureFirstLaunchDateRecorded() {
        guard keychain.string(for: StoreKey.firstLaunchDate.rawValue) == nil else { return }
        keychain.set(String(Date().timeIntervalSince1970), for: StoreKey.firstLaunchDate.rawValue)
    }

    private func recomputeStatus() {
        let newStatus: LicenseStatus
        if keychain.string(for: StoreKey.licenseKey.rawValue) != nil {
            newStatus = keyFlaggedInvalidByServer ? .licenseInvalid : .licensed
        } else if let raw = keychain.string(for: StoreKey.firstLaunchDate.rawValue), let started = TimeInterval(raw) {
            let remaining = LicenseManager.trialLength - (Date().timeIntervalSince1970 - started)
            newStatus = remaining <= 0 ? .trialExpired : .trial(daysRemaining: Int(ceil(remaining / 86400)))
        } else {
            newStatus = .trial(daysRemaining: Int(LicenseManager.trialLength / 86400))
        }
        guard newStatus != status else { return }
        status = newStatus
        notifyChange()
    }

    /// Called on every launch (menu bar apps have no natural "resume" point
    /// otherwise) so a trial that expired since the last run is caught
    /// immediately rather than at the next settings change.
    func refreshStatus() {
        recomputeStatus()
    }

    func activate(key: String) async {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            activationError = L10n.t(.licenseEnterKeyPrompt)
            notifyChange()
            return
        }

        isActivating = true
        activationError = nil
        notifyChange()
        defer { isActivating = false; notifyChange() }

        var request = URLRequest(url: URL(string: "https://api.lemonsqueezy.com/v1/licenses/activate")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let instanceName = ProcessInfo.processInfo.hostName
        request.httpBody = "license_key=\(urlEncoded(trimmed))&instance_name=\(urlEncoded(instanceName))"
            .data(using: .utf8)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                activationError = L10n.t(.licenseNoServerResponse)
                return
            }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

            guard http.statusCode == 200, json?["activated"] as? Bool == true,
                  let instance = json?["instance"] as? [String: Any],
                  let instanceId = instance["id"] as? String else {
                activationError = (json?["error"] as? String) ?? L10n.t(.licenseInvalidKey)
                return
            }

            keychain.set(trimmed, for: StoreKey.licenseKey.rawValue)
            keychain.set(instanceId, for: StoreKey.instanceID.rawValue)
            keyFlaggedInvalidByServer = false
            deactivationWarning = nil
            recomputeStatus()
        } catch {
            activationError = L10n.t(.licenseConnectionFailed) + " (\(error.localizedDescription))"
        }
    }

    /// Best-effort revalidation against Lemon Squeezy — catches a refunded
    /// or manually disabled key. Runs quietly in the background at launch
    /// (and again on demand from a "Retry" button once flagged); a network
    /// hiccup must never lock out an already-activated user, so this only
    /// ever *flags* the key on an explicit "invalid" from the server, never
    /// on a request failure — and, critically, never deletes it.
    func validateStoredLicenseInBackground() async {
        guard let key = keychain.string(for: StoreKey.licenseKey.rawValue),
              let instanceId = keychain.string(for: StoreKey.instanceID.rawValue) else { return }

        var request = URLRequest(url: URL(string: "https://api.lemonsqueezy.com/v1/licenses/validate")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "license_key=\(urlEncoded(key))&instance_id=\(urlEncoded(instanceId))".data(using: .utf8)

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        let serverSaysInvalid = json["valid"] as? Bool == false
        guard serverSaysInvalid != keyFlaggedInvalidByServer else { return }
        keyFlaggedInvalidByServer = serverSaysInvalid
        recomputeStatus()
    }

    /// "Deactivate this Mac" — releases the activation slot at Lemon
    /// Squeezy *and* forgets the key locally. The local half runs
    /// regardless of how the server call goes; see the equivalent method
    /// in Sideschedule's LicenseManager for the full reasoning.
    func deactivate() {
        let key = keychain.string(for: StoreKey.licenseKey.rawValue)
        let instanceId = keychain.string(for: StoreKey.instanceID.rawValue)

        keychain.delete(StoreKey.licenseKey.rawValue)
        keychain.delete(StoreKey.instanceID.rawValue)
        keyFlaggedInvalidByServer = false
        recomputeStatus()

        guard let key, let instanceId else { return }
        Task { [weak self] in
            let released = await Self.releaseActivationSlot(key: key, instanceId: instanceId)
            self?.deactivationWarning = released ? nil : L10n.t(.licenseDeactivateOfflineWarning)
            self?.notifyChange()
        }
    }

    @discardableResult
    private nonisolated static func releaseActivationSlot(key: String, instanceId: String) async -> Bool {
        var request = URLRequest(url: URL(string: "https://api.lemonsqueezy.com/v1/licenses/deactivate")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let encoded = { (value: String) in value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value }
        request.httpBody = "license_key=\(encoded(key))&instance_id=\(encoded(instanceId))".data(using: .utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return json["deactivated"] as? Bool == true
    }

    private func urlEncoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}
