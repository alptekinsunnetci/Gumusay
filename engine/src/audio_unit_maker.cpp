// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// In a file of its own: the names in Apple's headers clash with JUCE's.

#include "audio_unit_maker.h"

#ifdef __APPLE__

#include <AudioToolbox/AudioToolbox.h>

std::string audioUnitMaker (const std::string& identifier)
{
    const auto codes = identifier.substr (identifier.find_last_of ('/') + 1);
    if (codes.size() != 14) // three codes of four letters
        return {};
    const auto code = [&codes] (size_t at) {
        OSType value = 0;
        for (size_t i = at; i < at + 4; ++i)
            value = value << 8 | (unsigned char) codes[i];
        return value;
    };
    const AudioComponentDescription wanted { code (0), code (5), code (10), 0, 0 };
    const auto component = AudioComponentFindNext (nullptr, &wanted);
    CFStringRef name = nullptr;
    if (component == nullptr || AudioComponentCopyName (component, &name) != noErr || name == nullptr)
        return {};
    char text[512] {};
    const bool fits = CFStringGetCString (name, text, sizeof (text), kCFStringEncodingUTF8);
    CFRelease (name);
    // "Apple: AULowpass"
    const std::string whole = fits ? text : "";
    const auto colon = whole.find (':');
    return colon == std::string::npos ? std::string() : whole.substr (0, colon);
}

#else

std::string audioUnitMaker (const std::string&) { return {}; }

#endif
