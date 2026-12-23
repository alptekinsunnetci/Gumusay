// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// The audio engine as the app sees it. Swift code knows only this file, so
// that the engine behind it can be replaced.
//
// Call everything on the main thread. Tracks and plug-ins are named by their
// index, which changes when one before it is removed. Strings are UTF-8;
// returned strings are valid until the next call. Times are in seconds,
// levels in dB.

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct GMEngine GMEngine;

/// Settings are kept in the given folder. Without a device nothing is heard,
/// but everything else works, including the export.
GMEngine *gm_create(const char *settings_folder, bool open_audio_device);
void gm_destroy(GMEngine *);

/// Why the last call that can fail did so.
const char *gm_last_error(GMEngine *);
/// The output device, or an empty string if there is none.
const char *gm_device_name(GMEngine *);

// Tracks. Each has one audio file for now.
int gm_track_count(GMEngine *);
/// Adds a track that plays the file from the given time, below the track with
/// the given index or, with -1, at the end. Returns its index, or -1.
int gm_track_add(GMEngine *, const char *audio_file, double start, int below);
bool gm_track_remove(GMEngine *, int track);
/// At first the name of the file.
const char *gm_track_name(GMEngine *, int track);
void gm_track_set_name(GMEngine *, int track, const char *name);
const char *gm_track_file(GMEngine *, int track);
double gm_track_start(GMEngine *, int track);
void gm_track_set_start(GMEngine *, int track, double start);
double gm_track_length(GMEngine *, int track);
float gm_track_volume(GMEngine *, int track);
void gm_track_set_volume(GMEngine *, int track, float db);
/// -1 is left, 1 is right.
float gm_track_pan(GMEngine *, int track);
void gm_track_set_pan(GMEngine *, int track, float pan);
bool gm_track_mute(GMEngine *, int track);
void gm_track_set_mute(GMEngine *, int track, bool mute);
bool gm_track_solo(GMEngine *, int track);
void gm_track_set_solo(GMEngine *, int track, bool solo);
/// The highest level since the last call.
float gm_track_level(GMEngine *, int track);

// Playback.
void gm_play(GMEngine *);
void gm_stop(GMEngine *);
bool gm_is_playing(GMEngine *);
double gm_position(GMEngine *);
void gm_set_position(GMEngine *, double position);
/// The end of the last clip.
double gm_length(GMEngine *);

/// Mixes everything into a 24-bit stereo WAV file.
bool gm_export_wav(GMEngine *, const char *file);

// Audio Unit effects installed on this Mac.
int gm_effect_count(GMEngine *);
const char *gm_effect_name(GMEngine *, int effect);
/// Loads an effect at the end of the track's chain.
bool gm_track_add_effect(GMEngine *, int track, int effect);
int gm_track_effect_count(GMEngine *, int track);
const char *gm_track_effect_name(GMEngine *, int track, int index);
bool gm_track_remove_effect(GMEngine *, int track, int index);
/// Opens the effect's own window.
void gm_track_show_effect(GMEngine *, int track, int index);

#ifdef __cplusplus
}
#endif
