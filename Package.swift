// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DuetPanel",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Vendored sindresorhus/KeyboardShortcuts 2.4.0 with a codesign-friendly resource lookup (see Vendor/KeyboardShortcuts/PATCH.md).
        .package(path: "Vendor/KeyboardShortcuts"),
    ],
    targets: [
        .executableTarget(
            name: "DuetPanel",
            dependencies: ["KeyboardShortcuts"],
            path: "Sources/DuetPanel"
        ),
    ]
)
