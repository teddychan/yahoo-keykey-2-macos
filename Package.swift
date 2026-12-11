// swift-tools-version:6.2
import PackageDescription

// The LOCAL DEBUG build of the input method: tools/build-debug.sh runs `swift build` on this
// package and assembles "Yahoo KeyKey 2 Debug.app" from the executable it produces. The release
// app is still built by tools/build-app.sh with swiftc (release.yml calls that script), and this
// package is never part of that path.
//
// SwiftPM resolves DragonKit and Sparkle here itself, so the Debug build needs no vendor/ clone,
// no Sparkle tarball and no raw swiftc, which is what lets the bot guards run it. The two pins
// below must match what the release build uses: DRAGONKIT_TAG in tools/build-app.sh and
// SPARKLE_VERSION in tools/fetch-sparkle.sh. tools/build-debug.sh refuses to build when they
// differ.
let package = Package(
    name: "YahooKeyKey2",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "YahooKeyKey2", targets: ["YahooKeyKey2"])],
    dependencies: [
        .package(path: "Packages/KeyKeyEngine"),
        .package(url: "https://github.com/teddychan/dragon-kit", exact: "4.6.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.0"),
    ],
    targets: [
        .executableTarget(
            name: "YahooKeyKey2",
            dependencies: [
                "KeyKeyEngine",
                .product(name: "DragonKit", package: "dragon-kit"),
                .product(name: "DragonKitUpdates", package: "dragon-kit"),
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "App",
            // The same file list tools/build-app.sh compiles. Everything else in App/ (Info.plist,
            // icons, entitlements, .lproj) is copied into the bundle by tools/build-debug.sh.
            exclude: [
                "Info.plist", "YahooKeyKey2.entitlements", "AppIcon.icns", "AppIcon.png",
                "YahooKeyKey.tiff", "YahooKeyKey@2x.tiff",
                "en.lproj", "es.lproj", "fr.lproj", "ja.lproj", "ko.lproj", "ru.lproj",
                "zh-Hans.lproj", "zh-Hant.lproj",
            ],
            sources: [
                "main.swift", "InputController.swift", "KeyEventPolicy.swift", "SharedResources.swift",
                "InputEngine.swift", "InputMethodModule.swift", "CandidateWindow.swift", "Preferences.swift",
                "SettingsModel.swift", "GeneralPane.swift", "AboutConfig.swift", "WhatsNewConfig.swift",
                "AppMenuController.swift", "SystemInstall.swift", "UserPhraseFile.swift",
            ],
            // My own 聯想 phrases (issue #188) is in Debug builds only until the owner has tested it
            // by hand. tools/build-app.sh passes no -D, so the release build compiles it out, and
            // checks its binary for the marker to prove it (see App/UserPhraseFile.swift).
            swiftSettings: [.define("KEYKEY_USER_PHRASES", .when(configuration: .debug))],
            linkerSettings: [
                .linkedFramework("InputMethodKit"),
                .linkedFramework("Cocoa"),
                // Sparkle.framework is embedded in Contents/Frameworks, as in the release bundle.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
