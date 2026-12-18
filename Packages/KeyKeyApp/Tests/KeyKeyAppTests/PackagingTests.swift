import XCTest

// What the shipped bundle says about itself, checked from the files the two builds read: the
// release Info.plist and .lproj strings, tools/build-debug.sh's Debug identity, the version
// pins and the CHANGELOG. A wrong id here never shows in a unit test of the code: macOS simply
// never lists the input source (v2.0.0), or the Debug and release builds collide. Each check
// used to need an installed build and the Input Sources pane.
final class PackagingTests: XCTestCase {
    private static let releaseID = "com.dragonapp.inputmethod.yahoo-keykey"
    private static let modes = ["Cangjie", "Simplex", "Zhuyin", "Pinyin"]

    private func repoRoot() throws -> URL {
        var dir = URL(fileURLWithPath: #filePath)
        for _ in 0..<8 {
            dir = dir.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("App/Info.plist").path) {
                return dir
            }
        }
        throw XCTSkip("App/Info.plist not present above this package")
    }

    private func text(_ rel: String) throws -> String {
        try String(contentsOf: try repoRoot().appendingPathComponent(rel), encoding: .utf8)
    }

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: try repoRoot().appendingPathComponent("App/Info.plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /// The one value `NAME="value"` (or `let NAME = "value"`) assigns in a source file.
    private func assigned(_ name: String, in rel: String) throws -> String {
        let pattern = "\(name)\\s*=\\s*\"([^\"]+)\""
        let source = try text(rel)
        let regex = try NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        let match = try XCTUnwrap(regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                                  "\(name) in \(rel)")
        return String(source[Range(match.range(at: 1), in: source)!])
    }

    // MARK: The release identity

    func testTheBundleIDKeepsItsInputMethodComponentEverywhereItIsNamed() throws {
        let plist = try infoPlist()
        // AGENTS.md: without a dot-separated `inputmethod` component macOS never registers the
        // bundle as an input source, and nothing says so.
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, Self.releaseID)
        XCTAssertTrue(Self.releaseID.split(separator: ".").contains("inputmethod"))
        XCTAssertEqual(plist["TISInputSourceID"] as? String, Self.releaseID)
        XCTAssertEqual(plist["InputMethodConnectionName"] as? String, Self.releaseID + "_Connection")
        XCTAssertEqual(plist["InputMethodServerControllerClass"] as? String, "InputController")
        XCTAssertEqual(plist["LSUIElement"] as? Bool, true)
        // The other copies AGENTS.md lists, which must change together.
        XCTAssertEqual(try assigned("RELEASE_BUNDLE_ID", in: "tools/build-debug.sh"), Self.releaseID)
        XCTAssertEqual(try assigned("releaseBundleID", in: "App/AppMenuController.swift"), Self.releaseID)
        XCTAssertTrue(try text("App/SettingsModel.swift").contains("?? \"\(Self.releaseID)\""))
    }

