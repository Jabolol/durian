// swift-tools-version: 6.2

import PackageDescription

let isolated: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Durian",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Durian", targets: ["Durian"]),
        .library(name: "Menu", type: .static, targets: ["Menu"]),
    ],
    dependencies: [
        .package(url: "https://github.com/mattt/swift-toml", from: "2.3.1")
    ],
    targets: [
        .executableTarget(
            name: "Durian", dependencies: ["Settings"], swiftSettings: isolated),
        .target(
            name: "Menu", dependencies: ["Settings"], swiftSettings: isolated),
        .target(
            name: "Settings",
            dependencies: [.product(name: "TOML", package: "swift-toml")],
            swiftSettings: isolated),
    ]
)
