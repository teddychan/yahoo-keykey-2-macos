import XCTest

// The appcast Sparkle reads (SUFeedURL, pinned in PackagingTests), checked the way Sparkle reads
// it: each item's versions, its download and its signature. Release CI writes a new item after
// each tag (the "appcast:" PR), so a broken item would only show when a typist's Mac checked for
// updates; until now only a release install on screen looked at it.
final class AppcastTests: XCTestCase {
    private static let sparkleNS = "http://www.andymatuschak.org/xml-namespaces/sparkle"

    private struct Item {
        let title: String
        let build: String
        let version: String
        let minimumSystem: String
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

    private func items() throws -> [Item] {
        let url = try repoRoot().appendingPathComponent("docs/yahoo-keykey-2/appcast.xml")
        let doc = try XMLDocument(contentsOf: url, options: [])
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
                        url: try attribute("url"), length: try attribute("length"),
                        signature: try attribute("sparkle:edSignature"), pubDate: try child("pubDate"))
        }
    }

    private func numbers(_ version: String) -> [Int] {
        version.split(separator: ".").compactMap { Int($0) }
    }

    private func infoPlistVersion() throws -> String {
        let data = try Data(contentsOf: try repoRoot().appendingPathComponent("App/Info.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return try XCTUnwrap(plist?["CFBundleShortVersionString"] as? String)
    }

    func testEveryItemNamesItsVersionsDownloadAndSignature() throws {
        let all = try items()
        XCTAssertFalse(all.isEmpty)
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        for item in all {
            XCTAssertEqual(item.title, item.version)
            XCTAssertEqual(numbers(item.version).count, 3, item.version)
            XCTAssertNotNil(Int(item.build), "sparkle:version \(item.build) is the build number")
            XCTAssertEqual(item.minimumSystem, "26.0", item.version)
            XCTAssertEqual(item.url, "https://github.com/teddychan/yahoo-keykey-2-macos/releases/download/"
                           + "v\(item.version)/YahooKeyKey2-\(item.version).zip")
            XCTAssertGreaterThan(Int(item.length) ?? 0, 1_000_000, item.version)
            XCTAssertEqual(Data(base64Encoded: item.signature)?.count, 64, "an Ed25519 signature, \(item.version)")
            XCTAssertNotNil(dates.date(from: item.pubDate), item.pubDate)
        }
    }

    func testItemsAreNewestFirstWithNoVersionTwice() throws {
        let all = try items()
        let builds = all.compactMap { Int($0.build) }
        XCTAssertEqual(builds, builds.sorted(by: >))
        XCTAssertEqual(Set(builds).count, builds.count)
        XCTAssertEqual(Set(all.map(\.version)).count, all.count)
        for (newer, older) in zip(all, all.dropFirst()) {
            XCTAssertTrue(numbers(older.version).lexicographicallyPrecedes(numbers(newer.version)),
                          "\(newer.version) listed before \(older.version)")
        }
    }

    func testTheNewestItemIsAReleasedVersionNoNewerThanTheApp() throws {
        // Between a release commit and its appcast PR the app is one version ahead; never behind.
        let newest = try XCTUnwrap(try items().first)
        let app = try infoPlistVersion()
        XCTAssertFalse(numbers(app).lexicographicallyPrecedes(numbers(newest.version)),
                       "appcast offers \(newest.version), newer than the app's \(app)")
        let changelog = try String(contentsOf: try repoRoot().appendingPathComponent("CHANGELOG.md"), encoding: .utf8)
        XCTAssertTrue(changelog.contains("\n## \(newest.version)\n"), "CHANGELOG.md has no \(newest.version)")
    }
}
