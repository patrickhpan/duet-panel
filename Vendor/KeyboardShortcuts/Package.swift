// swift-tools-version:6.1
// Vendored copy of https://github.com/sindresorhus/KeyboardShortcuts 2.4.0 (MIT, see license).
// Only change: Sources/KeyboardShortcuts/Utilities.swift looks up its localization
// bundle in Contents/Resources, so the .app can be codesigned. See PATCH.md.
import PackageDescription

let package = Package(
	name: "KeyboardShortcuts",
	defaultLocalization: "en",
	platforms: [
		.macOS(.v10_15)
	],
	products: [
		.library(name: "KeyboardShortcuts", targets: ["KeyboardShortcuts"])
	],
	targets: [
		.target(
			name: "KeyboardShortcuts",
			swiftSettings: [.swiftLanguageMode(.v5)]
		)
	]
)
