// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OBDCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "OBDCore", targets: ["OBDCore"]),
    ],
    targets: [
        .target(
            name: "OBDCore",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "OBDCoreTests",
            dependencies: ["OBDCore"]
        ),
    ]
)
