import CryptoKit
import XCTest

// The app build and these tests both read the committed Resources/data.txt. It must stay the file
// tools/build-lm.sh builds from its pinned upstream revision, so hold it to the SHA-256 pinned there.
final class RealLanguageModelFileTests: XCTestCase {
    func testCommittedModelIsTheOneTheBuildScriptPins() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root = root.deletingLastPathComponent() }

        let script = try String(contentsOf: root.appendingPathComponent("tools/build-lm.sh"), encoding: .utf8)
        let prefix = "DATA_SHA256=\""
        let line = try XCTUnwrap(script.split(separator: "\n").first { $0.hasPrefix(prefix) })
        let pinned = line.dropFirst(prefix.count).dropLast()

        let data = try Data(contentsOf: root.appendingPathComponent("Resources/data.txt"))
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(actual, String(pinned))
    }
}
