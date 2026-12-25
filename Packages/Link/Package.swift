// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Link",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "Link", targets: ["Link"])],
    dependencies: [.package(path: "../WhoopProtocol")],
    targets: [
        .target(name: "Link", dependencies: ["WhoopProtocol"]),
        .testTarget(name: "LinkTests", dependencies: ["Link"]),
    ]
)
