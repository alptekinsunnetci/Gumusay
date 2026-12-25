# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tracktion Engine only stresses the first beat of a bar. This lets
# gumusayClickLevel, in src/gumusay_engine.cpp, say how loud each beat is, so
# that a bar of 9/8 can be counted 2 + 2 + 2 + 3.

function(gumusay_replace file)
    file(READ ${file} text)
    if(text MATCHES gumusayClick)
        return() # done already
    endif()
    set(rest ${ARGN})
    while(rest)
        list(POP_FRONT rest old new)
        # A list of CMake would be cut at them.
        string(REPLACE "@" ";" old "${old}")
        string(REPLACE "@" ";" new "${new}")
        string(FIND "${text}" "${old}" at)
        if(at EQUAL -1)
            message(FATAL_ERROR "${file} is not the one that this was written for: ${old}")
        endif()
        string(REPLACE "${old}" "${new}" text "${text}")
    endwhile()
    file(WRITE ${file} "${text}")
endfunction()

set(click ${tracktion_SOURCE_DIR}/modules/tracktion_engine/playback/graph/tracktion_ClickNode)
gumusay_replace(${click}.h
    "    int samplePos = -1@" "    int samplePos = -1@\n    float gumusayClickGain = 1.0f@")
gumusay_replace(${click}.cpp
    "namespace tracktion::inline engine {"
        "float gumusayClickLevel (int beat, int beats, int unit)@ // of Gumusay\n\nnamespace tracktion::inline engine {"
    "        bool isFirstBeatOfBar = false@"
        "        bool isFirstBeatOfBar = false@\n        float level = 1.0f@"
    "        return { beatTime, isFirstBeatOfBar }@"
        "        const auto signature = tempoPosition.getTimeSignature()@\n        const auto level = gumusayClickLevel (tempoPosition.getBarsBeats().getWholeBeats(), signature.numerator, signature.denominator)@\n        return { beatTime, isFirstBeatOfBar || level < 0, std::abs (level) }@"
    "if (b->getNumSamples() > 0 && t >="
        "if (b->getNumSamples() > 0 && beatInfo.level > 0 && t >="
    "                trigger (b)@"
        "                trigger (b)@\n                gumusayClickGain = beatInfo.level@"
    "    auto gain = edit.getClickTrackVolume()@\n\n    copyRemapping"
        "    auto gain = edit.getClickTrackVolume() * gumusayClickGain@\n\n    copyRemapping")
