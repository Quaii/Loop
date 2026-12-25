// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Analytics",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Analytics", targets: ["Analytics"])],
    dependencies: [.package(path: "../WhoopProtocol")],
    targets: [
        .target(name: "Analytics", dependencies: ["WhoopProtocol"],
                swiftSettings: [.unsafeFlags(["-O"])]),
        .testTarget(name: "AnalyticsTests", dependencies: ["Analytics", "WhoopProtocol"], resources: [.copy("Oracles")]),
    ]
)
