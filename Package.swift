// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "PrintSorter",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "PrintSorterCore", path: "Sources/PrintSorterCore"),
        .executableTarget(name: "PrintSorter", dependencies: ["PrintSorterCore"], path: "Sources/PrintSorter"),
        .testTarget(
            name: "PrintSorterTests",
            dependencies: ["PrintSorterCore"],
            path: "Tests/PrintSorterTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)
