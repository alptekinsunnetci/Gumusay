# Third-party software

Gümüşay's audio engine is built from the projects below, at the versions fixed in [engine/CMakeLists.txt](engine/CMakeLists.txt). Nothing is copied into this repository; the build downloads the sources. The app contains the compiled code.

| Project | License | Used for |
| --- | --- | --- |
| [Tracktion Engine](https://github.com/Tracktion/tracktion_engine) 3.5 (commit f222a3b), © Tracktion Software Corporation | GPL-3.0-or-later | Timeline, playback, mixing, plug-in hosting |
| [JUCE](https://github.com/juce-framework/JUCE) 9.0.8 (commit f01dd34), © Raw Material Software Limited | AGPL-3.0 | Audio devices, file formats, Audio Units, plug-in windows |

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
| zlib | Zlib |
| HarfBuzz | MIT-Modern-Variant |
| SheenBidi | Apache-2.0 |
| LunaSVG, PlutoVG | MIT |
| libpng | libpng-2.0 |
| jpeglib (this software is based in part on the work of the Independent JPEG Group) | IJG |
| libwebp | BSD-3-Clause |
| Chromium cubic_bezier | BSD-3-Clause |
| FLAC, libogg, libvorbis, Opus, opusfile, libopusenc | BSD-3-Clause |
| AudioUnitSDK | Apache-2.0 |

JUCE's full list with versions is its [software bill of materials](https://github.com/juce-framework/JUCE/blob/f01dd340875e9858201327f703ea0ecea26a1623/JUCE.spdx.json).
