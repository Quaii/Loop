// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Handoff",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Handoff", targets: ["Handoff"])],
    dependencies: [.package(path: "../Vault")],
    targets: [
        .target(name: "Handoff", dependencies: ["Vault"]),
        .testTarget(name: "HandoffTests", dependencies: ["Handoff"]),
    ]
)
