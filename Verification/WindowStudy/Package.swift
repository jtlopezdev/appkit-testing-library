// swift-tools-version: 6.2
// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0

import PackageDescription

let package = Package(
    name: "WindowStudy",
    platforms: [.macOS(.v15)],
    dependencies: [.package(name: "AppKitTestingLibrary", path: "../..")],
    targets: [
        .executableTarget(
            name: "HostedWindows",
            dependencies: [.product(name: "AppKitTesting", package: "AppKitTestingLibrary")],
            path: "Sources",
            swiftSettings: [.define("HOSTED")]
        )
    ]
)
