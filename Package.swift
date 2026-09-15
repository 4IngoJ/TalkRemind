// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TalkRemind",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TalkRemind", targets: ["TalkRemind"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        // Pure logic: state machines, trigger/block decisions, adaptive policy.
        // No AppKit, no system frameworks — fully unit-testable without a running app.
        .target(
            name: "TalkRemindCore",
            dependencies: [.product(name: "GRDB", package: "GRDB.swift")],
            path: "Sources/TalkRemindCore"
        ),
        // OS-facing sensing layer: CGEventTap, Accessibility, CoreAudio.
        .target(
            name: "TalkRemindSensing",
            dependencies: ["TalkRemindCore"],
            path: "Sources/TalkRemindSensing",
            linkerSettings: [
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Carbon")
            ]
        ),
        // The app itself: menu bar UI, diagnostics window, wiring.
        .executableTarget(
            name: "TalkRemind",
            dependencies: ["TalkRemindCore", "TalkRemindSensing", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/TalkRemind",
            resources: [
                .copy("Resources/dictation-apps.json")
            ]
        ),
        .testTarget(
            name: "TalkRemindCoreTests",
            dependencies: ["TalkRemindCore"],
            path: "Tests/TalkRemindCoreTests"
        )
    ]
)
