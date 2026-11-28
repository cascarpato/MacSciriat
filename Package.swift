// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacSciriat",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MacSciriat",
            path: "Sources/MacSciriat"
        ),
        .testTarget(
            name: "MacSciriatTests",
            dependencies: ["MacSciriat"],
            path: "Tests/MacSciriatTests"
        ),
    ]
)
