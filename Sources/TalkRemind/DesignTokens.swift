import AppKit

/// Colors and metrics translated from the Claude Design redesign
/// (`docs/design-import/TalkRemind Redesign.dc.html`, design-system tokens
/// under `_ds/didact-design-system-.../tokens/*.css`). The source tokens are
/// defined in oklch, which has no direct AppKit initializer on macOS 14 —
/// every color below is a manually eyeballed sRGB approximation of its oklch
/// source, kept in a comment for anyone re-deriving these later.
///
/// This is deliberately small and additive: most of the app already uses
/// semantic system colors (`.labelColor`, `.secondaryLabelColor`, …) and
/// keeps doing so. Only the design's one fixed brand accent and its status
/// colors — which are NOT meant to track the user's system accent color —
/// live here.
enum DesignTokens {

    // MARK: - Accent (oklch(0.52 0.06 250) / dark oklch(0.70 0.075 250))

    static let accent = dynamic(light: "#5B6A8F", dark: "#8C9BC4")
    static let accentPress = dynamic(light: "#4A5878", dark: "#7182B0")
    static let accentInk = dynamic(light: "#414D68", dark: "#A7B3D2")
    static let accentLine = dynamic(light: "#C9CFDE", dark: "#454E6C")
    static let accentSoft = dynamic(light: "#EDEFF5", dark: "#2B2E3C")

    // MARK: - Status (danger / caution / settled)

    static let danger = dynamic(light: "#B23B24", dark: "#D9633F")
    static let dangerSoft = dynamic(light: "#F7E9E4", dark: "#3D2621")
    static let caution = dynamic(light: "#9C7A2A", dark: "#C9A855")
    static let cautionSoft = dynamic(light: "#F5EEDD", dark: "#362E1C")
    static let settled = dynamic(light: "#3F7A63", dark: "#6FAE94")
    static let settledSoft = dynamic(light: "#E8F1EC", dark: "#1F2F28")

    // MARK: - Surfaces (for panes that need to look "sunken" against a card)

    static let surfaceSunken = dynamic(light: "#F5F3F0", dark: "#161514")
    static let borderStrong = dynamic(light: "#D3D0CC", dark: "#403D39")

    // MARK: - Spacing (mirrors tokens/spacing.css, 4px base)

    enum Space {
        static let s1: CGFloat = 4
        static let s2: CGFloat = 8
        static let s3: CGFloat = 12
        static let s4: CGFloat = 16
        static let s5: CGFloat = 20
        static let s6: CGFloat = 24
    }

    enum Radius {
        static let xs: CGFloat = 3
        static let sm: CGFloat = 5
        static let md: CGFloat = 8
        static let lg: CGFloat = 12
    }

    // MARK: - Helpers

    private static func dynamic(light: String, dark: String) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light) ?? .labelColor
        }
    }
}

private extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255
        let g = CGFloat((value >> 8) & 0xFF) / 255
        let b = CGFloat(value & 0xFF) / 255
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}
