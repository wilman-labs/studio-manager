// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StudioManager",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "StudioManagerKit", targets: ["StudioManagerKit"]),
        .executable(name: "smctl", targets: ["smctl"]),
        .executable(name: "smcp", targets: ["smcp"]),
        .executable(name: "StudioManagerApp", targets: ["StudioManagerApp"]),
    ],
    targets: [
        .target(name: "StudioManagerKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "smctl",
            dependencies: ["StudioManagerKit"],
            // Consumed by the linker below, not copied in as a resource.
            exclude: ["Info.plist"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            // EventKit access is gated by TCC, which needs a usage string in
            // an Info.plist. A plain SPM executable has no bundle, so the
            // plist is welded into the binary's __TEXT section instead.
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/smctl/Info.plist",
                ])
            ]
        ),
        .executableTarget(
            name: "smcp",
            dependencies: ["StudioManagerKit"],
            exclude: ["Info.plist"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/smcp/Info.plist",
                ])
            ]
        ),
        .target(
            name: "StudioManagerUI",
            dependencies: ["StudioManagerKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "layoutcheck",
            dependencies: ["StudioManagerUI"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "StudioManagerApp",
            dependencies: ["StudioManagerKit", "StudioManagerUI"],
            exclude: ["Info.plist"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "StudioManagerKitTests",
            dependencies: ["StudioManagerKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
