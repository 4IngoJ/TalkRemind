import AppKit

/// The TalkRemind "TR" mark as a vector path, transcribed from the brand
/// SVG (`TalkRemind_large.svg`, 917 × 917 viewBox, y pointing down). Only
/// the visible shapes are kept: two stems, the R's bowl and leg, and the
/// diagonal's top-left cut — the diagonal's other segments lie inside the
/// stems and add nothing to the silhouette.
enum TalkRemindLogo {
    private static let viewBox: CGFloat = 917

    /// The mark scaled to fit `rect` (a flipped, y-down coordinate space).
    static func path(in rect: NSRect) -> NSBezierPath {
        let path = NSBezierPath()
        path.windingRule = .nonZero

        // Stems
        path.appendRect(NSRect(x: 220.099, y: 0, width: 110.05, height: 915.592))
        path.appendRect(NSRect(x: 428.101, y: 0, width: 110.05, height: 915.592))

        // Bowl: half disc on the right of the second stem
        path.move(to: NSPoint(x: 647.086, y: 0))
        path.line(to: NSPoint(x: 647.086, y: 541.461))
        path.curve(to: NSPoint(x: 913.36, y: 270.73), controlPoint1: NSPoint(x: 794.145, y: 541.461), controlPoint2: NSPoint(x: 913.36, y: 420.251))
        path.curve(to: NSPoint(x: 647.086, y: 0), controlPoint1: NSPoint(x: 913.36, y: 121.21), controlPoint2: NSPoint(x: 794.145, y: 0))
        path.close()

        // Leg
        appendPolygon([(781.504, 915.587), (648.205, 779.012), (648.201, 621.274), (913.362, 892.882), (913.36, 915.589)], to: path)

        // Diagonal, top-left segment
        appendPolygon([(41.674, 0), (110.051, 70.041), (110.049, 227.638), (0.002, 114.884), (0.001, 0)], to: path)

        let scale = min(rect.width, rect.height) / viewBox
        var transform = AffineTransform(scale: scale)
        transform.append(AffineTransform(
            translationByX: rect.minX + (rect.width - viewBox * scale) / 2,
            byY: rect.minY + (rect.height - viewBox * scale) / 2
        ))
        path.transform(using: transform)
        return path
    }

    private static func appendPolygon(_ points: [(CGFloat, CGFloat)], to path: NSBezierPath) {
        guard let first = points.first else { return }
        path.move(to: NSPoint(x: first.0, y: first.1))
        points.dropFirst().forEach { path.line(to: NSPoint(x: $0.0, y: $0.1)) }
        path.close()
    }
}
