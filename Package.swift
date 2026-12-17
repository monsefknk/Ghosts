// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Ghosts",
    platforms: [.macOS(.v13)],
    products: [.library(name: "GhostsKit", targets: ["GhostsKit"])],
    targets: [
        .target(name: "GhostsKit"),
        .testTarget(name: "GhostsKitTests", dependencies: ["GhostsKit"]),
    ]
)
