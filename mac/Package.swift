// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StudioManager",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "StudioManagerKit", targets: ["StudioManagerKit"]),
        .executable(name: "smctl", targets: ["smctl"]),
    ],
    targets: [
        .target(name: "StudioManagerKit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "smctl",
            dependencies: ["StudioManagerKit"],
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
        .testTarget(
            name: "StudioManagerKitTests",
            dependencies: ["StudioManagerKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
