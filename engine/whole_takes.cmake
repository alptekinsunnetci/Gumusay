# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Tracktion Engine cuts a recording that went round and round into one file for
# each round. Gümüşay wants one file with everything. gm_stop takes care of
# that, but the engine also stops by itself: when the disk is nearly full, or
# when the audio device goes away. engine_test tries it.

foreach(place playback/tracktion_EditPlaybackContext playback/devices/tracktion_InputDevice playback/devices/tracktion_WaveInputDevice)
    string(REPLACE "playback/tracktion_EditPlaybackContext" "" own "${place}")
    if(own STREQUAL "")
        set(asked "params.isLooping = transport.looping@")
    else()
        set(asked "params.isLooping = context.transport.looping@")
    endif()
    gumusay_replace(${tracktion_SOURCE_DIR}/modules/tracktion_engine/${place}.cpp
        "${asked}" "params.isLooping = false@ // gumusay")
endforeach()
