// swift-tools-version: 6.2

import PackageDescription

let sharedSwiftSettings: [SwiftSetting] = [
    .defaultIsolation(MainActor.self),
]

let package = Package(
    name: "PadrawKit",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .library(
            name: "PadrawKit",
            targets: [
                "PadrawModels",
                "PadrawDiagnostics",
                "PadrawDesign",
                "ImageStudio",
                "ContinuityBridge",
                "SystemIO",
                "LaunchWheelUI",
                "StageUI",
                "SettingsUI",
                "PadrawSession",
            ]
        ),
        .library(name: "PadrawModels", targets: ["PadrawModels"]),
        .library(name: "PadrawDiagnostics", targets: ["PadrawDiagnostics"]),
        .library(name: "PadrawDesign", targets: ["PadrawDesign"]),
        .library(name: "ImageStudio", targets: ["ImageStudio"]),
        .library(name: "ContinuityBridge", targets: ["ContinuityBridge"]),
        .library(name: "SystemIO", targets: ["SystemIO"]),
        .library(name: "LaunchWheelUI", targets: ["LaunchWheelUI"]),
        .library(name: "StageUI", targets: ["StageUI"]),
        .library(name: "SettingsUI", targets: ["SettingsUI"]),
        .library(name: "PadrawSession", targets: ["PadrawSession"]),
    ],
    targets: [
        // Layer 0: Frozen domain value types & unified diagnostics (zero dependencies)
        .target(
            name: "PadrawModels",
            dependencies: [],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "PadrawDiagnostics",
            dependencies: [],
            swiftSettings: sharedSwiftSettings
        ),

        // Layer 0.5: Shared UI motion, haptics, and surface design tokens (SwiftUI/AppKit only)
        .target(
            name: "PadrawDesign",
            dependencies: [],
            swiftSettings: sharedSwiftSettings
        ),

        // Layer 1: Independent deep modules (STRICTLY zero peer edges)
        .target(
            name: "ImageStudio",
            dependencies: ["PadrawModels"],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "ContinuityBridge",
            dependencies: ["PadrawModels", "PadrawDiagnostics"],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "SystemIO",
            dependencies: ["PadrawModels", "PadrawDiagnostics"],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "LaunchWheelUI",
            dependencies: ["PadrawModels", "PadrawDesign", "PadrawDiagnostics"],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "StageUI",
            dependencies: ["PadrawModels", "PadrawDesign", "PadrawDiagnostics"],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "SettingsUI",
            dependencies: ["PadrawModels", "PadrawDesign"],
            swiftSettings: sharedSwiftSettings
        ),

        // Layer 2: Top-level session orchestrator
        .target(
            name: "PadrawSession",
            dependencies: [
                "PadrawModels",
                "PadrawDiagnostics",
                "ImageStudio",
                "ContinuityBridge",
                "SystemIO",
                "LaunchWheelUI",
                "StageUI",
            ],
            swiftSettings: sharedSwiftSettings
        ),

        // Internal test-only support target (not exported in products; never linked into Padraw.app)
        .target(
            name: "PadrawTestSupport",
            dependencies: [
                "PadrawModels",
                "ContinuityBridge",
                "SystemIO",
                "LaunchWheelUI",
                "StageUI",
            ],
            path: "Tests/PadrawTestSupport",
            swiftSettings: sharedSwiftSettings
        ),

        // Test targets (Swift Testing)
        .testTarget(
            name: "PadrawModelsTests",
            dependencies: ["PadrawModels"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "PadrawDesignTests",
            dependencies: ["PadrawDesign"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "ImageStudioTests",
            dependencies: ["ImageStudio", "PadrawModels"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "ContinuityBridgeTests",
            dependencies: ["ContinuityBridge", "PadrawModels", "PadrawTestSupport"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "SystemIOTests",
            dependencies: ["SystemIO", "PadrawModels", "PadrawTestSupport"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "LaunchWheelUITests",
            dependencies: ["LaunchWheelUI", "PadrawModels", "PadrawDesign", "PadrawTestSupport"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "StageUITests",
            dependencies: ["StageUI", "PadrawModels", "PadrawDesign", "PadrawTestSupport"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "SettingsUITests",
            dependencies: ["SettingsUI", "PadrawModels", "PadrawDesign"],
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "PadrawSessionTests",
            dependencies: [
                "PadrawSession",
                "PadrawModels",
                "ImageStudio",
                "ContinuityBridge",
                "SystemIO",
                "LaunchWheelUI",
                "StageUI",
                "PadrawTestSupport",
            ],
            swiftSettings: sharedSwiftSettings
        ),
    ]
)
