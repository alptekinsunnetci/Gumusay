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
#include <stdint.h>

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
/// How long an audio file is; 0 if it cannot be read.
double gm_file_length(GMEngine *, const char *audio_file);

// Audio devices. No input is open until the app opens one, because macOS asks
// the user about the microphone then.
int gm_device_count(GMEngine *, bool input);
const char *gm_device_at(GMEngine *, bool input, int index);
/// The device that is open, or an empty string.
const char *gm_device_name(GMEngine *, bool input);
/// Opens a device; without a name, the one used last or else the default of
/// this Mac. Stops the playback. Remembered for the next start.
bool gm_device_open(GMEngine *, bool input, const char *name);
void gm_input_close(GMEngine *);
/// How many samples the devices take at once: fewer let you hear yourself
/// sooner, more are safer. Writes the ones to choose from, at most `most`, and
/// returns how many there are.
int gm_device_buffers(GMEngine *, int *sizes, int most);
/// The one in use; 0 without a device.
int gm_device_buffer(GMEngine *);
/// Stops the playback. Remembered for the next start.
bool gm_device_set_buffer(GMEngine *, int samples);
/// How long a sound takes from the input to the output, in seconds, or only to
/// the output while no input is open.
double gm_device_latency(GMEngine *);
/// The input that gm_device_open opens without a name.
const char *gm_input_preferred(GMEngine *);
/// Of the input device that is open.
int gm_input_channels(GMEngine *);
/// The highest level of an input channel since the last call.
float gm_input_level(GMEngine *, int channel);
/// Keeps what comes in, for the tuner.
void gm_input_listen(GMEngine *, bool on);
/// Takes what was kept since the last call, not more than `frames`: only the
/// loudest channel. Returns the number of frames. Call it a few times a second.
int gm_input_heard(GMEngine *, float *samples, int frames, double *sample_rate);

// Tracks.
void gm_track_add(GMEngine *, const char *track);
/// Also removes its clips and effects.
void gm_track_remove(GMEngine *, const char *track);
/// A pan of -1 is left, 1 is right.
void gm_track_set(GMEngine *, const char *track, float db, float pan, bool mute, bool solo);
/// The highest level since the last call.
float gm_track_level(GMEngine *, const char *track);

/// A bus plays what the tracks send to it. The calls for tracks work with it
/// too, but it has no clips and no input. The solo of a track does not
/// silence it.
void gm_bus_add(GMEngine *, const char *bus);
/// How much of a track goes to a bus as well, after its fader; -100 for none.
void gm_track_send(GMEngine *, const char *track, const char *bus, float db);
/// This name stands for the sum of all tracks in gm_track_set (without mute
/// and solo), gm_track_level and gm_effect_add.
#define GM_MASTER "master"

/// Records one or two channels of the input, from `channel` on, on this track;
/// `channels` is 0 for none. With `monitor` the input is heard through the
/// track's effects. Not while recording.
void gm_track_input(GMEngine *, const char *track, int channel, int channels, bool monitor);

/// A track with an instrument plays and records what comes from all MIDI
/// keyboards together. Not while recording.
void gm_track_keys(GMEngine *, const char *track, bool on);
/// Looks for keyboards that were connected or switched off, unless something
/// is playing. Returns how many there are.
int gm_keyboards_find(GMEngine *);
const char *gm_keyboard_name(GMEngine *, int keyboard);
/// A key of another keyboard, such as the one of the Mac; a velocity of 0 lets
/// it go.
void gm_keys_play(GMEngine *, int pitch, int velocity);

/// What each key of all keyboards plays: up to so many notes, -1 for none.
#define GM_KEY_NOTES 6
typedef struct GMKeyMap {
    signed char notes[128][GM_KEY_NOTES];
} GMKeyMap;

/// Lets the keys play other notes from now on; NULL for their own. A key that
/// is held plays what it played until it is let go.
void gm_keys_map(GMEngine *, const GMKeyMap *map);

typedef enum GMArpeggioPattern {
    GM_ARPEGGIO_UP,
    GM_ARPEGGIO_DOWN,
    GM_ARPEGGIO_UP_AND_DOWN,
    GM_ARPEGGIO_TOGETHER
} GMArpeggioPattern;

typedef struct GMArpeggio {
    GMArpeggioPattern pattern;
    /// Quarter notes from one note to the next.
    double step;
    /// The notes go on after the keys were let go, until others are pressed
    /// or the song is stopped.
    bool hold;
} GMArpeggio;

