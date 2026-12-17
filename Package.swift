// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ghosts",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "ghosts", targets: ["ghosts"])],
    targets: [
        .target(name: "GhostsKit"),
        .executableTarget(name: "ghosts", dependencies: ["GhostsKit"]),
        .testTarget(name: "GhostsKitTests", dependencies: ["GhostsKit"]),
    ]
)
