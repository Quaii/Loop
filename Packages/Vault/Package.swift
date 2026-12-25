// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vault",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Vault", targets: ["Vault"])],
    dependencies: [.package(path: "../WhoopProtocol"), .package(path: "../Analytics")],
    targets: [
        .target(name: "Vault", dependencies: ["WhoopProtocol", "Analytics"],
                swiftSettings: [.unsafeFlags(["-O"])]),
        .executableTarget(name: "vault-bench", dependencies: ["Vault"]),
        .testTarget(name: "VaultTests", dependencies: ["Vault"]),
    ]
)
