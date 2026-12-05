// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Edges",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Edges", path: "Sources/Edges",
            // SkyLight (private) gives instant window move/focus events and per-desktop placement.
            linkerSettings: [.unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])]
        )
    ]
)
