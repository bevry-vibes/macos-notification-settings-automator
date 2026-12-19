// swift-tools-version: 6.4
import PackageDescription

let package = Package(
	name: "NotificationSettingsHelper",
	platforms: [.macOS(.v14)],
	products: [
		.executable(name: "NotificationSettingsHelper", targets: ["NotificationSettingsHelper"]),
	],
	dependencies: [
		.package(url: "https://github.com/bevry-vibes/macos-tcc", from: "0.2.0"),
	],
	targets: [
		.executableTarget(
			name: "NotificationSettingsHelper",
			dependencies: [
				.product(name: "MacosTCC", package: "macos-tcc"),
			],
			path: "apps/NotificationSettingsHelper",
			exclude: ["AppIcon.icns", "Info.plist", "README.md", "make-icon.swift"],
			sources: ["main.swift"],
			linkerSettings: [
				.linkedFramework("AppKit"),
				.linkedFramework("ApplicationServices"),
			]
		),
	]
)
