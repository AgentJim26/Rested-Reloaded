// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RestedReloaded",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "RestedReloaded", targets: ["RestedReloaded"])
    ],
    targets: [
        .executableTarget(
            name: "RestedReloaded",
            path: "Sources/RestedReloaded"
        )
    ]
)
