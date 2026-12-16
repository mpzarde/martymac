// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "mzmac",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "mzmac",
            path: "Sources/mzmac"
        ),
        .testTarget(
            name: "mzmacTests",
            dependencies: ["mzmac"],
            path: "Tests/mzmacTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
