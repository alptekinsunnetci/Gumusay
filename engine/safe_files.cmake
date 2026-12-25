# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# JUCE reads sounds through memory that belongs to the file. When another
# program writes the file anew and makes it shorter meanwhile, macOS ends the
# app with a bus error. With these flags such places are silent instead.
# engine_test tries it.

gumusay_replace(${juce_SOURCE_DIR}/modules/juce_core/native/juce_SharedCode_posix.h
    "void MemoryMappedFile::openInternal (const File& file, AccessMode mode, bool exclusive)\n{"
        "#if JUCE_MAC\nstatic constexpr int gumusayReading = MAP_PRIVATE | MAP_RESILIENT_MEDIA@\n#else\nstatic constexpr int gumusayReading = MAP_SHARED@\n#endif\n\nvoid MemoryMappedFile::openInternal (const File& file, AccessMode mode, bool exclusive)\n{"
    "exclusive ? MAP_PRIVATE : MAP_SHARED, fileHandle,"
        "exclusive ? MAP_PRIVATE : mode == readOnly ? gumusayReading : MAP_SHARED, fileHandle,")
