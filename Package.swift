// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Auphen",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AuphenCore", targets: ["AuphenCore"]),
        .executable(name: "AuphenApp", targets: ["AuphenApp"])
    ],
    targets: [
        .target(
            name: "AuphenCore",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "AuphenApp",
            dependencies: ["AuphenCore"],
            exclude: ["AuphenAppvok.swift"]
        ),
        .testTarget(
            name: "AuphenCoreTests",
            dependencies: ["AuphenCore"]
        )
    ]
)
