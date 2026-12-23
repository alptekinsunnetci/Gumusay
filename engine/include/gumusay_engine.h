// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// The audio engine as the app sees it. Swift code knows only this file, so
// that the engine behind it can be replaced.
//
// The engine knows what sounds, and nothing else: names, the order of the
// tracks, undo and files on disk belong to the project, which is Swift code.
//
// Call everything on the main thread. Tracks, clips and effects are named by
// texts the app chooses; calls with an unknown name do nothing. Strings are
// UTF-8; returned strings are valid until the next call. Times are in
// seconds, levels in dB.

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
/// How long an audio file is; 0 if it cannot be read.
double gm_file_length(GMEngine *, const char *audio_file);

// Tracks.
void gm_track_add(GMEngine *, const char *track);
/// Also removes its clips and effects.
void gm_track_remove(GMEngine *, const char *track);
/// A pan of -1 is left, 1 is right.
void gm_track_set(GMEngine *, const char *track, float db, float pan, bool mute, bool solo);
/// The highest level since the last call.
float gm_track_level(GMEngine *, const char *track);

/// Adds a clip, or moves and trims the one with this name; the file of a clip
/// does not change. It plays `length` seconds of the file from `offset` on.
bool gm_clip_set(GMEngine *, const char *clip, const char *track, const char *audio_file,
                 double start, double offset, double length, bool mute);
void gm_clip_remove(GMEngine *, const char *clip);

// Playback.
void gm_play(GMEngine *);
void gm_stop(GMEngine *);
bool gm_is_playing(GMEngine *);
double gm_position(GMEngine *);
void gm_set_position(GMEngine *, double position);

/// Mixes everything into a 24-bit stereo WAV file.
bool gm_export_wav(GMEngine *, const char *file);

// The Audio Unit effects installed on this Mac. The identifier is the same on
// every Mac.
int gm_plugin_count(GMEngine *);
const char *gm_plugin_name(GMEngine *, int plugin);
const char *gm_plugin_identifier(GMEngine *, int plugin);

/// Loads an effect at the given place in the track's chain, with the state
/// that gm_effect_state returned earlier or an empty string.
bool gm_effect_add(GMEngine *, const char *effect, const char *track, int index, const char *plugin_identifier,
                   const char *state);
void gm_effect_remove(GMEngine *, const char *effect);
const char *gm_effect_state(GMEngine *, const char *effect);
/// Opens the effect's own window.
void gm_effect_show(GMEngine *, const char *effect);

#ifdef __cplusplus
}
#endif