/// Plays the notes of the held keys one after the other, or together again and
/// again, in time with the song, or with its tempo while it stands still. They
/// are recorded like that. NULL ends it.
void gm_keys_arpeggio(GMEngine *, const GMArpeggio *);

/// A knob, a fader or a button of a MIDI keyboard or controller that was
/// moved: its channel from 1 to 16, its number and its value, both up to 127.
/// Those above 119 are not among them, because they are no controls.
typedef struct GMKnob {
    int channel, number, value;
} GMKnob;

/// Takes what was moved since the last call, in order, not more than `most`:
/// the newest of a knob that is turned, but every press of a button. Returns
/// how many there are.
int gm_knobs_moved(GMEngine *, GMKnob *knobs, int most);

/// What the instruments of the keys got: a note, whose velocity is 0 when it
/// ends, or else a control of a GMControl. It was `ago` seconds before now.
typedef struct GMPlayed {
    double ago;
    bool note;
    int number, value;
} GMPlayed;

/// Takes what was played since the last call, in order, not more than `most`,
/// whether it is recorded or not. Returns how many there are.
int gm_keys_played(GMEngine *, GMPlayed *played, int most);

/// Adds a clip, or moves and trims the one with this name; the file of a clip
/// does not change. It plays `length` seconds of the file from `offset` on.
bool gm_clip_set(GMEngine *, const char *clip, const char *track, const char *audio_file,
                 double start, double offset, double length, bool mute);
/// Its level, and how many seconds it takes to come and to go. Call it again
/// after a change of the length.
void gm_clip_shape(GMEngine *, const char *clip, float db, double fade_in, double fade_out);
void gm_clip_remove(GMEngine *, const char *clip);

/// A note with its start in seconds from the beginning of the clip. Pitch and
/// velocity are those of MIDI; the pitch 60 is the C in the middle.
typedef struct GMNote {
    double start, length;
    int pitch, velocity;
} GMNote;

/// Adds a clip of notes, or replaces what the one with this name has. The
/// instrument at the beginning of the track's effects plays it. Call it again
/// after a change of the tempo.
bool gm_notes_set(GMEngine *, const char *clip, const char *track, double start, double length, bool mute,
                  const GMNote *notes, int count);
/// What a pedal or a wheel does, at a time in seconds from the beginning of the
/// clip: a controller of MIDI from 0 to 127 with a value up to 127, or the pitch
/// wheel, GM_PITCH_WHEEL, with one up to 16383 and 8192 in the middle.
#define GM_PITCH_WHEEL 128
typedef struct GMControl {
    double time;
    int kind, value;
} GMControl;

/// Takes the place of those that the clip of notes has.
bool gm_controls_set(GMEngine *, const char *clip, const GMControl *controls, int count);

/// How many cents each of the twelve notes is higher than on a piano,
/// beginning with C: for the instruments of the engine and of macOS, but not
/// for drums. It is heard at once and stays until the next call.
void gm_note_cents(GMEngine *, const double cents[12]);
/// Plays a note on the instrument of a track right away; a velocity of 0
/// ends it.
void gm_note_play(GMEngine *, const char *track, int pitch, int velocity);

/// Quarter notes per minute, and bars of `beats` notes of the length 1/`unit`,
/// from the beginning of a bar on; the first bar is 0.
typedef struct GMTempo {
    int bar;
    double bpm;
    int beats, unit;
} GMTempo;

/// The tempo and its changes, in order; the first is that of bar 0. Only the
/// metronome, the count-in and plug-ins use it: clips stay where they are. A
/// count-in has as many beats as the first bar.
void gm_set_tempo(GMEngine *, const GMTempo *tempos, int count);
/// The metronome, and how many bars it counts before a recording starts (0 to
/// 2; also when it is off). It is not in the export.
void gm_set_metronome(GMEngine *, bool on, int count_in);
/// How loud it is, 0 to 1, and which beats of a bar with this signature begin a
/// group: bit 0 is the first beat. They are louder than the others, which are
/// silent if `only_groups` is true. Without groups all beats after the first are
/// the same. For all engines.
void gm_metronome_volume(float volume);
void gm_metronome_groups(int beats, int unit, uint32_t starts, bool only_groups);

/// Keeps what is heard at the end of the master, for a window that measures it.
void gm_master_listen(GMEngine *, bool on);
/// Takes what was kept since the last call, not more than `frames`: two
/// channels in turn. Returns the number of frames. Call it a few times a second,
/// or something gets lost.
int gm_master_heard(GMEngine *, float *samples, int frames, double *sample_rate);

