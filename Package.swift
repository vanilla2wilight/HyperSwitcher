// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HyperSwitcher",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "HyperSwitcher",
            targets: ["HyperSwitcher"]
        )
    ],
    targets: [
        .executableTarget(
            name: "HyperSwitcher",
            path: "Sources/HyperSwitcher",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        .testTarget(
            name: "HyperSwitcherTests",
            dependencies: ["HyperSwitcher"],
            path: "Tests/HyperSwitcherTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
