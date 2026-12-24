// swift-tools-version:6.3
// The AI service: a program of its own that the app starts for each job.
// Built by scripts/build-ai.sh; xcodebuild is needed for the Metal shaders
// of MLX. Package.resolved fixes the versions of everything it uses.

import PackageDescription

let package = Package(
    name: "GumusayAI",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ssmall256/demucs-mlx-swift", exact: "0.1.0"),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.32.3"),
    ],
    targets: [
        // ACE-Step 1.5, which writes parts for a song.
        .target(
            name: "ACEStep",
            dependencies: ["MLX", "MLXFast", "MLXNN", "MLXRandom"].map { .product(name: $0, package: "mlx-swift") },
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "gumusay-ai",
            dependencies: [
                "ACEStep",
                .product(name: "DemucsMLX", package: "demucs-mlx-swift"),
                .product(name: "DemucsAudio", package: "demucs-mlx-swift"),
            ]
        ),
    ]
)
