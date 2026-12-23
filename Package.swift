// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Visor",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "VisorKit", targets: ["VisorKit"]),
        .executable(name: "Visor", targets: ["Visor"])
    ],
    targets: [
        .target(
            name: "VisorKit",
            path: "Sources/VisorKit",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation")
            ]
        ),
        .executableTarget(
            name: "Visor",
            dependencies: ["VisorKit"],
            path: "Sources/Visor",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Network"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
