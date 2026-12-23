// swift-tools-version:6.3
// The AI service: a program of its own that the app starts for each job.
// Built by scripts/build-ai.sh; xcodebuild is needed for the Metal shaders
// of MLX. Package.resolved fixes the versions of everything it uses.

import PackageDescription

let package = Package(
    name: "GumusayAI",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "gumusay-ai", targets: ["gumusay-ai"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ssmall256/demucs-mlx-swift", exact: "0.1.0"),
    ],
    targets: [
        .executableTarget(
            name: "gumusay-ai",
            dependencies: [
                .product(name: "DemucsMLX", package: "demucs-mlx-swift"),
                .product(name: "DemucsAudio", package: "demucs-mlx-swift"),
            ]
        ),
    ]
)
