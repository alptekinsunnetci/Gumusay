// swift-tools-version:6.0
// Built by scripts/build.sh, which wraps the binary into build/Gumusay.app.

import PackageDescription

let package = Package(
    name: "Gumusay",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Gumusay", targets: ["Gumusay"]),
    ],
    targets: [
        // Everything that works without a window: updates, later the project model.
        .target(name: "GumusayCore"),
        .executableTarget(name: "Gumusay", dependencies: ["GumusayCore"]),
        .testTarget(name: "GumusayCoreTests", dependencies: ["GumusayCore"]),
    ],
    swiftLanguageModes: [.v5]
)
