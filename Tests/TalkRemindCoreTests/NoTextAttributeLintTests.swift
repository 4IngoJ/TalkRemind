import XCTest

/// Enforces the hard privacy invariant from PRD §6 / bauplan §3.2: the app
/// must never read the actual text content of a field, only counts and
/// positions. This scans the whole Sources tree for the forbidden
/// AX attribute — a compile-time promise wouldn't catch a future
/// contributor adding it, so this runs on every test invocation instead.
final class NoTextAttributeLintTests: XCTestCase {
    func testKAXValueAttributeNeverAppearsInSources() throws {
        let thisFile = URL(fileURLWithPath: #filePath)
        // Tests/TalkRemindCoreTests/NoTextAttributeLintTests.swift -> repo root is 2 levels up.
        let repoRoot = thisFile.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sourcesRoot = repoRoot.appendingPathComponent("Sources")

        guard let enumerator = FileManager.default.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil) else {
            return XCTFail("could not enumerate \(sourcesRoot.path)")
        }

        var offendingFiles: [String] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "swift" else { continue }
            guard let contents = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            if Self.codeLines(in: contents).contains(where: { $0.contains("kAXValueAttribute") }) {
                offendingFiles.append(fileURL.lastPathComponent)
            }
        }

        XCTAssertTrue(offendingFiles.isEmpty, "kAXValueAttribute must never be read as actual code — found in: \(offendingFiles.joined(separator: ", "))")
    }

    /// Strips `//` line comments so documentation that merely *names* a
    /// forbidden API (as this very check's own doc comments do) doesn't
    /// trip the lint. Block comments aren't stripped since none of the
    /// project's source uses them — if that changes, this needs updating.
    private static func codeLines(in contents: String) -> [String] {
        contents.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            if let range = line.range(of: "//") {
                return String(line[line.startIndex..<range.lowerBound])
            }
            return String(line)
        }
    }

    func testClipboardContentsAreNeverRead() throws {
        let thisFile = URL(fileURLWithPath: #filePath)
        let repoRoot = thisFile.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sourcesRoot = repoRoot.appendingPathComponent("Sources")

        guard let enumerator = FileManager.default.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil) else {
            return XCTFail("could not enumerate \(sourcesRoot.path)")
        }

        var offendingFiles: [String] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "swift" else { continue }
            guard let contents = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            if Self.codeLines(in: contents).contains(where: { $0.contains("NSPasteboard") }) {
                offendingFiles.append(fileURL.lastPathComponent)
            }
        }

        XCTAssertTrue(offendingFiles.isEmpty, "Clipboard contents must never be read — found NSPasteboard usage in: \(offendingFiles.joined(separator: ", "))")
    }
}
