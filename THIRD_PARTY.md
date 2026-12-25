# Third-party software

Apart from the files in the next section, the build downloads the sources. The app contains the compiled code and, in `Contents/Resources/Licenses.txt`, all license texts. Projects that ideas came from are in [docs/REFERENCES.md](docs/REFERENCES.md).

## Copied code

| Project | License | Used for |
| --- | --- | --- |
| [Majik's Music Studio](https://github.com/Majiks-Studio/majiks-music-studio) (commit 5efc421), © 2026 Magic Unicorn Unconventional Technology & Stuff Inc. | [Apache-2.0](LICENSES/majiks-music-studio.txt) | Snapping and trimming in `app/Sources/GumusayCore/TimelineMath.swift`, with changes |
| [Basic Pitch](https://github.com/spotify/basic-pitch) (commit fa5997a), Copyright 2022 Spotify AB | [Apache-2.0](LICENSES/basic-pitch.txt) | Finding notes in `app/Sources/GumusayCore/NoteFinder.swift`, written anew in Swift |
| [mlx-ace-step-swift](https://github.com/xocialize/mlx-ace-step-swift) (commit fc9e4be), © 2026 Dustin Nielson (xocialize) | [MIT](LICENSES/mlx-ace-step-swift.txt) | The layers of ACE-Step in `ai/Sources/ACEStep`, with changes |
| [ACE-Step 1.5](https://github.com/ace-step/ACE-Step-1.5) (commit 2e59c9d), © 2026 ACEStep | [MIT](LICENSES/ace-step.txt) | How the model is asked for a part, in `ai/Sources/ACEStep/Accompaniment.swift`, written anew in Swift |
| [Whisper](https://github.com/openai/whisper), © 2022 OpenAI, and [mlx-whisper](https://github.com/ml-explore/mlx-examples/tree/main/whisper), © 2023 Apple Inc. | [MIT](LICENSES/whisper.txt) | Writing down what is sung, in `ai/Sources/ACEStep/Whisper.swift` and `WhisperWords.swift`, written anew in Swift |
| [DAWproject](https://github.com/bitwig/dawproject), © 2020 Bitwig | [MIT](LICENSES/dawproject.txt) | The example of the format, in the test `app/Tests/GumusayCoreTests/DAWProjectTests.swift` |

## Recordings that networks were trained with

The numbers in `app/Sources/GumusayCore/HeardBeatModel.swift` were made for Gümüşay and have its license. The recordings are not part of the app or of this repository.

| Recordings | License | Used for |
| --- | --- | --- |
| [Amateur Vocal Percussion Dataset](https://zenodo.org/records/5036529), Alejandro Delgado and others | CC BY 4.0 | Hearing which drum somebody means |
| [Groove MIDI Dataset](https://magenta.tensorflow.org/datasets/groove), Google LLC | CC BY 4.0 | The same, 35 of its recordings |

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
| [Signalsmith Stretch](https://github.com/Signalsmith-Audio/signalsmith-stretch) and [Linear](https://github.com/Signalsmith-Audio/linear), © Geraint Luff / Signalsmith Audio Ltd.: other speeds and pitches for clips | MIT |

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

## Sheet music

[scripts/fetch-engraver.sh](scripts/fetch-engraver.sh) fixes the version and the checksum. It runs in a web view of its own, as the file `Contents/Resources/Score/verovio.js`, which you can replace by another build of it.

| Project | License | Used for |
| --- | --- | --- |
| [Verovio](https://github.com/rism-digital/verovio) 6.5.0, © RISM Digital Center and others | [LGPL-3.0](LICENSES/verovio.txt) | Drawing notes on staves |

Verovio brings along Brotli, HarfBuzz, JSON for Modern C++, Tuning Library and WOFF2 (MIT), Midifile (BSD-2-Clause), pugixml (MIT) and the fonts Leipzig, Bravura and Tinos (OFL-1.1). Its license file holds their texts too.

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
| Basic Pitch | Spotify | [spotify/basic-pitch](https://github.com/spotify/basic-pitch) | Apache-2.0 |
| ACE-Step 1.5 base | ACE Studio, StepFun | [ACE-Music/acestep-v15-base](https://huggingface.co/ACE-Music/acestep-v15-base) | MIT |
| ACE-Step 1.5 VAE, which turns sound into what the model reads and back | ACE Studio, StepFun; converted by xocialize | [mlx-community/ACE-Step-1.5-vae-fp32](https://huggingface.co/mlx-community/ACE-Step-1.5-vae-fp32) | MIT |
| Qwen3-Embedding-0.6B, which reads the description | Qwen; converted by xocialize | [mlx-community/ACE-Step-1.5-text-encoder-bf16](https://huggingface.co/mlx-community/ACE-Step-1.5-text-encoder-bf16) | Apache-2.0 |
| Whisper large-v3-turbo, which writes down lyrics | OpenAI; converted by mlx-community | [mlx-community/whisper-large-v3-turbo](https://huggingface.co/mlx-community/whisper-large-v3-turbo), [openai/whisper-large-v3-turbo](https://huggingface.co/openai/whisper-large-v3-turbo) | MIT |
| Qwen3-4B with 4 bits per weight, the assistant | Qwen; converted by mlx-community | [mlx-community/Qwen3-4B-4bit](https://huggingface.co/mlx-community/Qwen3-4B-4bit) | Apache-2.0 |

For Demucs, the [author's statement](https://github.com/adefossez/demucs#license) counts here. The page with the converted weights labels them MIT, like the code.
