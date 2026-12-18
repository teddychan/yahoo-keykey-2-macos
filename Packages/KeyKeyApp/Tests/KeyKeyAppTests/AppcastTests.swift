import XCTest

// The appcast Sparkle reads (SUFeedURL, pinned in PackagingTests), checked the way Sparkle reads
// it: each item's versions, its download and its signature. Release CI writes a new item after
// each tag (the "appcast:" PR), so a broken item would only show when a typist's Mac checked for
// updates; until now only a release install on screen looked at it. The feed holds one item
// today, so the ordering checks are also run on two-item fixtures, where they can fail.
final class AppcastTests: XCTestCase {
    private static let sparkleNS = "http://www.andymatuschak.org/xml-namespaces/sparkle"

    private struct Item {
        let title: String
        let build: String
        let version: String
        let minimumSystem: String
        let hardware: String
        let url: String
        let length: String
        let signature: String
        let pubDate: String
    }

    private func repoRoot() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath)
        for _ in 0..<8 {
            dir = dir.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("docs/yahoo-keykey-2/appcast.xml").path) {
                return dir
            }
        }
        throw XCTSkip("docs/yahoo-keykey-2/appcast.xml not present above this package")
    }

    private func items(_ data: Data) throws -> [Item] {
        let doc = try XMLDocument(data: data, options: [])
        let root = try XCTUnwrap(doc.rootElement())
        XCTAssertEqual(root.name, "rss")
        XCTAssertEqual(root.namespace(forPrefix: "sparkle")?.stringValue, Self.sparkleNS)
        let channel = try XCTUnwrap(root.elements(forName: "channel").first)
        return try channel.elements(forName: "item").map { item in
            func child(_ name: String) throws -> String {
                try XCTUnwrap(item.elements(forName: name).first?.stringValue, name)
            }
            let enclosure = try XCTUnwrap(item.elements(forName: "enclosure").first, "enclosure")
            func attribute(_ name: String) throws -> String {
                try XCTUnwrap(enclosure.attribute(forName: name)?.stringValue, name)
            }
            return Item(title: try child("title"), build: try child("sparkle:version"),
                        version: try child("sparkle:shortVersionString"),
                        minimumSystem: try child("sparkle:minimumSystemVersion"),
                        hardware: try child("sparkle:hardwareRequirements"),
                        url: try attribute("url"), length: try attribute("length"),
                        signature: try attribute("sparkle:edSignature"), pubDate: try child("pubDate"))
        }
    }

    private func realItems() throws -> [Item] {
        try items(Data(contentsOf: try repoRoot().appendingPathComponent("docs/yahoo-keykey-2/appcast.xml")))
    }

    /// X.Y.Z as three numbers, or nil for anything else ("2.22", "2.22.0b1", "2..0").
    private func version(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.allSatisfy(\.isASCII) ? Int($0) : nil }
        return parts.count == 3 && numbers.count == 3 ? numbers : nil
    }

    /// What is wrong with the items' order: each must be strictly older than the one before it,
    /// by build number and by version.
    private func orderProblems(_ items: [Item]) -> [String] {
        var problems: [String] = []
        if Set(items.map(\.build)).count != items.count { problems.append("a build number twice") }
        if Set(items.map(\.version)).count != items.count { problems.append("a version twice") }
        for (newer, older) in zip(items, items.dropFirst()) {
            guard let newBuild = Int(newer.build), let oldBuild = Int(older.build),
                  let new = version(newer.version), let old = version(older.version) else {
                problems.append("\(newer.version) or \(older.version) is not a version"); continue
            }
            if newBuild <= oldBuild || !old.lexicographicallyPrecedes(new) {
                problems.append("\(newer.version) (\(newer.build)) before \(older.version) (\(older.build))")
            }
        }
        return problems
    }

    private func infoPlistVersion() throws -> String {
        let data = try Data(contentsOf: try repoRoot().appendingPathComponent("App/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return try XCTUnwrap(plist?["CFBundleShortVersionString"] as? String)
    }

    // MARK: The real feed

    func testEveryItemNamesItsVersionsDownloadAndSignature() throws {
        let all = try realItems()
        XCTAssertFalse(all.isEmpty)
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        for item in all {
            XCTAssertEqual(item.title, item.version)
            XCTAssertNotNil(version(item.version), item.version)
            XCTAssertNotNil(Int(item.build), "sparkle:version \(item.build) is the build number")
            XCTAssertEqual(item.minimumSystem, "26.0", item.version)
            XCTAssertEqual(item.hardware, "arm64", item.version)
            XCTAssertEqual(item.url, "https://github.com/teddychan/yahoo-keykey-2-macos/releases/download/"
                           + "v\(item.version)/YahooKeyKey2-\(item.version).zip")
            XCTAssertGreaterThan(Int(item.length) ?? 0, 1_000_000, item.version)
            XCTAssertEqual(Data(base64Encoded: item.signature)?.count, 64, "an Ed25519 signature, \(item.version)")
            XCTAssertNotNil(dates.date(from: item.pubDate), item.pubDate)
        }
    }

    func testItemsAreNewestFirstWithNoVersionTwice() throws {
        XCTAssertEqual(orderProblems(try realItems()), [])
    }

    func testTheNewestItemIsAReleasedVersionNoNewerThanTheApp() throws {
        // Between a release commit and its appcast PR the app is one version ahead; never behind.
        let newest = try XCTUnwrap(try realItems().first)
        let app = try XCTUnwrap(version(try infoPlistVersion()))
        let offered = try XCTUnwrap(version(newest.version))
        XCTAssertFalse(app.lexicographicallyPrecedes(offered),
                       "appcast offers \(newest.version), newer than the app's \(app)")
        let changelog = try String(contentsOf: try repoRoot().appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
        XCTAssertTrue(changelog.contains("\n## \(newest.version)\n"), "CHANGELOG.md has no \(newest.version)")
    }

    // MARK: The order checks on two-item feeds

    private func feed(_ entries: [(version: String, build: Int)]) -> Data {
        let items = entries.map { entry in
            """
            <item><title>\(entry.version)</title><pubDate>Sun, 13 Dec 2026 03:13:25 +0000</pubDate>
            <sparkle:version>\(entry.build)</sparkle:version>
            <sparkle:shortVersionString>\(entry.version)</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
            <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
            <enclosure url="https://example.invalid/x.zip" length="1" type="application/octet-stream" sparkle:edSignature="x"/></item>
            """
        }.joined()
        return Data("""
            <?xml version="1.0" standalone="yes"?>
            <rss xmlns:sparkle="\(Self.sparkleNS)" version="2.0"><channel><title>x</title>\(items)</channel></rss>
            """.utf8)
    }

    func testTheOrderCheckPassesNewestFirstAndCatchesEveryOtherOrder() throws {
        XCTAssertEqual(orderProblems(try items(feed([("2.22.0", 325), ("2.21.0", 300)]))), [])
        XCTAssertEqual(orderProblems(try items(feed([("2.10.0", 325), ("2.9.0", 300)]))), [],
                       "versions compare as numbers, not text")
        XCTAssertFalse(orderProblems(try items(feed([("2.21.0", 300), ("2.22.0", 325)]))).isEmpty, "reversed")
        XCTAssertFalse(orderProblems(try items(feed([("2.22.0", 300), ("2.21.0", 325)]))).isEmpty,
                       "build numbers disagree with versions")
        XCTAssertFalse(orderProblems(try items(feed([("2.22.0", 325), ("2.22.0", 300)]))).isEmpty, "a version twice")
        XCTAssertFalse(orderProblems(try items(feed([("2.22.0", 325), ("2.21.0", 325)]))).isEmpty, "a build twice")
        XCTAssertFalse(orderProblems(try items(feed([("2.22", 325), ("2.21.0", 300)]))).isEmpty, "not X.Y.Z")
    }

    func testOnlyThreeNumberVersionsAreVersions() {
        XCTAssertEqual(version("2.22.0"), [2, 22, 0])
        for bad in ["2.22", "2.22.0.1", "2.22.0b1", "2..0", "v2.22.0", ""] {
            XCTAssertNil(version(bad), bad)
        }
    }
}
