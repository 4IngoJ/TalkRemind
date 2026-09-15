// Generates a placeholder AppIcon.icns: a mic glyph on a rounded, colored
// square. This exists so the app has SOME real .icns before Claude Design
// produces the actual artwork (see docs/design-brief.md) — a build with no
// icon at all shows a blank generic document icon in the Dock/Finder,
// which is worse for testing than an obvious placeholder.
//
// Run via Scripts/generate-icon.sh — not part of the normal build.
import AppKit

let sizes: [(Int, String)] = [
    (16, "icon_16x16"), (32, "icon_16x16@2x"),
    (32, "icon_32x32"), (64, "icon_32x32@2x"),
    (128, "icon_128x128"), (256, "icon_128x128@2x"),
    (256, "icon_256x256"), (512, "icon_256x256@2x"),
    (512, "icon_512x512"), (1024, "icon_512x512@2x"),
]

let outputDir = CommandLine.arguments[1]
let iconsetPath = "\(outputDir)/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let cornerRadius = CGFloat(size) * 0.2237 // matches macOS's standard "squircle" rounding ratio
    let backgroundPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    // A calm blue-violet gradient — placeholder only, not a brand color decision.
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.35, green: 0.42, blue: 0.98, alpha: 1.0),
        NSColor(calibratedRed: 0.55, green: 0.36, blue: 0.92, alpha: 1.0)
    ])
    gradient?.draw(in: backgroundPath, angle: -90)

    if let symbolImage = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil) {
        let config = NSImage.SymbolConfiguration(pointSize: CGFloat(size) * 0.5, weight: .medium)
        let configured = symbolImage.withSymbolConfiguration(config) ?? symbolImage
        let symbolSize = configured.size

        // Render + tint the glyph on its OWN transparent canvas first.
        // Doing the sourceAtop tint directly on the icon canvas doesn't
        // work: the background there is already fully opaque, so
        // "replace color where destination alpha > 0" matches the whole
        // rect, not just the glyph's shape — this produced a solid white
        // square instead of a mic icon on the first attempt.
        let glyphImage = NSImage(size: symbolSize)
        glyphImage.lockFocus()
        configured.draw(in: NSRect(origin: .zero, size: symbolSize), from: .zero, operation: .sourceOver, fraction: 1.0)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: symbolSize).fill(using: .sourceAtop)
        glyphImage.unlockFocus()

        let origin = NSPoint(x: (CGFloat(size) - symbolSize.width) / 2, y: (CGFloat(size) - symbolSize.height) / 2)
        glyphImage.draw(in: NSRect(origin: origin, size: symbolSize), from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    image.unlockFocus()
    return image
}

for (size, name) in sizes {
    let image = renderIcon(size: size)
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { continue }
    let path = "\(iconsetPath)/\(name).png"
    try? png.write(to: URL(fileURLWithPath: path))
}

print("Wrote \(iconsetPath)")
