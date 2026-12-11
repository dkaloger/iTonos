// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "iTonos",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "iTonos", targets: ["iTonos"]),
        .executable(name: "itonos-cli", targets: ["itonos-cli"]),
        .library(name: "ITonosCore", targets: ["ITonosCore"]),
    ],
    targets: [
        .target(
            name: "ITonosCore",
            resources: [.copy("Resources/el.itonos")]
        ),
        .executableTarget(name: "iTonos", dependencies: ["ITonosCore"]),
        .executableTarget(name: "itonos-cli", dependencies: ["ITonosCore"]),
        .testTarget(name: "ITonosCoreTests", dependencies: ["ITonosCore"]),
    ]
)
