// swift-tools-version:6.0
// Built by scripts/build.sh, which first builds the C++ engine into
// build/engine and afterwards wraps the binary into build/Gumusay.app.

import PackageDescription

let engineFolder = Context.packageDirectory + "/../build/engine"
let engineFrameworks = [
    "Accelerate", "AudioToolbox", "AVFoundation", "Cocoa", "CoreAudio", "CoreAudioKit", "CoreMIDI",
    "DiscRecording", "IOKit", "Metal", "MetalKit", "QuartzCore", "Security", "WebKit",
]

let package = Package(
    name: "Gumusay",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Gumusay", targets: ["Gumusay"]),
    ],
    targets: [
        // Everything that needs neither a window nor the engine.
        .target(name: "GumusayCore"),
        // The C interface of the engine (engine/include).
        .systemLibrary(name: "CGumusayEngine"),
        .target(
            name: "GumusayEngine",
            dependencies: ["CGumusayEngine", "GumusayCore"],
            linkerSettings: [
                .unsafeFlags(["-L\(engineFolder)"]),
                .linkedLibrary("GumusayEngine"),
                .linkedLibrary("c++"),
            ] + engineFrameworks.map { .linkedFramework($0) }
        ),
        .executableTarget(
            name: "Gumusay",
            dependencies: ["GumusayCore", "GumusayEngine"],
            // JUCE's symbols must not get into the plug-ins that were made
            // with another copy of JUCE: they crash.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-no_exported_symbols"])]
        ),
        .testTarget(name: "GumusayCoreTests", dependencies: ["GumusayCore"], exclude: ["Earlier"]),
    ],
    swiftLanguageModes: [.v5]
)
