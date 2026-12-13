// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SwiftThumbHash",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .tvOS(.v15),
        .watchOS(.v8),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "ThumbHash",
            targets: ["ThumbHash"]
        ),
    ],
    targets: [
        .target(
            name: "ThumbHash"
        ),
        .testTarget(
            name: "ThumbHashTests",
            dependencies: ["ThumbHash"]
        ),
    ]
)
