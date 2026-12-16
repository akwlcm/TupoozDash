// swift-tools-version: 6.0

// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import PackageDescription

let package = Package(
    name: "NinebotDash",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "NinebotDashCore",
            targets: ["NinebotDashCore"]
        ),
        .executable(
            name: "NinebotDashPreview",
            targets: ["NinebotDashPreview"]
        )
    ],
    targets: [
        .target(
            name: "NinebotDashCore",
            path: "Sources/NinebotDashCore",
            resources: [
                .copy("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "NinebotDashPreview",
            dependencies: ["NinebotDashCore"],
            path: "Sources/NinebotDashPreview",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "NinebotDashCoreTests",
            dependencies: ["NinebotDashCore"],
            path: "Tests/NinebotDashCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