    func testTheFourModesAreListedInOrderAndNamedInEveryLanguage() throws {
        let dict = try XCTUnwrap(try infoPlist()["ComponentInputModeDict"] as? [String: Any])
        let ids = Self.modes.map { "\(Self.releaseID).\($0)" }
        XCTAssertEqual(dict["tsVisibleInputModeOrderedArrayKey"] as? [String], ids)
        let modes = try XCTUnwrap(dict["tsInputModeListKey"] as? [String: [String: Any]])
        XCTAssertEqual(Set(modes.keys), Set(ids))
        for id in ids {
            XCTAssertEqual(modes[id]?["TISIntendedLanguage"] as? String, "zh-Hant", id)
            XCTAssertEqual(modes[id]?["tsInputModeIsVisibleKey"] as? Bool, true, id)
        }

        // The mode names stay Chinese in every language (CHANGELOG 2.18.0): they are what Input
        // Sources and the menu bar show. Simplified Chinese writes 倉頡 as 仓颉.
        let traditional = ["倉頡", "速成", "注音", "拼音"]
        let simplified = ["仓颉", "速成", "注音", "拼音"]
        let appDir = try repoRoot().appendingPathComponent("App")
        let lprojs = try FileManager.default.contentsOfDirectory(atPath: appDir.path)
            .filter { $0.hasSuffix(".lproj") }
        XCTAssertGreaterThanOrEqual(lprojs.count, 8)
        for lproj in lprojs {
            let url = appDir.appendingPathComponent(lproj).appendingPathComponent("InfoPlist.strings")
            let strings = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String], "\(lproj) parses")
            for (id, name) in zip(ids, lproj == "zh-Hans.lproj" ? simplified : traditional) {
                XCTAssertEqual(strings[id], name, "\(lproj) \(id)")
            }
            XCTAssertEqual(strings["CFBundleName"], "Yahoo! KeyKey 2", lproj)
            XCTAssertEqual(strings["CFBundleDisplayName"], "Yahoo! KeyKey 2", lproj)
        }
    }

    // MARK: Versions

    func testTheVersionIsTheNewestChangelogEntryAndTheBuildIsANumber() throws {
        let plist = try infoPlist()
        let version = try XCTUnwrap(plist["CFBundleShortVersionString"] as? String)
        XCTAssertNotNil(version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression), version)
        let build = try XCTUnwrap(plist["CFBundleVersion"] as? String)
        XCTAssertNotNil(Int(build), build)
        let newest = try text("CHANGELOG.md").split(separator: "\n")
            .first { $0.hasPrefix("## ") }.map { String($0.dropFirst(3)) }
        XCTAssertEqual(newest, version, "CHANGELOG.md's newest heading and Info.plist disagree")
        XCTAssertEqual(plist["LSMinimumSystemVersion"] as? String, "26.0")
    }

    func testDragonKitAndSparklePinsAgreeAcrossBothBuilds() throws {
        // tools/build-debug.sh refuses to build while they differ; this says so before a build.
        let tag = try assigned("DRAGONKIT_TAG", in: "tools/build-app.sh")
        XCTAssertTrue(tag.hasPrefix("v"), tag)
        let kit = String(tag.dropFirst())
        for manifest in ["Package.swift", "Packages/KeyKeyApp/Package.swift"] {
            XCTAssertTrue(try text(manifest).contains("dragon-kit\", exact: \"\(kit)\""), "\(manifest) pins \(kit)")
        }
        let sparkle = try assigned("SPARKLE_VERSION", in: "tools/fetch-sparkle.sh")
        XCTAssertTrue(try text("Package.swift").contains("Sparkle\", exact: \"\(sparkle)\""), "Sparkle \(sparkle)")
    }

    // MARK: Updates

    func testTheReleaseFeedIsThisReposAppcastAndScheduledChecksAreOn() throws {
        let plist = try infoPlist()
        XCTAssertEqual(plist["SUFeedURL"] as? String,
                       "https://raw.githubusercontent.com/teddychan/yahoo-keykey-2-macos/main/docs/yahoo-keykey-2/appcast.xml")
        XCTAssertEqual(plist["SUEnableAutomaticChecks"] as? Bool, true)
        let key = try XCTUnwrap(plist["SUPublicEDKey"] as? String)
        XCTAssertEqual(Data(base64Encoded: key)?.count, 32, "an Ed25519 public key")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: try repoRoot().appendingPathComponent("docs/yahoo-keykey-2/appcast.xml").path))
    }

    // MARK: The Debug identity tools/build-debug.sh stamps

    func testTheDebugBuildIsASeparateInputMethodThatSaysDebug() throws {
        XCTAssertEqual(try assigned("DEBUG_BUNDLE_ID", in: "tools/build-debug.sh"), "${RELEASE_BUNDLE_ID}.debug")
        XCTAssertEqual(try assigned("APP_BUNDLE_NAME", in: "tools/build-debug.sh"), "Yahoo KeyKey 2 Debug")
        let script = try text("tools/build-debug.sh")
        // Every release id becomes the .debug id, in the plist and in each .lproj.
        XCTAssertTrue(script.contains(#"sed -i '' "s|${RELEASE_BUNDLE_ID}|${DEBUG_BUNDLE_ID}|g" "$PLIST""#))
        XCTAssertTrue(script.contains(#"sed -i '' "s|${RELEASE_BUNDLE_ID}|${DEBUG_BUNDLE_ID}|g" "$sf""#))
        // The names gain " Debug", the mode names " (Debug)", the channel says Debug.
        XCTAssertTrue(script.contains(#"Set :$key $NAME Debug"#))
        XCTAssertTrue(script.contains(#"\1 (Debug)\2|"#))
        XCTAssertTrue(script.contains("DragonBuildChannel string Debug"))
        // No updater: scheduled checks off and the production feed removed.
        XCTAssertTrue(script.contains("plutil -replace SUEnableAutomaticChecks -bool false"))
        XCTAssertTrue(script.contains("Delete :SUFeedURL"))
        // Signed with the shared ClipMenu Dev certificate, never ad hoc (AGENTS.md).
        XCTAssertTrue(script.contains("ClipMenu Dev"))
        XCTAssertTrue(script.contains(#"codesign --force -s "$SIGN_SHA1" "$APP""#))
        XCTAssertFalse(script.contains("-s -"), "ad-hoc signing")
    }
}
