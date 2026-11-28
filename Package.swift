// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InGameTranslate",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "InGameTranslateCore",
            targets: ["InGameTranslateCore"]
        ),
        .executable(
            name: "InGameTranslate",
            targets: ["InGameTranslate"]
        )
    ],
    targets: [
        .target(
            name: "InGameTranslateCore",
            path: "Sources/InGameTranslateCore",
            resources: [
                .copy("Resources/latin_lid_model.bin")
            ]
        ),
        .executableTarget(
            name: "InGameTranslate",
            dependencies: ["InGameTranslateCore"],
            path: "Sources/InGameTranslate",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
                .linkedFramework("Translation"),
                .linkedFramework("NaturalLanguage"),
                .linkedFramework("CoreImage"),
                .linkedFramework("AppKit")
            ]
        ),
        .testTarget(
            name: "InGameTranslateCoreTests",
            dependencies: ["InGameTranslateCore"],
            path: "Tests/InGameTranslateCoreTests"
        ),
        .executableTarget(
            name: "LIDBenchmark",
            dependencies: ["InGameTranslateCore"],
            path: "Tools/LIDBenchmark",
            linkerSettings: [
                .linkedFramework("NaturalLanguage")
            ]
        )
    ]
)
