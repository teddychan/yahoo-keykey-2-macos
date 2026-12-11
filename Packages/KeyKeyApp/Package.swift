// swift-tools-version:6.2
import PackageDescription

// Test-only harness for the App's dependency-light, non-UI logic (Preferences, the
// InputEngine protocol conformances, and the About/What's New content builders). The files
// under Sources/KeyKeyApp are SYMLINKS to the real App/ sources (SwiftPM cannot reference a
// path outside the package root), so there is no copy to drift. The release app is still
// built by tools/build-app.sh with swiftc; this package is never part of that path.
let package = Package(
    name: "KeyKeyApp",
    platforms: [.macOS(.v26)],
    products: [.library(name: "KeyKeyApp", targets: ["KeyKeyApp"])],
    dependencies: [
        .package(path: "../KeyKeyEngine"),
        // The tag tools/build-app.sh pins (DRAGONKIT_TAG); tools/build-debug.sh checks they match.
        .package(url: "https://github.com/teddychan/dragon-kit", exact: "4.6.0"),
    ],
    targets: [
        .target(
            name: "KeyKeyApp",
            dependencies: [
                "KeyKeyEngine",
                .product(name: "DragonKit", package: "dragon-kit"),
            ],
            // Complete data-race checking, WARNINGS only under the Swift 5 language mode below
            // (see KeyKeyEngine/Package.swift). It covers the symlinked App/ sources too, which
            // is the only compile-time concurrency checking any App/ file gets. Keep it clean.
            // KEYKEY_USER_PHRASES: the Debug-only 聯想 phrase file (issue #188), on here so its tests
            // run; the root Package.swift says why it is Debug-only.
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency"),
                .define("KEYKEY_USER_PHRASES", .when(configuration: .debug)),
            ]
        ),
        .testTarget(
            name: "KeyKeyAppTests",
            dependencies: ["KeyKeyApp"],
            swiftSettings: [.define("KEYKEY_USER_PHRASES", .when(configuration: .debug))]
        ),
    ],
    swiftLanguageModes: [.v5]
)
