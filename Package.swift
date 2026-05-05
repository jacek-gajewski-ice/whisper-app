// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WhisperDictate",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "WhisperDictate", targets: ["WhisperDictate"])
    ],
    targets: [
        .executableTarget(
            name: "WhisperDictate",
            path: "Sources/WhisperDictate"
        )
    ]
)
