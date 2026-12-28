// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HTVCore",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(
            name: "HTVCore",
            targets: ["HTVCore"]
        ),
        .library(
            name: "HTVAppleShared",
            targets: ["HTVAppleShared"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/omaralbeik/M3UKit.git", from: "0.8.1"),
        .package(url: "https://github.com/onevcat/Kingfisher.git", from: "8.16.0"),
    ],
    targets: [
        .target(
            name: "HTVCore",
            dependencies: [
                .product(name: "M3UKit", package: "M3UKit"),
            ],
            path: "Sources/HTVCore",
            resources: [
                .process("Resources"),
            ]
        ),
        .target(
            name: "HTVAppleShared",
            dependencies: [
                "HTVCore",
                .product(name: "Kingfisher", package: "Kingfisher"),
            ],
            path: "Sources/HTVAppleApp",
            resources: [
                .process("Resources"),
            ]
        ),
        .testTarget(
            name: "HTVCoreTests",
            dependencies: ["HTVCore", "HTVAppleShared"],
            path: "Tests/HTVCoreTests"
        ),
    ]
)
