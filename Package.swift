// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Afterlife",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure logic: report parsing, pressure curves, settings model. No AppKit, fully unit-tested.
        .target(name: "AfterlifeCore", path: "Sources/AfterlifeCore"),
        // The menu-bar app: HID input, event synthesis, settings UI.
        .executableTarget(
            name: "Afterlife",
            dependencies: ["AfterlifeCore"],
            path: "Sources/Afterlife"
        ),
        .testTarget(
            name: "AfterlifeCoreTests",
            dependencies: ["AfterlifeCore"],
            path: "Tests/AfterlifeCoreTests"
        ),
    ]
)
