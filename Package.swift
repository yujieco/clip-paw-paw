// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ClipPawPaw",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "ClipPawPaw",
            path: "Sources/ClipPawPaw",
            resources: [.process("Resources")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Carbon"),
                .linkedFramework("Vision"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CryptoKit")
            ]
        )
    ]
)
