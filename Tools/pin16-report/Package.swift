// swift-tools-version:5.9
import PackageDescription

// The report tool: a command-line program that reads Pin16's recordings with the same
// code the app uses. It is a package of its own, beside OBDCore and not inside it, so
// the app's build never sees it.
let package = Package(
    name: "pin16-report",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../../OBDCore")],
    targets: [
        .executableTarget(
            name: "pin16-report",
            dependencies: [.product(name: "OBDCore", package: "OBDCore")]
        ),
    ]
)
