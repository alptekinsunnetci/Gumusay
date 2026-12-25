#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Joins the license texts of the software in the app (THIRD_PARTY.md) into
files for the app, as those licenses ask for.

    collect-licenses.py engine <folder with tracktion-src and juce-src> <output>
    collect-licenses.py ai <folder with the Swift packages> <output>
    collect-licenses.py copied LICENSES <output>
"""
import re
import sys
from pathlib import Path

part, sources, output = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
tracktion, juce = sources / "tracktion-src/modules", sources / "juce-src"
mlx = sources / "mlx-swift/Source/Cmlx"
audio, graphics = juce / "modules/juce_audio_formats/codecs", juce / "modules/juce_graphics"
BSD2 = """Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE."""

# Name, file, and a word the text has to contain. Source files give the
# comments at their top.
ENGINE = [
    ("Tracktion Engine", tracktion.parent / "LICENSE.md", "GPL"),
    ("JUCE", juce / "LICENSE.md", "AGPL"),
    ("VST3 SDK", juce / "modules/juce_audio_processors_headless/format_types/VST3_SDK/LICENSE.txt", "Permission is hereby granted"),
    ("CHOC", tracktion / "3rd_party/choc/LICENSE.md", "ISC"),
    ("crill", tracktion / "3rd_party/crill/LICENSE.txt", "Boost"),
    ("expected", tracktion / "3rd_party/expected/expected.hpp", "public domain"),
    ("libsamplerate", tracktion / "3rd_party/libsamplerate/samplerate.c", "Copyright"),
    ("magic_enum", tracktion / "3rd_party/magic_enum/magic_enum.hpp", "Permission is hereby granted"),
    ("MPMCQueue", tracktion / "3rd_party/rigtorp/MPMCQueue.h", "Permission is hereby granted"),
    ("rpmalloc", tracktion / "3rd_party/rpmalloc/rpmalloc.h", "public domain"),
    ("concurrentqueue", tracktion / "tracktion_graph/3rd_party/concurrentqueue.h", "Redistribution"),
    ("farbot", tracktion / "tracktion_graph/3rd_party/farbot/LICENSE", "Permission is hereby granted"),
    ("Signalsmith Stretch", tracktion / "tracktion_engine/3rd_party/signalsmith-stretch/LICENSE.txt", "Permission is hereby granted"),
    ("Signalsmith Linear", tracktion / "tracktion_engine/3rd_party/signalsmith-stretch/signalsmith-linear/LICENSE.txt", "Permission is hereby granted"),
    ("zlib", juce / "modules/juce_core/zip/zlib/LICENSE", "Gailly"),
    ("HarfBuzz", graphics / "fonts/harfbuzz/COPYING", "Permission is hereby granted"),
    ("SheenBidi", graphics / "unicode/sheenbidi/LICENSE", "Apache"),
    ("LunaSVG", graphics / "drawables/lunasvg/LICENSE", "Permission is hereby granted"),
    ("PlutoVG", graphics / "drawables/lunasvg/plutovg/LICENSE", "Permission is hereby granted"),
    ("libpng", graphics / "image_formats/pnglib/LICENSE", "PNG"),
    ("jpeglib", graphics / "image_formats/jpglib/README", "Independent JPEG Group"),
    ("libwebp", graphics / "image_formats/libwebp/COPYING", "Redistribution"),
    ("FLAC", audio / "flac/Flac Licence.txt", "Redistribution"),
    ("libogg", audio / "ogg/COPYING", "Redistribution"),
    ("libvorbis", audio / "vorbis/COPYING", "Redistribution"),
    ("Opus", audio / "opus/opus/COPYING", "Redistribution"),
    ("opusfile", audio / "opus/opusfile/COPYING", "Redistribution"),
    ("libopusenc", audio / "opus/libopusenc/COPYING", "Redistribution"),
]
AI = [
    ("demucs-mlx-swift, with parts of Demucs and mlx-audio-io", sources / "demucs-mlx-swift/LICENSE", "Meta Platforms"),
    ("MLX Swift", sources / "mlx-swift/LICENSE", "Permission is hereby granted"),
    ("MLX", mlx / "mlx/LICENSE", "Permission is hereby granted"),
    ("MLX C", mlx / "mlx-c/LICENSE", "Permission is hereby granted"),
    ("PocketFFT", mlx / "mlx/mlx/3rdparty/pocketfft.h", "Redistribution"),
    ("metal-cpp", mlx / "metal-cpp/LICENSE.txt", "Apache"),
    ("{fmt}", mlx / "fmt/LICENSE", "Permission is hereby granted"),
    ("JSON for Modern C++", mlx / "json/LICENSE.MIT", "Permission is hereby granted"),
    ("Swift Numerics", sources / "swift-numerics/LICENSE.txt", "Apache"),
]
# Of the code that was copied or written after others, and of the engraver.
COPIED = [
    ("Verovio, with the fonts Leipzig, Bravura and Tinos", sources / "verovio.txt", "LESSER GENERAL PUBLIC LICENSE"),
    ("ACE-Step 1.5", sources / "ace-step.txt", "Permission is hereby granted"),
    ("mlx-ace-step-swift", sources / "mlx-ace-step-swift.txt", "Permission is hereby granted"),
    ("Whisper and mlx-whisper", sources / "whisper.txt", "Permission is hereby granted"),
    ("Basic Pitch", sources / "basic-pitch.txt", "Apache"),
    ("Majik's Music Studio", sources / "majiks-music-studio.txt", "Apache"),
    ("DAWproject", sources / "dawproject.txt", "Permission is hereby granted"),
]
PARTS = {"engine": ENGINE, "ai": AI, "copied": COPIED}[part]
if part == "copied" and {path.name for path in sources.glob("*.txt")} != {path.name for _, path, _ in COPIED}:
    sys.exit(f"the list in {sys.argv[0]} and the files in {sources} are not the same")


def leading_comments(source):
    match = re.match(r"(?:\s*(?://[^\n]*|/\*.*?\*/|#pragma once|#ifndef \w+|#define \w+))*", source, re.S)
    lines = re.sub(r"/\*+|\*/", "", match.group(0)).splitlines()
    return "\n".join(re.sub(r"^\s*(//+|\*+) ?", "", line) for line in lines if not line.startswith("#"))


result = []
for name, path, expected in PARTS:
    text = path.read_text("utf-8", errors="replace")
    if path.suffix in {".h", ".hpp", ".c"}:
        text = leading_comments(text)
    if name == "libsamplerate":
        text += "\n\n" + BSD2
    if expected.lower() not in " ".join(text.lower().split()):
        sys.exit(f"{path}: no '{expected}' in the license of {name}")
    result.append(f"{'═' * 72}\n{name}\n{'═' * 72}\n\n{text.strip()}\n")
output.write_text("\n\n".join(result) + "\n\n", "utf-8")
print(f"licenses of {len(PARTS)} projects")
