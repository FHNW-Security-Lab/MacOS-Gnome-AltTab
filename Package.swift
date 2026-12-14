// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GnomeTab",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "GnomeTab", targets: ["GnomeTab"]),
        .library(name: "GnomeTabCore", targets: ["GnomeTabCore"])
    ],
    targets: [
        .target(
            name: "GnomeTabCore",
            path: "Sources/GnomeTabCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("IOKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "GnomeTab",
            dependencies: ["GnomeTabCore"],
            path: "Sources/GnomeTab",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "GnomeTabTests",
            dependencies: ["GnomeTabCore"],
            path: "Tests/GnomeTabTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
