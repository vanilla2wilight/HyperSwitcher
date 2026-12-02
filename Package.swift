// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Qord",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "Qord",
            targets: ["Qord"]
        )
    ],
    targets: [
        .executableTarget(
            name: "Qord",
            path: "Sources/Qord",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        .testTarget(
            name: "QordTests",
            dependencies: ["Qord"],
            path: "Tests/QordTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
