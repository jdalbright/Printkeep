// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "Printkeep",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "PrintkeepCore", path: "Sources/PrintkeepCore"),
        .executableTarget(name: "Printkeep", dependencies: ["PrintkeepCore"], path: "Sources/Printkeep"),
        .testTarget(
            name: "PrintkeepTests",
            dependencies: ["PrintkeepCore"],
            path: "Tests/PrintkeepTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
