// swift-tools-version: 6.0
import PackageDescription

/// Path where Command Line Tools 26 ships swift-testing's `Testing.framework`.
/// Required at compile time so `import Testing` resolves; runtime rpaths are
/// supplied by `scripts/test.sh` (Package.swift's linkerSettings aren't picked
/// up by SwiftPM's test-helper invocation, so the wrapper is mandatory).
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"

let package = Package(
    name: "WhisperDictate",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "WhisperDictate", targets: ["WhisperDictate"])
    ],
    targets: [
        .executableTarget(
            name: "WhisperDictate",
            path: "Sources/WhisperDictate",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "WhisperDictateTests",
            dependencies: ["WhisperDictate"],
            path: "Tests/WhisperDictateTests",
            swiftSettings: [
                .unsafeFlags(["-F", cltFrameworks]),
            ]
        )
    ]
)
