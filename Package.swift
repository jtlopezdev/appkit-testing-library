// swift-tools-version: 6.2
// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import PackageDescription

let package = Package(
    name: "AppKitTestingLibrary",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "AppKitTesting", targets: ["AppKitTesting"]),
        .library(name: "AppKitTestingAssertions", targets: ["AppKitTestingAssertions"]),
    ],
    targets: [
        .target(name: "AppKitTesting"),
        .target(name: "AppKitTestingAssertions", dependencies: ["AppKitTesting"]),
        .testTarget(name: "AppKitTestingTests", dependencies: ["AppKitTesting"]),
        .testTarget(name: "VerificationTests", dependencies: ["AppKitTesting"]),
    ]
)