// Playback.
void gm_play(GMEngine *);
void gm_stop(GMEngine *);
bool gm_is_playing(GMEngine *);
double gm_position(GMEngine *);
void gm_set_position(GMEngine *, double position);
/// Repeats a part. Is ignored while recording.
void gm_set_loop(GMEngine *, bool on, double start, double end);

/// Records on all tracks that have an input, each into a new WAV file in the
/// folder. What is on these tracks is silent meanwhile. gm_stop ends it, but
/// so can the engine itself, if the disk is full. With a count-in the position
/// first runs up to the start, from before 0 if need be.
/// With a loop of at least 2 seconds it begins there and goes round until it
/// is stopped. A take then has all rounds, one after the other.
bool gm_record(GMEngine *, const char *folder);
bool gm_is_recording(GMEngine *);

// The takes of the last gm_record. While it runs their lengths are 0, and a
// track can go on in a new file, for example when the audio device changes.
// Once it has ended, gm_takes_finish says how many takes there are, in all
// files that got sound. They are not clips yet: that is up to the app.
int gm_take_count(GMEngine *);
/// What the engine says about a recording that ended by itself, such as that
/// the disk is full; empty if it says nothing.
const char *gm_take_message(GMEngine *);
int gm_takes_finish(GMEngine *);
const char *gm_take_track(GMEngine *, int take);
const char *gm_take_file(GMEngine *, int take);
double gm_take_start(GMEngine *, int take);
double gm_take_length(GMEngine *, int take);
/// A take of a track with an instrument has no file, but notes. There is none
/// if nothing was played.
int gm_take_notes(GMEngine *, int take);
GMNote gm_take_note(GMEngine *, int take, int note);
int gm_take_controls(GMEngine *, int take);
GMControl gm_take_control(GMEngine *, int take, int control);

/// Mixes everything into a stereo WAV file with 32 bits in floating point, so
/// that it keeps what is louder than full scale.
bool gm_export_wav(GMEngine *, const char *file);

/// Asked about 20 times a second while the mix is written, with how much of it
/// is done, from 0 to 1. The export ends when it answers false.
typedef bool (*GMGoesOn)(void *context, double done);

/// The same, but it can be stopped; then it fails with an empty error.
bool gm_export_wav_while(GMEngine *, const char *file, GMGoesOn, void *context);

// The effects and instruments of this Mac: the ones that come with the engine,
// the Audio Units, and the VST3 plug-ins that gm_plugins_scan has found, now
// or earlier. The identifier is the same on every Mac.
int gm_plugin_count(GMEngine *);
const char *gm_plugin_name(GMEngine *, int plugin);
const char *gm_plugin_maker(GMEngine *, int plugin);
/// Starts with "AudioUnit:", "VST3:", "Gumusay:" for what comes with the
/// engine or "GM:" for the instruments of macOS, which are General MIDI.
const char *gm_plugin_identifier(GMEngine *, int plugin);
bool gm_plugin_is_instrument(GMEngine *, int plugin);

/// Looks for new and changed VST3 plug-ins in the background. To know what is
/// in a file it has to be loaded, and a broken one could take the app with it.
/// So `program` is started for each file, with the arguments --scan-plugin,
/// the file and another one for the result; it has to call
/// gm_plugin_scan_file and end. `folder` is instead of the folders for VST3
/// plug-ins of macOS, or NULL. With `again` it also tries those that failed.
void gm_plugins_scan(GMEngine *, const char *program, const char *folder, bool again);
/// How many files are left. The list above has changed when this comes to 0.
int gm_plugins_left(GMEngine *);
/// The VST3 files that could not be loaded.
int gm_plugins_failed(GMEngine *);
const char *gm_plugin_failed(GMEngine *, int file);
/// Only for a program of its own, see above.
bool gm_plugin_scan_file(const char *file, const char *result);

/// Loads an effect at the given place in the track's chain, with the state
/// that gm_effect_state returned earlier or an empty string. It can also be
/// "preset:" and what gm_effect_preset returned, or another program wrote. An
/// instrument is loaded in the same way; its place is the first.
bool gm_effect_add(GMEngine *, const char *effect, const char *track, int index, const char *plugin_identifier,
                   const char *state);
