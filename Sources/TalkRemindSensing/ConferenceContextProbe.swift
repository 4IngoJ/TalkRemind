import Foundation
import CoreGraphics
import TalkRemindCore

/// F-BLK-5: microphone-held-by-conference-app and screen-share/presentation
/// detection. Two honest simplifications, documented rather than hidden:
///
/// 1. Conference detection is a fixed bundle-ID list, same mechanism as
///    the dictation-app catalog. It cannot distinguish "Slack with a
///    huddle live" from some hypothetical future Slack feature that also
///    holds audio input — but in practice, ordinary Slack usage (typing,
///    reading) never holds the input device, so this is a safe proxy.
/// 2. Screen-share/presentation detection has NO working system API left
///    on current macOS — `CGDisplayIsCaptured` was removed entirely (it
///    reports "unavailable: No longer supported" even at compile time on
///    the macOS 26 SDK), and there is no public replacement that reports
///    "some other process is capturing/mirroring this display" without
///    itself requesting a screen-recording grant, which would be a much
///    bigger privacy ask than anything else in this app. So
///    `isScreenBeingCapturedOrMirrored()` always returns `false` for now.
///    In practice this means F-BLK-5 still fires correctly for the
///    common case — a video call, which also holds the microphone and
///    is caught by `isConferenceAppHoldingMicrophone()` — and only misses
///    the narrower case of a silent screen share/recording with no call
///    active. Documented as an accepted gap, not a silent one.
public final class ConferenceContextProbe {
    private static let conferenceAppBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams2",
        "com.microsoft.teams",
        "com.cisco.webexmeetingsapp",
        "com.apple.FaceTime",
        "com.tinyspeck.slackmacgap", // Slack — see class doc: proxy via mic occupancy, not app identity alone
        "com.hnc.Discord",
        "us.zoom.videomeetings"
    ]

    private let audioProbe: AudioProbe

    public init(audioProbe: AudioProbe = AudioProbe()) {
        self.audioProbe = audioProbe
    }

    public func isConferenceAppHoldingMicrophone() -> Bool {
        let holders = Set(audioProbe.currentInputProcesses().compactMap(\.bundleID))
        return !holders.isDisjoint(with: Self.conferenceAppBundleIDs)
    }

    public func isScreenBeingCapturedOrMirrored() -> Bool {
        false // see class doc — no working system API for this remains on current macOS
    }
}
