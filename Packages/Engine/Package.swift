// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Engine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Engine", targets: ["Engine"])],
    dependencies: [.package(path: "../WhoopProtocol"), .package(path: "../Analytics"), .package(path: "../Vault")],
    targets: [
        .target(name: "Engine", dependencies: ["WhoopProtocol", "Analytics", "Vault"],
                swiftSettings: [.unsafeFlags(["-O"])]),
        .testTarget(name: "EngineTests", dependencies: ["Engine"]),
    ]
)
