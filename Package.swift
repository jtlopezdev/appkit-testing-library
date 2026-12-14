// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AppKitTesting",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AppKitTesting", targets: ["AppKitTesting"])
    ],
    targets: [
        .target(name: "AppKitTesting"),
        .testTarget(name: "AppKitTestingTests", dependencies: ["AppKitTesting"]),
        .testTarget(name: "VerificationTests", dependencies: ["AppKitTesting"]),
    ]
)
