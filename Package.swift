// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mosaic",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure window-layout logic: no AppKit, no Accessibility, fully unit-tested.
        .target(name: "MosaicCore"),
        // The menu bar app: hotkeys, Accessibility, screens, login item.
        .executableTarget(name: "Mosaic", dependencies: ["MosaicCore"]),
        .testTarget(name: "MosaicCoreTests", dependencies: ["MosaicCore"]),
    ]
)
