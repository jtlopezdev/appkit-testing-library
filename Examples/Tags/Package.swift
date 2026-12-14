// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Tags",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "AppKitTesting", path: "../..")],
    targets: [
        .target(name: "Tags"),
        .testTarget(
            name: "TagsTests",
            dependencies: ["Tags", .product(name: "AppKitTesting", package: "AppKitTesting")]
        ),
    ]
)
