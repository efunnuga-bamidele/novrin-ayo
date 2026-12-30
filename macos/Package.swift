// swift-tools-version: 6.0
import PackageDescription

// Fast also in a debug build: the tests look at many millions of positions
let quick: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]
let package = Package(
    name: "novrin-ayo",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        .target(name: "AyoCore", swiftSettings: quick),
        .executableTarget(name: "NovrinAyo", dependencies: [
            "AyoCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ], swiftSettings: quick),
        // Matches between levels and making puzzles. Not part of the app
        .executableTarget(name: "AyoLab", dependencies: ["AyoCore", "PlainAyo"], swiftSettings: quick),
        // The rules a second time, to check the first. Not part of the app
        .target(name: "PlainAyo", swiftSettings: quick),
        .testTarget(name: "AyoCoreTests", dependencies: ["AyoCore", "PlainAyo"], swiftSettings: quick),
        .testTarget(name: "NovrinAyoTests", dependencies: ["NovrinAyo", "AyoCore"]),
    ],
    swiftLanguageModes: [.v6]
)
