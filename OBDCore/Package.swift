// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OBDCore",
    // watchOS for the watch app, which uses only the messages it exchanges with the phone.
    platforms: [.iOS(.v17), .macOS(.v13), .watchOS(.v10)],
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
