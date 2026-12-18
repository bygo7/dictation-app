// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DictationApp",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DictationCore",
            targets: ["DictationCore"]
        ),
        .executable(
            name: "DictationApp",
            targets: ["DictationApp"]
        )
    ],
    targets: [
        .target(
            name: "DictationCore",
            path: "Sources/DictationCore",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "DictationApp",
            dependencies: ["DictationCore"],
            path: "Sources/DictationApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "DictationCoreTests",
            dependencies: ["DictationCore"],
            path: "Tests/DictationCoreTests"
        )
    ]
)
