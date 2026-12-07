// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Printkeep",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        .target(name: "PrintkeepCore", path: "Sources/PrintkeepCore"),
        .executableTarget(
            name: "Printkeep",
            dependencies: ["PrintkeepCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Printkeep"
        ),
        .testTarget(
            name: "PrintkeepTests",
            dependencies: ["PrintkeepCore"],
            path: "Tests/PrintkeepTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
