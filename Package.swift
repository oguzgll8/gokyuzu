// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Gokyuzu",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Gokyuzu",
            path: "Sources/Gokyuzu",
            swiftSettings: [.swiftLanguageVersion(.v5)]
        )
    ]
)