void gm_effect_remove(GMEngine *, const char *effect);
/// An effect that is off lets the sound through.
void gm_effect_enable(GMEngine *, const char *effect, bool on);
/// For the effects and instruments of the engine it is their settings in their
/// own units, as in "threshold=-20;ratio=4"; without what automation makes of
/// them.
const char *gm_effect_state(GMEngine *, const char *effect);
/// Gives one of these such settings. What is not there becomes as it is in a
/// new one. Does nothing with others.
void gm_effect_settings(GMEngine *, const char *effect, const char *state);
/// Which track "Gumusay:ducker" follows: what is heard of it, but also while it
/// is muted. An empty string is for none. The two tracks must not wait for each
/// other, so that one may not follow the other already, or what follows it.
void gm_effect_follow(GMEngine *, const char *effect, const char *track);
/// Gives the instrument "Gumusay:sampler", which is not in the list of plug-ins,
/// the part of a file that it plays; not more than the first minute of it. With
/// `pads`, seconds from its beginning, the keys from 36 on play one piece each,
/// from one of these times to the next.
bool gm_effect_sample(GMEngine *, const char *effect, const char *file, double start, double length, const double *pads, int pad_count);
/// Finds where something is hit in a part of a file, in seconds from its
/// beginning and in order; at most 64. The first one is 0 if there is sound
/// before the first hit. Returns how many there are.
int gm_file_hits(GMEngine *, const char *file, double start, double length, double hits[64]);
/// The note that is heard in a part of a file, as in 69.1 for an A that is a
/// little too high; 0 if there is none, or not only one.
double gm_file_pitch(GMEngine *, const char *file, double start, double length);
/// How much louder an equalizer makes these frequencies; false for others.
bool gm_effect_response(GMEngine *, const char *effect, const double *frequencies, double *decibels, int count);
/// By how many dB a compressor, a gate or the like has made the sound quieter, at most,
/// since the last call; 0 for others.
float gm_effect_reduction(GMEngine *, const char *effect);
/// The same as other programs know it: a .vstpreset or .aupreset file in
/// Base64. Empty if the effect comes with the engine or does not tell.
const char *gm_effect_preset(GMEngine *, const char *effect);
// The settings of an effect. An id stays the same, also in other versions of
// the effect.
int gm_parameter_count(GMEngine *, const char *effect);
const char *gm_parameter_id(GMEngine *, const char *effect, int parameter);
const char *gm_parameter_name(GMEngine *, const char *effect, int parameter);

/// The value of a setting from 0 to 1, and as a text with its unit.
float gm_parameter_value(GMEngine *, const char *effect, int parameter);
const char *gm_parameter_text(GMEngine *, const char *effect, int parameter);
void gm_parameter_set(GMEngine *, const char *effect, int parameter, float value);

// The settings of the effects and instruments of the engine as their window
// shows them, also from 0 to 1; others have none. Of the synthesizers they are
// only the most important ones, and they move in another way than automation.
// The ids are those of the parameters above.
int gm_setting_count(GMEngine *, const char *effect);
const char *gm_setting_id(GMEngine *, const char *effect, int setting);
float gm_setting_value(GMEngine *, const char *effect, int setting);
/// What a new one has.
float gm_setting_normal(GMEngine *, const char *effect, int setting);
/// How a value is written; empty for "off".
const char *gm_setting_text(GMEngine *, const char *effect, int setting, float value);
/// How many choices there are, spread evenly from 0 to 1; 0 if it takes every
/// value.
int gm_setting_choices(GMEngine *, const char *effect, int setting);
void gm_setting_set(GMEngine *, const char *effect, int setting, float value);

/// Lets a setting follow points in time: straight from one to the next, and
/// without a change before the first and after the last. No points end it.
/// Values are from 0 to 1. The parameter is one of the effect, or without an
/// effect (an empty string) "volume", where the level is 20 ln(value) + 6 dB,
/// or "pan" with the centre at 0.5.
bool gm_automation_set(GMEngine *, const char *track, const char *effect, const char *parameter, const double *times,
                       const float *values, int count);

/// Opens the effect's own window; false if it has none.
bool gm_effect_show(GMEngine *, const char *effect);

/// Writes a sound file of another length or pitch: `speed` 2 is twice as fast,
/// and `semitones` moves the pitch. Needs no engine and can run on any thread;
/// takes a moment. Stops when `progress` returns false. Files with more than
/// two channels lose the others.
bool gm_stretch(const char *source, const char *result, double speed, double semitones,
                bool (*progress)(void *context, double done), void *context);

#ifdef __cplusplus
}
#endif
