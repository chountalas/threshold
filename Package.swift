// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Threshold",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .watchOS(.v9),
        .tvOS(.v16),
    ],
    products: [
        .library(name: "Threshold", targets: ["Threshold"]),
        .library(name: "ThresholdQueue", targets: ["ThresholdQueue"]),
    ],
    targets: [
        .target(name: "Threshold"),
        .target(
            name: "ThresholdQueue",
            dependencies: ["Threshold"]
        ),
        .testTarget(
            name: "ThresholdTests",
            dependencies: ["Threshold", "ThresholdQueue"]
        ),
    ]
)
