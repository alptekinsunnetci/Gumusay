# Third-party software

Apart from the files in the next section, the build downloads the sources. The app contains the compiled code and, in `Contents/Resources/Licenses.txt`, all license texts. Projects that ideas came from are in [docs/REFERENCES.md](docs/REFERENCES.md).

## Copied code

| Project | License | Used for |
| --- | --- | --- |
| [Majik's Music Studio](https://github.com/Majiks-Studio/majiks-music-studio) (commit 5efc421), © 2026 Magic Unicorn Unconventional Technology & Stuff Inc. | [Apache-2.0](LICENSES/majiks-music-studio.txt) | Snapping and trimming in `app/Sources/GumusayCore/TimelineMath.swift`, with changes |
| [Basic Pitch](https://github.com/spotify/basic-pitch) (commit fa5997a), Copyright 2022 Spotify AB | [Apache-2.0](LICENSES/basic-pitch.txt) | Finding notes in `app/Sources/GumusayCore/NoteFinder.swift`, written anew in Swift |

## Audio engine

The versions are fixed in [engine/CMakeLists.txt](engine/CMakeLists.txt).

| Project | License | Used for |
| --- | --- | --- |
| [Tracktion Engine](https://github.com/Tracktion/tracktion_engine) 3.5 (commit f222a3b), © Tracktion Software Corporation | GPL-3.0-or-later | Timeline, playback, mixing, plug-in hosting |
| [JUCE](https://github.com/juce-framework/JUCE) 9.0.8 (commit f01dd34), © Raw Material Software Limited | AGPL-3.0 | Audio devices, file formats, Audio Units, VST3 plug-ins, plug-in windows |

Tracktion Engine brings along:

| Project | License |
| --- | --- |
| [CHOC](https://github.com/Tracktion/choc) | ISC |
| [crill](https://github.com/crill-dev/crill) | BSL-1.0 |
| [expected](https://github.com/TartanLlama/expected) | CC0-1.0 |
| [libsamplerate](https://github.com/libsndfile/libsamplerate) | BSD-2-Clause |
| [magic_enum](https://github.com/Neargye/magic_enum) | MIT |
| [MPMCQueue](https://github.com/rigtorp/MPMCQueue) | MIT |
| [rpmalloc](https://github.com/mjansson/rpmalloc) | Public domain or MIT |
| [concurrentqueue](https://github.com/cameron314/concurrentqueue) | BSD-2-Clause or BSL-1.0 |
| [farbot](https://github.com/hogliux/farbot) | MIT |

JUCE brings along:

| Project | License |
| --- | --- |
| [VST3 SDK](https://github.com/steinbergmedia/vst3sdk), © Steinberg Media Technologies GmbH | MIT |
| zlib | Zlib |
| HarfBuzz | MIT-Modern-Variant |
| SheenBidi | Apache-2.0 |
| LunaSVG, PlutoVG | MIT |
| libpng | libpng-2.0 |
| jpeglib (this software is based in part on the work of the Independent JPEG Group) | IJG |
| libwebp | BSD-3-Clause |
| FLAC, libogg, libvorbis, Opus, opusfile, libopusenc | BSD-3-Clause |

JUCE's full list with versions is its [software bill of materials](https://github.com/juce-framework/JUCE/blob/f01dd340875e9858201327f703ea0ecea26a1623/JUCE.spdx.json).

## AI service

The versions are fixed in [ai/Package.resolved](ai/Package.resolved).

| Project | License | Used for |
| --- | --- | --- |
| [demucs-mlx-swift](https://github.com/ssmall256/demucs-mlx-swift) 0.1.0, © ssmall256; adapted from [Demucs](https://github.com/adefossez/demucs), © Meta Platforms | MIT | Stem separation |
| [MLX Swift](https://github.com/ml-explore/mlx-swift) 0.32.3 with MLX and MLX C, © Apple | MIT | Running models on the graphics processor |
| [Swift Numerics](https://github.com/apple/swift-numerics) 1.1.1, © Apple | Apache-2.0 with runtime library exception | |

MLX brings along:

| Project | License |
| --- | --- |
| [{fmt}](https://github.com/fmtlib/fmt) | MIT |
| [JSON for Modern C++](https://github.com/nlohmann/json) | MIT |
| metal-cpp | Apache-2.0 |
| PocketFFT | BSD-3-Clause |

## Models

Model weights are **not** part of the app or this repository. The user downloads them after seeing this information.

| Model | Author | Source | License of the weights |
| --- | --- | --- | --- |
| htdemucs, htdemucs_ft | Alexandre Défossez, Meta AI; converted by ssmall256 | [ssmall256/demucs-mlx](https://huggingface.co/ssmall256/demucs-mlx) | Not clear: some of the training data was for research only |
| htdemucs_6s | as above | as above | Not clear: probably CC BY-NC, so no commercial use |

The [author's statement](https://github.com/adefossez/demucs#license) counts here. The page with the converted weights labels them MIT, like the code.
