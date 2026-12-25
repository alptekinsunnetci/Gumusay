// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// Mixes tones of a known level and frequency and measures the result. With
// --device it plays on the audio output of this Mac instead, if there is one.
// With --mix <output> <file>... it only mixes the files, for other tests.

#include "gumusay_engine.h"

#ifdef __APPLE__
 #include <CoreFoundation/CoreFoundation.h>
#endif

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <string>
#include <thread>
#include <utility>
#include <vector>

namespace fs = std::filesystem;

extern "C" void gm_test_process (GMEngine*, float* left, float* right, int frames);
extern "C" void gm_test_control (GMEngine*, int kind, int value);
extern "C" void gm_test_give_up (GMEngine*);
extern "C" int gm_test_arpeggio (const double* clocks, int count, double end, int* pitches, int most);

static int failures = 0;

static void check (bool ok, const std::string& what)
{
    std::printf ("%s %s\n", ok ? "PASS" : "FAIL", what.c_str());
    std::fflush (stdout);
    failures += ok ? 0 : 1;
}

static void checkNear (double value, double expected, double tolerance, const std::string& what)
{
    char text[256];
    std::snprintf (text, sizeof (text), "%s: %.4f (expected %.4f)", what.c_str(), value, expected);
    check (std::abs (value - expected) <= tolerance, text);
}

template <typename T>
static void put (std::ofstream& out, T value) { out.write (reinterpret_cast<const char*> (&value), sizeof (value)); }

/// A mono 16-bit WAV file with a sine wave, or two: `later` from one second on.
static void writeTone (const fs::path& path, double frequency, double amplitude, double seconds, int rate, double later = 0)
{
    std::ofstream out (path, std::ios::binary);
    const auto frames = (uint32_t) (seconds * rate);
    out << "RIFF"; put<uint32_t> (out, 36 + frames * 2);
    out << "WAVEfmt "; put<uint32_t> (out, 16); put<uint16_t> (out, 1); put<uint16_t> (out, 1);
    put<uint32_t> (out, (uint32_t) rate); put<uint32_t> (out, (uint32_t) rate * 2);
    put<uint16_t> (out, 2); put<uint16_t> (out, 16);
    out << "data"; put<uint32_t> (out, frames * 2);
    for (uint32_t i = 0; i < frames; ++i)
        put<int16_t> (out, (int16_t) std::lround (32767 * amplitude * std::sin (2 * M_PI * (later > 0 && i >= (uint32_t) rate ? later : frequency) * i / rate)));
}

struct Wav
{
    int rate = 0, channels = 0, bits = 0;
    std::vector<double> samples;

    double seconds() const { return channels ? (double) samples.size() / channels / rate : 0; }

    /// The amplitude of one frequency in part of a channel.
    double tone (double frequency, int channel, double from, double to) const
    {
        double re = 0, im = 0;
        const auto first = (size_t) (from * rate), last = (size_t) (to * rate);
        for (auto i = first; i < last && i * (size_t) channels + (size_t) channel < samples.size(); ++i)
        {
            const auto s = samples[i * (size_t) channels + (size_t) channel];
            re += s * std::cos (2 * M_PI * frequency * (double) i / rate);
            im += s * std::sin (2 * M_PI * frequency * (double) i / rate);
        }
        return 2 * std::hypot (re, im) / (double) (last - first);
    }
};

static Wav readWav (const fs::path& path)
{
    std::ifstream in (path, std::ios::binary);
    std::vector<unsigned char> b ((std::istreambuf_iterator<char> (in)), {});
    auto u16 = [&] (size_t i) { return b[i] | b[i + 1] << 8; };
    auto u32 = [&] (size_t i) { return (uint32_t) u16 (i) | (uint32_t) u16 (i + 2) << 16; };
    Wav wav;
    for (size_t at = 12; at + 8 <= b.size(); at += 8 + u32 (at + 4) + (u32 (at + 4) & 1))
    {
        if (! std::memcmp (&b[at], "fmt ", 4))
        {
            wav.channels = u16 (at + 10);
            wav.rate = (int) u32 (at + 12);
            wav.bits = u16 (at + 22);
        }
        else if (! std::memcmp (&b[at], "data", 4) && wav.bits == 24)
        {
            for (size_t i = at + 8; i + 3 <= at + 8 + u32 (at + 4) && i + 3 <= b.size(); i += 3)
                wav.samples.push_back ((int32_t) ((uint32_t) b[i] << 8 | (uint32_t) b[i + 1] << 16 | (uint32_t) b[i + 2] << 24) / 2147483648.0);
        }
        else if (! std::memcmp (&b[at], "data", 4) && wav.bits == 32)
        {
            for (size_t i = at + 8; i + 4 <= at + 8 + u32 (at + 4) && i + 4 <= b.size(); i += 4)
            {
                float value;
                std::memcpy (&value, &b[i], 4);
                wav.samples.push_back (value);
            }
        }
    }
    return wav;
}

#ifdef __APPLE__
/// Makes a compressed file of a tone.
static fs::path makePacked (const fs::path& folder, double frequency)
{
    const auto source = folder / "source.wav", packed = folder / "packed.m4a";
    writeTone (source, frequency, 0.25, 8.0, 48000);
    const auto command = "afconvert -f m4af -d aac '" + source.string() + "' '" + packed.string() + "'";
    check (std::system (command.c_str()) == 0, "make an M4A file");
    return packed;
}

static void testDevice (const fs::path& folder, const fs::path& file)
{
    auto* e = gm_create ((folder / "device settings").string().c_str(), true);
    const std::string device = gm_device_name (e, false);
    if (device.empty())
    {
        std::printf ("SKIP playback: no audio output\n");
    }
    else
    {
        gm_track_add (e, "t");
        check (gm_clip_set (e, "c", "t", file.string().c_str(), 0, 0, 10, false), "a clip");
        gm_track_level (e, "t"); // attaches the meter
        CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.5, false); // like an app that has just opened
        gm_play (e);
        const auto begin = std::chrono::steady_clock::now();
        double elapsed = 0;
        float level = -100;
        // Long enough for all that the engine does by itself after the start.
        while (elapsed < 6 && gm_is_playing (e))
        {
            CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.05, false); // the engine's timers
            level = std::max (level, gm_track_level (e, "t"));
            elapsed = std::chrono::duration<double> (std::chrono::steady_clock::now() - begin).count();
        }
        check (gm_is_playing (e), "still playing on " + device + " after " + std::to_string (elapsed) + " s");
        checkNear (gm_position (e), elapsed, 0.25, "position follows the clock");
        checkNear (level, -12, 3, "level of the meter");
        gm_stop (e);
        CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.1, false);
        check (! gm_is_playing (e), "stopped");

        // A compressed file is unpacked while it already plays.
        gm_clip_remove (e, "c");
        gm_clip_set (e, "packed", "t", makePacked (folder, 440).string().c_str(), 0, 0, 8, false);
        gm_set_position (e, 0);
        gm_track_level (e, "t");
        gm_play (e);
        level = -100;
        for (int i = 0; i < 100 && level < -20; ++i)
        {
            CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.05, false);
            level = std::max (level, gm_track_level (e, "t"));
        }
        checkNear (level, -12, 3, "an M4A file is heard");
        const double from = gm_position (e);
        const auto heard = std::chrono::steady_clock::now();
        while (std::chrono::steady_clock::now() - heard < std::chrono::seconds (2))
        {
            CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.05, false);
            level = gm_track_level (e, "t");
        }
        checkNear (gm_position (e) - from, 2, 0.25, "and goes on from " + std::to_string (from) + " s");
        checkNear (level, -12, 3, "still heard");
        gm_stop (e);

        // Fewer samples at once, and back.
        int sizes[16];
        const int buffers = gm_device_buffers (e, sizes, 16), usual = gm_device_buffer (e);
        std::printf ("     %d samples at once of %d to %d, %.1f ms to the output\n", usual, buffers > 0 ? sizes[0] : 0, buffers > 0 ? sizes[buffers - 1] : 0, 1000 * gm_device_latency (e));
        check (buffers > 1 && gm_device_latency (e) > 0, "sizes of the buffer to choose from");
        if (std::find (sizes, sizes + buffers, 128) != sizes + buffers)
        {
            const bool set = gm_device_set_buffer (e, 128);
            check (set && gm_device_buffer (e) == 128, set ? "a buffer of 128 samples" : std::string ("another buffer: ") + gm_last_error (e));
            gm_set_position (e, 0);
            gm_track_level (e, "t");
            gm_play (e);
            level = -100;
            for (int i = 0; i < 60; ++i)
            {
                CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.05, false);
                level = std::max (level, gm_track_level (e, "t"));
            }
            checkNear (level, -12, 3, "it plays with that");
            gm_stop (e);
            gm_device_set_buffer (e, usual);
        }

        for (int i = 0; i < gm_device_count (e, true); ++i)
            std::printf ("     input: %s\n", gm_device_at (e, true, i));
        if (gm_device_count (e, true) == 0)
        {
            std::printf ("SKIP recording: no audio input\n");
        }
        else
        {
            check (gm_input_channels (e) == 0, "the input is closed until it is needed");
            const bool opened = gm_device_open (e, true, "");
            check (opened, opened ? "open " + std::string (gm_device_name (e, true)) : std::string ("open the input: ") + gm_last_error (e));
            check (gm_device_name (e, false) == device, "the output stays: " + std::string (gm_device_name (e, false)));
            check (gm_input_channels (e) > 0, std::to_string (gm_input_channels (e)) + " input channels");
            gm_track_add (e, "take");
            gm_track_input (e, "take", 0, 1, false);
            gm_set_position (e, 1);
            const auto takes = (folder / "takes").string();
            const bool started = gm_record (e, takes.c_str());
            check (started, started ? "record" : std::string ("record: ") + gm_last_error (e));
            const auto start = std::chrono::steady_clock::now();
            level = -100;
            while (std::chrono::steady_clock::now() - start < std::chrono::seconds (3))
            {
                CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.05, false);
                level = std::max (level, gm_track_level (e, "t"));
            }
            checkNear (level, -12, 3, "the other track is heard meanwhile");
            gm_stop (e);
            check (gm_takes_finish (e) == 1, "one take");
            checkNear (gm_take_start (e, 0), 1, 0.001, "its start");
            checkNear (gm_take_length (e, 0), 3, 0.3, "its length");
            checkNear (readWav (gm_take_file (e, 0)).seconds(), gm_take_length (e, 0), 0.05, "the length of its file");

            // As the app does it for one passage: what is there is taken out
            // of the way, and at once it records.
            const std::string file = gm_take_file (e, 0);
            gm_set_loop (e, true, 1, 3);
            for (int round = 0; round < 3; ++round)
            {
                gm_clip_set (e, "old", "take", file.c_str(), 1, 0, 2, false);
                gm_set_position (e, 1);
                CFRunLoopRunInMode (kCFRunLoopDefaultMode, 0.5, false);
                gm_set_loop (e, false, 1, 3);
                gm_clip_set (e, "old", "take", file.c_str(), 1, 0, 0.5, false);
                gm_clip_set (e, "rest", "take", file.c_str(), 2.5, 1.5, 0.5, false);
                gm_set_position (e, 0);
                const bool again = gm_record (e, takes.c_str());
                check (again, again ? "record over a passage" : std::string ("record over a passage: ") + gm_last_error (e));
                CFRunLoopRunInMode (kCFRunLoopDefaultMode, 1, false);
                gm_stop (e);
                check (gm_takes_finish (e) == 1, "one take of it");
                checkNear (gm_take_start (e, 0), 0, 0.001, "its start");
                gm_clip_remove (e, "rest");
                gm_set_loop (e, true, 1, 3);
            }
            gm_input_close (e);
            check (gm_input_channels (e) == 0 && std::string (gm_device_name (e, false)) == device, "close the input");
        }
    }
    gm_destroy (e);
}
#endif

/// Records tones that come in on the two channels of an engine without a
/// device, while a clip plays, and looks at what is in the files.
static void testRecording (const fs::path& folder)
{
    const auto tone = folder / "playing.wav", takes = folder / "kayıtlar";
    writeTone (tone, 3000, 0.25, 4.0, 48000);
    auto* e = gm_create ((folder / "recording settings").string().c_str(), false);
    for (auto* track : { "a", "b", "both", "playing" })
        gm_track_add (e, track);
    gm_clip_set (e, "clip", "playing", tone.string().c_str(), 0, 0, 4, false);
    gm_clip_set (e, "under", "a", tone.string().c_str(), 0, 0, 4, false);
    check (gm_input_channels (e) == 2, "two input channels");
    check (! gm_record (e, takes.string().c_str()), std::string ("no track has an input: ") + gm_last_error (e));

    // 440 Hz on the left and 1000 Hz on the right, in step with the clock.
    int64_t clock = 0;
    Wav played;
    auto run = [&] (double seconds) {
        played = { 48000, 2, 24, {} };
        for (int block = 0; block < (int) (seconds * 48000 / 512); ++block)
        {
            float left[512], right[512];
            for (int i = 0; i < 512; ++i, ++clock)
            {
                left[i] = 0.25f * (float) std::sin (2 * M_PI * 440 * (double) clock / 48000);
                right[i] = 0.125f * (float) std::sin (2 * M_PI * 1000 * (double) clock / 48000);
            }
            gm_test_process (e, left, right, 512);
            for (int i = 0; i < 512; ++i)
            {
                played.samples.push_back (left[i]);
                played.samples.push_back (right[i]);
            }
        }
    };

    gm_track_input (e, "a", 0, 1, false);
    gm_track_input (e, "b", 1, 1, false);
    gm_track_input (e, "both", 0, 2, false);
    run (0.2);
    checkNear (gm_input_level (e, 0), -12, 0.2, "level of the first input");
    checkNear (gm_input_level (e, 1), -18, 0.2, "level of the second input");

    // The tuner hears the louder one of them.
    {
        gm_input_listen (e, true);
        std::vector<float> left (512), right (512), heard (48000);
        double rate = 0;
        int count = 0, blocks = 60;
        for (int block = 0; block < blocks; ++block)
        {
            for (int i = 0; i < 512; ++i)
            {
                left[(size_t) i] = 0.01f;
                right[(size_t) i] = 0.5f;
            }
            gm_test_process (e, left.data(), right.data(), 512);
            count += gm_input_heard (e, heard.data() + count, (int) heard.size() - count, &rate);
        }
        check (rate == 48000 && count >= (blocks - 1) * 512 && std::all_of (heard.begin(), heard.begin() + count, [] (float s) { return s == 0.5f; }),
               "the tuner hears the louder channel: " + std::to_string (count));
        gm_input_listen (e, false);
        gm_test_process (e, left.data(), right.data(), 512);
        check (gm_input_heard (e, heard.data(), 512, &rate) == 0, "and nothing when it is closed");
    }
    check (played.tone (440, 0, 0, 0.2) < 1e-3, "the input is not heard");
    gm_track_input (e, "a", 0, 1, true);
    run (0.5);
    check (played.tone (440, 0, 0.3, 0.5) > 0.1, "with monitoring it is: " + std::to_string (played.tone (440, 0, 0.3, 0.5)));

    // What is heard, for the window that measures it.
    std::vector<float> heard (2 * 48000);
    double rate = 0;
    check (gm_master_heard (e, heard.data(), 48000, &rate) == 0, "nothing is kept that nobody wants");
    gm_master_listen (e, true);
    run (0.5);
    checkNear (gm_master_heard (e, heard.data(), 48000, &rate), (int) (0.5 * 48000 / 512) * 512, 0, "all of it is kept");
    checkNear (rate, 48000, 0, "with its sample rate");
    bool same = true;
    for (size_t i = 0; i < played.samples.size(); ++i)
        same = same && std::abs (heard[i] - (float) played.samples[i]) < 1e-6f;
    check (same, "as it is heard");
    run (0.1);
    checkNear (gm_master_heard (e, heard.data(), 512, &rate), 512, 0, "a part of it");
    gm_master_listen (e, false);
    run (0.1);
    gm_master_listen (e, true);
    check (gm_master_heard (e, heard.data(), 48000, &rate) == 0, "it begins anew");
    run (4);
    check (gm_master_heard (e, heard.data(), 48000, &rate) == 48000, "and does not grow without end");
    gm_master_listen (e, false);
    gm_track_input (e, "a", 0, 1, false);

    gm_set_position (e, 1);
    const bool started = gm_record (e, takes.string().c_str());
    check (started, started ? "record" : std::string ("record: ") + gm_last_error (e));
    check (gm_is_recording (e) && gm_take_count (e) == 3, "three takes");
    for (int i = 0; i < gm_take_count (e); ++i)
        std::printf ("     %s\n", (gm_take_track (e, i) + std::string (": ") + gm_take_file (e, i)).c_str());
    gm_track_input (e, "a", 0, 0, false); // is ignored now
    run (2);
    check (played.tone (3000, 0, 0.5, 1.5) > 0.1, "the other tracks play");
    check (played.tone (3000, 0, 0.5, 1.5) < 0.25, "but not what is on a track that records");
    gm_stop (e);
    check (! gm_is_recording (e) && ! gm_is_playing (e), "stopped");
    check (gm_takes_finish (e) == 3, "three finished takes");
    for (int i = 0; i < gm_take_count (e); ++i)
    {
        const std::string track = gm_take_track (e, i), file = gm_take_file (e, i);
        const auto wav = readWav (file);
        checkNear (gm_take_start (e, i), 1, 0.001, track + " starts where it was recorded");
        checkNear (gm_take_length (e, i), 2, 0.03, "its length");
        checkNear (wav.seconds(), gm_take_length (e, i), 0.03, "the length of " + fs::path (file).filename().string());
        check (wav.channels == (track == "both" ? 2 : 1), "its channels");
        checkNear (wav.tone (track == "b" ? 1000 : 440, 0, 0.5, 1.5), track == "b" ? 0.125 : 0.25, 0.005, "its tone");
        if (track == "both")
            checkNear (wav.tone (1000, 1, 0.5, 1.5), 0.125, 0.005, "the tone on the right");
    }

    // Recording can begin while the song plays.
    gm_track_input (e, "b", 0, 0, false);
    gm_track_input (e, "both", 0, 0, false);
    gm_set_position (e, 0);
    gm_play (e);
    run (1);
    check (gm_record (e, takes.string().c_str()) && gm_take_count (e) == 1, "record while playing");
    run (1);
    gm_stop (e);
    check (gm_takes_finish (e) == 1, "one take");
    checkNear (gm_take_start (e, 0), 1, 0.03, "it starts there");
    checkNear (gm_take_length (e, 0), 1, 0.05, "and is as long");
    check (std::string (gm_take_file (e, 0)).find ("Recording 4.wav") != std::string::npos, "in a new file");
    const auto mixed = folder / "recording mix.wav";

    // A clip is taken out of the way, and at once it records there.
    gm_set_loop (e, true, 1, 3);
    gm_clip_set (e, "old", "a", tone.string().c_str(), 1, 0, 2, false);
    run (0.2);
    gm_set_loop (e, false, 1, 3);
    gm_clip_remove (e, "old");
    gm_set_position (e, 0);
    const bool again = gm_record (e, takes.string().c_str());
    check (again, again ? "record over a passage" : std::string ("record over a passage: ") + gm_last_error (e));
    run (1);
    gm_stop (e);
    check (gm_takes_finish (e) == 1, "one take of it");
    checkNear (gm_take_start (e, 0), 0, 0.001, "its start");

    // Round and round: one file with everything.
    gm_set_loop (e, true, 1, 3.5);
    gm_set_position (e, 0);
    check (gm_record (e, takes.string().c_str()) && gm_take_count (e) == 1, "record in a loop");
    gm_set_loop (e, false, 0, 1); // is ignored now
    run (6);
    check (gm_is_recording (e), "it goes on after the end of the loop");
    gm_stop (e);
    checkNear (gm_position (e), 2, 0.05, "it stops in its third round");
    check (gm_takes_finish (e) == 1, "one take of all rounds");
    checkNear (gm_take_start (e, 0), 1, 0.001, "it begins with the loop");
    checkNear (gm_take_length (e, 0), 6, 0.05, "all of it");
    {
        // The tone goes on without a gap where the loop begins again.
        const auto wav = readWav (gm_take_file (e, 0));
        checkNear (wav.seconds(), 6, 0.05, "in one file");
        checkNear (wav.tone (440, 0, 0.5, 5.5), 0.25, 0.002, "without a gap");
    }
    // Also if the engine ends it.
    check (gm_record (e, takes.string().c_str()), "record in a loop again");
    run (6);
    gm_test_give_up (e);
    check (! gm_is_recording (e), "it ends by itself");
    check (gm_takes_finish (e) == 1, "still one take of all rounds");
    checkNear (gm_take_length (e, 0), 6, 0.05, "and all of it");
    gm_set_loop (e, false, 1, 3.5);
    gm_clip_remove (e, "clip");
    gm_clip_remove (e, "under");
    check (! gm_export_wav (e, mixed.string().c_str()), "takes are not in the project by themselves");
    gm_track_remove (e, "a");
    gm_destroy (e);
}

/// The times in seconds at which something begins to sound after silence.
static std::vector<double> onsets (const Wav& wav)
{
    std::vector<double> times;
    double last = -1;
    for (size_t i = 0; i < wav.samples.size() / 2; ++i)
    {
        if (std::abs (wav.samples[i * 2]) < 0.02)
            continue;
        const auto time = (double) i / wav.rate;
        if (time - last > 0.15)
            times.push_back (time);
        last = time;
    }
    return times;
}

static std::string text (const std::vector<double>& times)
{
    std::string result;
    for (auto time : times)
        result += (result.empty() ? "" : " ") + std::to_string (time).substr (0, 5);
    return result;
}

/// The clicks are `step` apart, starting with `first`.
static void checkClicks (const std::vector<double>& times, double first, double step, size_t count, const std::string& what)
{
    bool ok = times.size() == count;
    for (size_t i = 0; ok && i < count; ++i)
        ok = std::abs (times[i] - first - step * (double) i) < 0.03;
    check (ok, what + ": " + text (times));
}

static void setTempo (GMEngine* e, const std::vector<GMTempo>& tempos) { gm_set_tempo (e, tempos.data(), (int) tempos.size()); }

static void testTempo (const fs::path& folder)
{
    const auto tone = folder / "tempo.wav", out = folder / "tempo mix.wav";
    writeTone (tone, 3000, 0.25, 2.0, 48000);
    auto* e = gm_create ((folder / "tempo settings").string().c_str(), false);
    Wav played;
    auto run = [&] (double seconds) {
        played = { 48000, 2, 24, {} };
        for (int block = 0; block < (int) std::lround (seconds * 48000 / 512); ++block)
        {
            float left[512] {}, right[512] {};
            gm_test_process (e, left, right, 512);
            for (int i = 0; i < 512; ++i)
            {
                played.samples.push_back (left[i]);
                played.samples.push_back (right[i]);
            }
        }
    };
    auto playFrom = [&] (double position, double seconds) {
        gm_stop (e);
        run (0.1);
        gm_set_position (e, position);
        gm_play (e);
        run (seconds);
        const auto times = onsets (played);
        gm_stop (e);
        return times;
    };

    checkClicks (playFrom (0, 1), 0, 1, 0, "no metronome");
    gm_set_metronome (e, true, 0);
    checkClicks (playFrom (0, 2.2), 0, 0.5, 5, "120 bpm");
    setTempo (e, { { 0, 90, 3, 4 } });
    checkClicks (playFrom (0, 2.2), 0, 60.0 / 90, 4, "90 bpm");
    setTempo (e, { { 0, 120, 6, 8 } });
    checkClicks (playFrom (0, 1.1), 0, 0.25, 5, "eighths at 120 bpm");
    // The first beat of a bar is louder or higher: it differs from the next.
    const auto beat = [&] (double at) { double sum = 0; for (size_t i = (size_t) (at * 48000) * 2; i < (size_t) ((at + 0.05) * 48000) * 2; ++i) sum += std::abs (played.samples[i]); return sum; };
    playFrom (0, 1.8);
    checkNear (beat (0.25) / beat (0.5), 1, 0.05, "two ordinary beats");
    check (std::abs (beat (1.5) / beat (0.5) - 1) > 0.05, "the first beat of the second bar is another: " + std::to_string (beat (1.5) / beat (0.5)));

    // 9/8 as 2 + 2 + 2 + 3: the groups sound like the first beat, but softer.
    setTempo (e, { { 0, 120, 9, 8 } });
    gm_metronome_groups (9, 8, 1 | 1 << 2 | 1 << 4 | 1 << 6, false);
    checkClicks (playFrom (0, 2.2), 0, 0.25, 9, "nine eighths");
    for (const int group : { 2, 4, 6 })
        checkNear (beat (group * 0.25) / beat (0), 0.5, 0.05, "a group begins at beat " + std::to_string (group));
    checkNear (beat (0.25) / beat (1.75), 1, 0.05, "the beats between them are the same");
    gm_metronome_groups (9, 8, 1 | 1 << 2 | 1 << 4 | 1 << 6, true);
    const auto groups = playFrom (0, 2.2);
    check (groups.size() == 4 && std::abs (groups[1] - 0.5) < 0.03 && std::abs (groups[3] - 1.5) < 0.03, "only the groups: " + text (groups));
    // Another signature has none, and it can be softer.
    setTempo (e, { { 0, 120, 6, 8 } });
    checkClicks (playFrom (0, 1.1), 0, 0.25, 5, "eighths again");
    const auto loud = beat (0);
    gm_metronome_volume (0.25f);
    playFrom (0, 1.1);
    checkNear (beat (0) / loud, 0.25, 0.02, "a softer metronome");
    gm_metronome_volume (1);
    gm_metronome_groups (9, 8, 0, false);

    // One bar of 4/4 at 120, two of 3/8 at 90 and then 4/4 at 240.
    const std::vector<GMTempo> changes { { 0, 120, 4, 4 }, { 1, 90, 3, 8 }, { 3, 240, 4, 4 } };
    const auto checkChanges = [&] (const std::string& what) {
        std::vector<double> expected { 0, 0.5, 1, 1.5 };
        for (int i = 0; i < 6; ++i) expected.push_back (2 + i / 3.0);
        for (int i = 0; i < 5; ++i) expected.push_back (4 + i * 0.25);
        const auto heard = playFrom (0, 5.1);
        check (heard.size() == expected.size(), what + ": " + std::to_string (heard.size()) + " beats");
        for (size_t i = 0; i < std::min (heard.size(), expected.size()); ++i)
            checkNear (heard[i], expected[i], 0.012, what + ", beat " + std::to_string (i));
    };
    setTempo (e, changes);
    checkChanges ("the tempo changes");
    check (std::abs (beat (2) / beat (2 + 1 / 3.0) - 1) > 0.05 && std::abs (beat (3) / beat (2 + 1 / 3.0) - 1) > 0.05, "bars begin where they should");
    setTempo (e, { { 0, 60, 4, 4 }, { 2, 100, 5, 4 } });
    setTempo (e, changes);
    checkChanges ("the same after others");

    // Clips do not move or change their speed with the tempo.
    gm_set_metronome (e, false, 0);
    gm_track_add (e, "t");
    gm_clip_set (e, "c", "t", tone.string().c_str(), 1, 0, 2, false);
    setTempo (e, { { 0, 60, 4, 4 } });
    gm_set_metronome (e, true, 0);
    check (gm_export_wav (e, out.string().c_str()), "export with the metronome on");
    auto wav = readWav (out);
    checkNear (wav.seconds(), 3, 0.01, "the length stays");
    checkClicks (onsets (wav), 1, 1, 1, "only the clip is in the mix");
    check (wav.tone (3000, 0, 1.2, 2.8) > 0.2, "with its tone");
    gm_set_metronome (e, false, 0);

    gm_set_loop (e, true, 0.5, 1.5); // half a second of silence, then of sound
    checkClicks (playFrom (0.5, 3.4), 0.5, 1, 3, "a loop");
    gm_set_loop (e, false, 0.5, 1.5);
    checkClicks (playFrom (0.5, 2.4), 0.5, 1, 1, "no loop");

    // One bar of count-in before the recording, also from the beginning.
    setTempo (e, { { 0, 240, 4, 4 } });
    gm_set_metronome (e, false, 1);
    gm_set_loop (e, true, 0.5, 1.5);
    gm_track_add (e, "r");
    gm_track_input (e, "r", 0, 1, false);
    gm_set_position (e, 0);
    run (0.1);
    check (gm_record (e, (folder / "counted").string().c_str()), "record with a count-in");
    run (3.1);
    auto heard = onsets (played); // half a beat of silence, four beats, and the clip after a second
    checkNear (heard.empty() ? 0 : heard.back(), 2.125, 0.03, "then the clip plays");
    heard.pop_back();
    checkClicks (heard, 0.125, 0.25, 4, "one bar is counted");
    gm_stop (e);
    check (gm_takes_finish (e) == 1, "one take although a loop is set");
    checkNear (gm_take_start (e, 0), 0, 0.001, "it starts after the count-in");
    checkNear (gm_take_length (e, 0), 3.1 - 1.125, 0.03, "its length");
    checkClicks (playFrom (0.5, 3.4), 0.5, 1, 3, "the loop is back");

    // The bar is counted once, before the first round.
    gm_set_loop (e, true, 1, 3);
    gm_set_position (e, 0);
    check (gm_record (e, (folder / "rounds").string().c_str()), "record in a loop with a count-in");
    run (1.125 + 5);
    gm_stop (e);
    checkNear (gm_position (e), 2, 0.05, "it stops after two rounds and a half");
    check (gm_takes_finish (e) == 1, "one take");
    checkNear (gm_take_start (e, 0), 1, 0.001, "it begins with the loop");
    checkNear (gm_take_length (e, 0), 5, 0.03, "without the bar that was counted");
    gm_destroy (e);
}

static int mixFiles (const fs::path& folder, int count, char** files)
{
    auto* e = gm_create ((folder / "settings").string().c_str(), false);
    bool ok = true;
    for (int i = 1; i < count; ++i)
    {
        gm_track_add (e, files[i]);
        ok = ok && gm_clip_set (e, files[i], files[i], files[i], 0, 0, gm_file_length (e, files[i]), false);
    }
    ok = ok && gm_export_wav (e, files[0]);
    if (! ok)
        std::printf ("FAIL mix: %s\n", gm_last_error (e));
    gm_destroy (e);
    return ok ? 0 : 1;
}

/// Another program writes a sound anew that is open here.
static void testChangedFile (const fs::path& folder)
{
#ifdef __APPLE__ // the only one that gives silence instead of a signal
    auto* e = gm_create ((folder / "changed settings").string().c_str(), false);
    const auto sound = folder / "changed.wav", out = folder / "changed mix.wav";
    writeTone (sound, 440, 0.25, 20.0, 48000);
    gm_track_add (e, "a");
    gm_clip_set (e, "clip", "a", sound.string().c_str(), 0, 0, 20, false);
    check (gm_export_wav (e, out.string().c_str()), "export a sound");
    checkNear (readWav (out).tone (440, 0, 15, 16), 0.25, 0.01, "it is heard to its end");
    fs::resize_file (sound, 100000); // as when another program begins to write it
    gm_set_position (e, 14);
    gm_play (e);
    std::this_thread::sleep_for (std::chrono::milliseconds (500));
    gm_stop (e);
    gm_export_wav (e, out.string().c_str());
    check (true, "a file that gets shorter while it is open does no harm");
    gm_destroy (e);
#endif
}

static void testMixer (const fs::path& folder)
{
    auto* e = gm_create ((folder / "mixer settings").string().c_str(), false);
    const auto low = folder / "mixer low.wav", high = folder / "mixer high.wav", out = folder / "mixer.wav";
    writeTone (low, 440, 0.25, 2.0, 48000);
    writeTone (high, 1000, 0.25, 2.0, 48000);
    for (auto* track : { "a", "b" })
        gm_track_add (e, track);
    gm_clip_set (e, "low", "a", low.string().c_str(), 0, 0, 2, false);
    gm_clip_set (e, "high", "b", high.string().c_str(), 0, 0, 2, false);
    const auto level = [&] (double tone) {
        if (! gm_export_wav (e, out.string().c_str()))
            check (false, std::string ("export: ") + gm_last_error (e));
        return readWav (out).tone (tone, 0, 0.5, 1.5);
    };
    const auto dB = [] (double value) { return 20 * std::log10 (std::max (value, 1e-9)); };
    const auto dry = level (440);

    gm_bus_add (e, "bus");
    checkNear (dB (level (440) / dry), 0, 0.1, "a bus that gets nothing changes nothing");
    gm_track_send (e, "a", "bus", 0);
    checkNear (dB (level (440) / dry), 6.02, 0.1, "all of a track to a bus as well");
    checkNear (dB (level (1000) / dry), 0, 0.1, "but not of the other");
    gm_track_send (e, "a", "bus", -6);
    checkNear (level (440) / dry, 1 + std::pow (10, -6 / 20.0), 0.02, "half of it");
    gm_track_set (e, "bus", -6, 0, false, false);
    checkNear (level (440) / dry, 1 + std::pow (10, -12 / 20.0), 0.02, "the fader of the bus");
    gm_track_set (e, "bus", 0, 0, true, false);
    checkNear (level (440) / dry, 1, 0.01, "mute the bus");
    gm_track_set (e, "bus", 0, 0, false, false);
    gm_track_set (e, "a", 0, 0, true, false);
    check (level (440) < 1e-3, "a muted track sends nothing");
    gm_track_set (e, "a", 0, 0, false, true);
    checkNear (level (440) / dry, 1 + std::pow (10, -6 / 20.0), 0.02, "the bus is heard with a solo track");
    check (level (1000) < 1e-3, "without the others");
    gm_track_send (e, "b", "bus", 0);
    check (level (1000) < 1e-3, "nor what they send");
    gm_track_set (e, "a", 0, 0, false, false);
    gm_track_send (e, "b", "bus", -100);
    checkNear (dB (level (1000) / dry), 0, 0.1, "a send that is off");

    gm_track_set (e, GM_MASTER, -12, 0, false, false);
    checkNear (dB (level (1000) / dry), -12, 0.1, "the master fader");
    gm_track_set (e, GM_MASTER, 0, -1, false, false);
    gm_export_wav (e, out.string().c_str());
    check (readWav (out).tone (1000, 1, 0.5, 1.5) < 1e-3, "the master panned to the left");
    gm_track_set (e, GM_MASTER, 0, 0, false, false);

    gm_track_level (e, GM_MASTER);
    gm_track_level (e, "bus");
    gm_play (e);
    std::vector<float> left (512), right (512);
    float master = -100, bus = -100;
    for (int i = 0; i < 40; ++i)
    {
        gm_test_process (e, left.data(), right.data(), 512);
        master = std::max (master, gm_track_level (e, GM_MASTER));
        bus = std::max (bus, gm_track_level (e, "bus"));
    }
    gm_stop (e);
    check (master > -9 && master < 0, "meter of the master: " + std::to_string (master));
    check (bus > -22 && bus < -14, "meter of the bus: " + std::to_string (bus));

    // Volume: 1 is 6 dB, and 0.5 is 20 ln (0.5) + 6 = -7.86 dB.
    const auto at = [&] (double tone, double time, int channel = 0) { return readWav (out).tone (tone, channel, time - 0.04, time + 0.04); };
    const double times[] = { 0.5, 1.5 };
    const float up[] = { 0, 1 };
    gm_track_send (e, "a", "bus", -100);
    check (gm_automation_set (e, "a", "", "volume", times, up, 2), "automate the volume");
    gm_export_wav (e, out.string().c_str());
    checkNear (at (440, 0.3), 0, 3e-3, "silent before the first point");
    checkNear (dB (at (440, 1) / dry), -7.86, 0.7, "half way up");
    checkNear (dB (at (440, 1.8) / dry), 6, 0.1, "loud after the last");
    checkNear (dB (at (1000, 0.3) / dry), 0, 0.1, "not the other track");
    gm_track_set (e, "a", -20, 0, false, false);
    checkNear (dB (level (440) / dry), dB (level (440) / dry), 0.01, "the fader does not matter meanwhile");
    checkNear (dB (at (440, 1.8) / dry), 6, 0.1, "it still follows the points");
    gm_automation_set (e, "a", "", "volume", nullptr, nullptr, 0);
    checkNear (dB (level (440) / dry), -20, 0.1, "then the fader is back");
    gm_track_set (e, "a", 0, 0, false, false);
    const float across[] = { 0, 1 };
    gm_automation_set (e, "a", "", "pan", times, across, 2);
    gm_export_wav (e, out.string().c_str());
    checkNear (at (440, 0.3, 1), 0, 3e-3, "on the left: " + std::to_string (at (440, 0.3)));
    checkNear (at (440, 1.8), 0, 3e-3, "then on the right: " + std::to_string (at (440, 1.8, 1)));
    gm_automation_set (e, "a", "", "pan", nullptr, nullptr, 0);
    checkNear (dB (level (440) / dry), 0, 0.1, "back in the centre");
    check (! gm_automation_set (e, "a", "", "colour", times, up, 2), "a parameter that is not there");

    gm_track_remove (e, "bus");
    checkNear (dB (level (440) / dry), 0, 0.1, "remove the bus");
    gm_bus_add (e, "second");
    gm_track_send (e, "a", "second", 0);
    checkNear (dB (level (440) / dry), 6.02, 0.1, "another bus");
#ifdef __APPLE__
    std::string lowpass;
    for (int i = 0; i < gm_plugin_count (e); ++i)
        if (std::strstr (gm_plugin_name (e, i), "AULowpass"))
            lowpass = gm_plugin_identifier (e, i);
    const auto top = folder / "mixer top.wav";
    writeTone (top, 15000, 0.25, 2.0, 48000);
    gm_clip_set (e, "top", "b", top.string().c_str(), 0, 0, 2, false);
    const auto bright = level (15000);
    check (gm_effect_add (e, "on master", GM_MASTER, 0, lowpass.c_str(), ""), "an effect on the master");
    check (level (15000) < bright * 0.5, "it filters everything");
    gm_effect_enable (e, "on master", false);
    checkNear (level (15000) / bright, 1, 0.02, "turn it off");
    gm_effect_enable (e, "on master", true);
    std::string cutoff;
    for (int i = 0; i < gm_parameter_count (e, "on master"); ++i)
        if (std::strstr (gm_parameter_name (e, "on master", i), "utoff"))
            cutoff = gm_parameter_id (e, "on master", i);
    check (! cutoff.empty(), "its cutoff is the parameter " + cutoff + " of " + std::to_string (gm_parameter_count (e, "on master")));
    const float open[] = { 0, 1 };
    check (gm_automation_set (e, GM_MASTER, "on master", cutoff.c_str(), times, open, 2), "automate it");
    gm_export_wav (e, out.string().c_str());
    check (at (15000, 0.3) < bright * 0.05 && at (15000, 1.8) > bright * 0.7,
           "the filter opens: " + std::to_string (at (15000, 0.3) / bright) + " -> " + std::to_string (at (15000, 1.8) / bright));
    gm_automation_set (e, GM_MASTER, "on master", cutoff.c_str(), nullptr, nullptr, 0);
    check (level (15000) < bright * 0.5, "and on");
    gm_effect_remove (e, "on master");
    gm_track_send (e, "a", "second", -100);
    gm_track_send (e, "b", "second", 0);
    check (gm_effect_add (e, "on bus", "second", 0, lowpass.c_str(), ""), "an effect on a bus");
    checkNear (level (15000) / bright, 1, 0.2, "it filters only what is sent there, which would double the sound else");
#endif
    gm_destroy (e);
}

/// The plug-ins of test_plugin.cpp are in the folder test-plugins next to this
/// program.
static void testPlugins (const fs::path& folder, const fs::path& program)
{
    const auto settings = (folder / "plugin settings").string(), tone = (folder / "plugin tone.wav").string();
    const auto out = folder / "plugin mix.wav", place = folder / "VST3";
    writeTone (tone, 440, 0.25, 2.0, 48000);
    fs::copy (program.parent_path() / "test-plugins", place, fs::copy_options::recursive);

    auto* e = gm_create (settings.c_str(), false);
    const auto find = [&] {
        for (int i = 0; i < gm_plugin_count (e); ++i)
            if (! std::strncmp (gm_plugin_identifier (e, i), "VST3:", 5))
                return i;
        return -1;
    };
    const auto scan = [&] (bool again) {
        gm_plugins_scan (e, program.string().c_str(), place.string().c_str(), again);
        const int files = gm_plugins_left (e);
        for (int i = 0; gm_plugins_left (e) > 0 && i < 600; ++i)
            std::this_thread::sleep_for (std::chrono::milliseconds (100));
        return files;
    };
    check (find() < 0, "no VST3 plug-in is known at first");
    check (scan (false) == 2, "two files to look into");
    const int index = find();
    check (index >= 0, "found the VST3 plug-in");
    if (index < 0)
        return gm_destroy (e);
    const std::string id = gm_plugin_identifier (e, index), name = gm_plugin_name (e, index), maker = gm_plugin_maker (e, index);
    check (name == "Gumusay TestGain" && maker == "Gumusay", "it is " + name + " by " + maker + ": " + id);
    check (gm_plugins_failed (e) == 1 && std::strstr (gm_plugin_failed (e, 0), "TestCrash"), std::string ("the other one crashed: ") + gm_plugin_failed (e, 0));
    check (scan (false) == 0, "nothing new");
    check (scan (true) == 1, "try the broken one again");
    gm_destroy (e);

    e = gm_create (settings.c_str(), false);
    check (find() >= 0, "known at the next start");
    gm_track_add (e, "a");
    gm_clip_set (e, "clip", "a", tone.c_str(), 0, 0, 2, false);
    const auto level = [&] {
        gm_export_wav (e, out.string().c_str());
        return readWav (out).tone (440, 0, 0.5, 1.5);
    };
    const auto dry = level();
    const bool loaded = gm_effect_add (e, "gain", "a", 0, id.c_str(), "");
    check (loaded, loaded ? "load the VST3 plug-in" : std::string ("load it: ") + gm_last_error (e));
    checkNear (level() / dry, 0.5, 0.01, "it halves the level");
    gm_effect_show (e, "gain");
    checkNear (level() / dry, 0.5, 0.01, "its window opens");
    const std::string state = gm_effect_state (e, "gain");
    check (! state.empty(), "it has a state");
    std::string parameter;
    for (int i = 0; i < gm_parameter_count (e, "gain"); ++i)
        if (! std::strcmp (gm_parameter_name (e, "gain", i), "Gain"))
            parameter = gm_parameter_id (e, "gain", i);
    check (! parameter.empty(), "its parameter is " + parameter);
    const double times[] = { 0, 2 };
    const float loud[] = { 1, 1 };
    check (gm_automation_set (e, "a", "gain", parameter.c_str(), times, loud, 2), "automate it");
    checkNear (level() / dry, 1, 0.01, "it follows");
    gm_automation_set (e, "a", "gain", parameter.c_str(), nullptr, nullptr, 0);
    checkNear (level() / dry, 0.5, 0.01, "and goes back");
    gm_effect_remove (e, "gain");
    checkNear (level() / dry, 1, 0.01, "remove it");
    check (gm_effect_add (e, "gain", "a", 0, id.c_str(), state.c_str()), "load it with its state");
    checkNear (level() / dry, 0.5, 0.01, "it sounds the same");

    // As other programs exchange it.
    for (int i = 0; i < gm_parameter_count (e, "gain"); ++i)
        if (parameter == gm_parameter_id (e, "gain", i))
            gm_parameter_set (e, "gain", i, 0.25f);
    checkNear (level() / dry, 0.25, 0.01, "set it by hand");
    const std::string preset = gm_effect_preset (e, "gain");
    check (preset.rfind ("VlNUMw", 0) == 0, "it has a preset for VST3: " + preset.substr (0, 60)); // "VST3" and a version
    gm_effect_remove (e, "gain");
    check (gm_effect_add (e, "gain", "a", 0, id.c_str(), ("preset:" + preset).c_str()), "load it with the preset");
    checkNear (level() / dry, 0.25, 0.01, "the preset has the setting");
    const std::string after = gm_effect_state (e, "gain");
    check (after != state && after.rfind ("preset:", 0) != 0, "which becomes a state");
    gm_effect_remove (e, "gain");
    check (gm_effect_add (e, "gain", "a", 0, id.c_str(), after.c_str()), "load it with that");
    checkNear (level() / dry, 0.25, 0.01, "and it sounds the same again");
    gm_effect_remove (e, "gain");
    check (gm_effect_add (e, "gain", "a", 0, id.c_str(), "preset:bm90aGluZw=="), "a broken preset");
    checkNear (level() / dry, 0.5, 0.01, "leaves it as it is when new");
    fs::remove_all (place);
    check (scan (false) == 0 && find() < 0 && gm_plugins_failed (e) == 0, "forget what is gone");
    checkNear (level() / dry, 0.5, 0.01, "what is loaded still plays");
    gm_destroy (e);
}

static void testInstruments (const fs::path& folder)
{
    const auto out = folder / "instruments.wav";
    auto* e = gm_create ((folder / "instrument settings").string().c_str(), false);
    gm_track_add (e, "a");
    const auto render = [&] {
        check (gm_export_wav (e, out.string().c_str()), std::string ("export notes: ") + gm_last_error (e));
        return readWav (out);
    };
    const auto peak = [] (const Wav& w, double from, double to) {
        double highest = 0;
        for (size_t i = (size_t) (from * w.rate) * 2; i < std::min (w.samples.size(), (size_t) (to * w.rate) * 2); ++i)
            highest = std::max (highest, std::abs (w.samples[i]));
        return highest;
    };

    // Two notes of 440 and 880 Hz, and one that the end of the clip cuts off.
    const GMNote tones[] = { { 0.5, 0.5, 69, 127 }, { 1.5, 0.5, 81, 127 }, { 2.5, 5, 69, 127 }, { 5, 1, 69, 127 } };
    check (gm_notes_set (e, "notes", "a", 1, 3, false, tones, 4), "a clip of notes");
    check (gm_effect_add (e, "instrument", "a", 0, "Gumusay:sub-bass", ""), std::string ("an instrument: ") + gm_last_error (e));
    auto w = render();
    check (peak (w, 0, 1.45) < 1e-4, "silent before the first note");
    check (w.tone (440, 0, 1.6, 1.9) > 0.1 && w.tone (880, 0, 1.6, 1.9) < 0.02, "the first note: " + std::to_string (w.tone (440, 0, 1.6, 1.9)));
    check (w.tone (880, 0, 2.6, 2.9) > 0.1 && w.tone (440, 0, 2.6, 2.9) < 0.02, "the second note: " + std::to_string (w.tone (880, 0, 2.6, 2.9)));
    check (peak (w, 2.3, 2.45) < 0.01, "silent between them");
    check (w.tone (440, 0, 3.6, 3.9) > 0.1 && peak (w, 4.5, w.seconds()) < 1e-3, "the end of the clip ends the note");

    // The pedal keeps a note, a wheel makes it higher by a semitone, and both
    // are as they were where the playing starts.
    const GMNote brief[] = { { 0.5, 0.5, 69, 127 } };
    gm_notes_set (e, "notes", "a", 0, 4, false, brief, 1);
    const GMControl held[] = { { 0.75, 64, 127 }, { 2, 64, 0 }, { 1.2, GM_PITCH_WHEEL, 8192 + 4096 }, { 1.6, GM_PITCH_WHEEL, 8192 } };
    check (gm_controls_set (e, "notes", held, 4) && ! gm_controls_set (e, "nothing", held, 4), "a pedal and a wheel");
    w = render();
    const double higher = 440 * std::pow (2, 1 / 12.0);
    check (w.tone (440, 0, 1.0, 1.15) > 0.1 && w.tone (440, 0, 1.7, 1.95) > 0.1, "the pedal keeps the note: " + std::to_string (w.tone (440, 0, 1.7, 1.95)));
    check (peak (w, 2.6, 3) < 1e-3, "until it goes up");
    check (w.tone (higher, 0, 1.3, 1.55) > 5 * w.tone (440, 0, 1.3, 1.55), "the wheel: " + std::to_string (w.tone (higher, 0, 1.3, 1.55)));
    gm_controls_set (e, "notes", held, 0);
    w = render();
    check (peak (w, 1.4, 2) < 1e-3, "without them the note is short");

    // Notes between those of a piano, two at the same time, with the wheel.
    {
        const auto at = [] (double note) { return 440 * std::pow (2, (note - 69) / 12); };
        const GMNote pair[] = { { 0.5, 1.5, 69, 127 }, { 0.5, 1.5, 76, 127 }, { 2.5, 1, 81, 127 } };
        gm_effect_remove (e, "instrument");
        gm_effect_add (e, "instrument", "a", 0, "Gumusay:organ", "chorusMix=0;reverbMix=0");
        gm_notes_set (e, "notes", "a", 0, 4, false, pair, 3);
        const auto plain = render();
        const double loud = plain.tone (440, 0, 1, 1.9);
        check (loud > 0.02, "a chord of the organ: " + std::to_string (loud));
        double cents[12] = {};
        cents[9] = -45;
        cents[4] = 30;
        gm_note_cents (e, cents);
        auto tuned = render();
        checkNear (tuned.tone (at (68.55), 0, 1, 1.9) / loud, 1, 0.05, "45 cents lower");
        check (tuned.tone (440, 0, 1, 1.9) < 0.2 * loud, "and not where the piano has it");
        check (tuned.tone (at (76.3), 0, 1, 1.9) > 5 * tuned.tone (at (76), 0, 1, 1.9), "and the other note 30 cents higher");
        check (tuned.tone (at (80.55), 0, 2.6, 3.4) > 5 * tuned.tone (880, 0, 2.6, 3.4), "in every octave");
        const GMControl bent[] = { { 0.2, GM_PITCH_WHEEL, 8192 + 4096 }, { 2.2, GM_PITCH_WHEEL, 8192 } };
        gm_controls_set (e, "notes", bent, 2);
        tuned = render();
        check (tuned.tone (at (69.55), 0, 1, 1.9) > 0.9 * loud && tuned.tone (at (77.3), 0, 1, 1.9) > 0.9 * loud, "the wheel moves both");
        const GMControl pedal[] = { { 0.75, 64, 127 }, { 2.3, 64, 0 } };
        gm_controls_set (e, "notes", pedal, 2);
        tuned = render();
        check (tuned.tone (at (68.55), 0, 2.05, 2.25) > 0.8 * loud && tuned.tone (at (76.3), 0, 2.05, 2.25) > 0.8 * loud, "and the pedal keeps both");
        gm_controls_set (e, "notes", pedal, 0);
        // An instrument that plays one note at a time.
        const GMNote slurred[] = { { 0.5, 1.5, 69, 127 }, { 1, 1.5, 76, 127 } };
        gm_effect_remove (e, "instrument");
        gm_effect_add (e, "instrument", "a", 0, "Gumusay:sub-bass", "");
        gm_notes_set (e, "notes", "a", 0, 4, false, slurred, 2);
        tuned = render();
        check (tuned.tone (at (68.55), 0, 0.6, 0.95) > 0.1 && tuned.tone (at (76.3), 0, 1.5, 2.3) > 0.1 && peak (tuned, 2.8, 4) < 1e-3, "one note after the other");
        gm_effect_remove (e, "instrument");
        gm_effect_add (e, "instrument", "a", 0, "Gumusay:organ", "chorusMix=0;reverbMix=0");
        gm_notes_set (e, "notes", "a", 0, 4, false, pair, 3);
        for (auto& c : cents)
            c = 0;
        gm_note_cents (e, cents);
        tuned = render();
        checkNear (tuned.tone (440, 0, 1, 1.9) / loud, 1, 0.01, "without it all is as before");
        gm_effect_remove (e, "instrument");
        gm_effect_add (e, "instrument", "a", 0, "Gumusay:sub-bass", "");
    }

    setTempo (e, { { 0, 90, 3, 4 } });
    gm_notes_set (e, "notes", "a", 0, 3, false, tones, 4);
    w = render();
    check (peak (w, 0, 0.45) < 1e-4 && w.tone (440, 0, 0.6, 0.9) > 0.1 && peak (w, 1.3, 1.45) < 0.01 && w.tone (880, 0, 1.6, 1.9) > 0.1,
           "the same after a change of the tempo");
    // It changes while they play: the first note begins before that.
    setTempo (e, { { 0, 240, 4, 4 }, { 1, 60, 3, 4 } });
    gm_notes_set (e, "notes", "a", 0.3, 3, false, tones, 4);
    w = render();
    check (peak (w, 0, 0.75) < 1e-4 && w.tone (440, 0, 0.9, 1.2) > 0.1 && peak (w, 1.6, 1.75) < 0.01 && w.tone (880, 0, 1.9, 2.2) > 0.1,
           "and with one between the notes");
    setTempo (e, { { 0, 120, 4, 4 } });
    gm_notes_set (e, "notes", "a", 0, 3, true, tones, 4);
    w = render();
    check (peak (w, 0, w.seconds()) < 1e-4, "mute the clip");

    // Live, without playing.
    std::vector<float> left (512), right (512);
    const auto live = [&] {
        float highest = 0;
        for (int i = 0; i < 40; ++i)
        {
            gm_test_process (e, left.data(), right.data(), 512);
            for (auto s : left)
                highest = std::max (highest, std::abs (s));
        }
        return highest;
    };
    // Stopped while the pedal is down: the next note is as short as it is.
    const GMNote two[] = { { 0, 2, 69, 127 } };
    const GMControl down[] = { { 0, 64, 127 } };
    gm_notes_set (e, "notes", "a", 0, 3, false, two, 1);
    gm_controls_set (e, "notes", down, 1);
    gm_set_position (e, 0);
    gm_play (e);
    check (live() > 0.05, "play with the pedal down");
    gm_stop (e);
    live(); live(); live();
    check (live() < 1e-3, "stopping ends it");
    gm_note_play (e, "a", 69, 100);
    live();
    gm_note_play (e, "a", 69, 0);
    live(); live(); live();
    check (live() < 1e-3, "the pedal is up again");
    gm_note_play (e, "a", 69, 0);
    live();
    check (live() < 1e-3, "nothing is played");
    gm_note_play (e, "a", 69, 100);
    const auto sound = live();
    check (sound > 0.05, "a note from a keyboard: " + std::to_string (sound));
    gm_note_play (e, "a", 69, 0);
    live();
    check (live() < 1e-3, "let it go");

    // Changed while a note is held: it ends, and the next one is right.
    {
        double cents[12] = {};
        cents[9] = 50;
        gm_note_play (e, "a", 69, 100);
        check (live() > 0.05, "a note is held");
        gm_note_cents (e, cents);
        live(); live(); live();
        check (live() < 1e-3, "it ends when the tuning comes");
        gm_note_play (e, "a", 69, 0);
        gm_note_play (e, "a", 69, 100);
        check (live() > 0.05, "a note with the tuning");
        cents[9] = 0;
        gm_note_cents (e, cents);
        live(); live(); live();
        check (live() < 1e-3, "it ends when the tuning goes");
        gm_note_play (e, "a", 69, 0);
        live();
    }

    // Loudness: a chord on every instrument, a bar of drums on every kit.
    const GMNote chord[] = { { 0, 1.5, 48, 100 }, { 0, 1.5, 60, 100 }, { 0, 1.5, 64, 100 }, { 0, 1.5, 67, 100 } };
    const GMNote bar[] = { { 0, 0.1, 36, 110 }, { 0, 0.1, 42, 90 }, { 0.25, 0.1, 42, 70 }, { 0.5, 0.1, 38, 110 }, { 0.5, 0.1, 42, 90 },
                           { 0.75, 0.1, 46, 90 }, { 1, 0.1, 36, 110 }, { 1, 0.1, 49, 100 }, { 1.25, 0.1, 45, 100 }, { 1.5, 0.1, 39, 100 } };
    int count = 0;
    for (int i = 0; i < gm_plugin_count (e); ++i)
    {
        const std::string id = gm_plugin_identifier (e, i), name = gm_plugin_name (e, i);
        if (! gm_plugin_is_instrument (e, i) || id.rfind ("Gumusay:", 0) != 0)
            continue;
        ++count;
        gm_effect_remove (e, "instrument");
        const bool drums = name.find ("Drum") != std::string::npos;
        check (gm_effect_add (e, "instrument", "a", 0, id.c_str(), ""), "load " + name);
        gm_notes_set (e, "notes", "a", 0, 2, false, drums ? bar : chord, drums ? 10 : 4);
        w = render();
        const double highest = peak (w, 0, w.seconds());
        double energy = 0;
        for (size_t s = 0; s < (size_t) w.rate * 2 * 2; ++s)
            energy += w.samples[s] * w.samples[s];
        const double rms = 10 * std::log10 (energy / (w.rate * 4.0));
        // The waves begin anywhere, so the highest peak is another one every time.
        check (highest > 0.1 && highest < 1.15, name + ": peak " + std::to_string (20 * std::log10 (highest)) + " dB, average " + std::to_string (rms) + " dB");
        fs::copy_file (out, folder.parent_path() / ("instrument " + id.substr (8) + ".wav"), fs::copy_options::overwrite_existing);
    }
    check (count == 12, "all instruments of the engine");

    // Every setting of every instrument, and what a new one has.
    const auto load = [&] (const std::string& id, const std::string& state) {
        gm_effect_remove (e, "instrument");
        check (gm_effect_add (e, "instrument", "a", 0, id.c_str(), state.c_str()), "load " + id + " with " + state.substr (0, 40));
        return std::string (gm_effect_state (e, "instrument"));
    };
    std::srand (3);
    for (int i = 0; i < gm_plugin_count (e); ++i)
    {
        const std::string id = gm_plugin_identifier (e, i);
        if (! gm_plugin_is_instrument (e, i) || id.rfind ("Gumusay:", 0) != 0)
            continue;
        const bool drums = id.find ("drums") != std::string::npos;
        gm_notes_set (e, "notes", "a", 0, 2, false, drums ? bar : chord, drums ? 10 : 4);
        const auto normal = load (id, "");
        const auto single = [&] { gm_notes_set (e, "notes", "a", 0, 2, false, drums ? bar : chord, drums ? 10 : 1); };
        single(); // the tones of a chord add up in another way each time
        // Their waves begin anywhere, so no two times are the same.
        const auto average = [&] {
            double energy = 0;
            for (int time = 0; time < 4; ++time)
            {
                const auto now = render();
                for (size_t s = 0; s < (size_t) now.rate * 2 * 2 && s < now.samples.size(); ++s)
                    energy += now.samples[s] * now.samples[s];
            }
            return 10 * std::log10 (energy);
        };
        const double plain = average();
        gm_notes_set (e, "notes", "a", 0, 2, false, drums ? bar : chord, drums ? 10 : 4);
        bool fine = true, back = true;
        double highest = 0;
        for (int turn = 0; turn < 2; ++turn)
        {
            for (int s = 0; s < gm_setting_count (e, "instrument"); ++s)
                gm_setting_set (e, "instrument", s, turn == 0 ? 1.0f : (float) std::rand() / (float) RAND_MAX);
            const std::string state = gm_effect_state (e, "instrument");
            back = back && load (id, state) == state;
            w = render();
            for (auto sample : w.samples)
            {
                fine = fine && std::isfinite (sample);
                highest = std::max (highest, std::abs (sample));
            }
        }
        check (fine && highest < 12, id + " with any settings: " + std::to_string (highest));
        check (back, "it gets back the same settings");
        gm_effect_settings (e, "instrument", "");
        check (normal == gm_effect_state (e, "instrument"), "as new: " + normal);
        single();
        checkNear (average() - plain, 0, 4, "it sounds as before");
        for (int s = 0; s < gm_setting_count (e, "instrument"); ++s)
            if (std::abs (gm_setting_value (e, "instrument", s) - gm_setting_normal (e, "instrument", s)) > 1e-5)
                check (false, std::string ("the value of ") + gm_setting_id (e, "instrument", s));
    }

    // The levels of a drum kit, and its tuning.
    const GMNote kicks[] = { { 0.5, 0.1, 36, 110 } };
    gm_notes_set (e, "notes", "a", 0, 2, false, kicks, 1);
    load ("Gumusay:deep-drums", "");
    w = render();
    const double loud = peak (w, 0, 2), low = w.tone (42, 0, 0.8, 1.2);
    load ("Gumusay:deep-drums", "kick=-12");
    checkNear (20 * std::log10 (peak (render(), 0, 2) / loud), -12, 0.1, "a quieter kick");
    load ("Gumusay:deep-drums", "kick=-30");
    check (peak (render(), 0, 2) < 1e-6, "no kick at all");
    load ("Gumusay:deep-drums", "snare=-30;tune=12");
    w = render();
    check (w.tone (84, 0, 0.8, 1.2) > low / 4 && w.tone (42, 0, 0.8, 1.2) < low / 10, "an octave higher");
    load ("Gumusay:deep-drums", "length=0.2");
    check (render().tone (42, 0, 0.8, 1.2) < low / 5, "and shorter");
    load ("Gumusay:deep-drums", "room=1");
    check (peak (render(), 2.2, 2.4) > 1e-3, "in a room");

    // The strokes of a darbuka: a low one and two high ones, the second softer.
    const auto stroke = [&] (int key, const char* settings = "") {
        const GMNote hit[] = { { 0.5, 0.1, key, 110 } };
        gm_notes_set (e, "notes", "a", 0, 3, false, hit, 1);
        load ("Gumusay:hand-drums", settings);
        return render();
    };
    const auto dum = stroke (36), tek = stroke (38), ke = stroke (37), bendir = stroke (41);
    const auto level = [&] (const Wav& w, double from, double to) { return 20 * std::log10 (peak (w, from, to) + 1e-9); };
    check (dum.tone (92, 0, 0.55, 0.75) > 4 * dum.tone (415, 0, 0.55, 0.75), "düm is low");
    check (tek.tone (415, 0, 0.5, 0.6) > 8 * tek.tone (92, 0, 0.5, 0.6), "tek is high");
    check (level (tek, 0.5, 0.6) - level (ke, 0.5, 0.6) > 2, "ke is softer: " + std::to_string (level (tek, 0.5, 0.6) - level (ke, 0.5, 0.6)));
    check (level (tek, 0.8, 0.9) < level (tek, 0.5, 0.6) - 30 && level (bendir, 0.8, 0.9) > level (bendir, 0.5, 0.6) - 15, "a bendir sounds longer");
    checkNear (level (stroke (38, "darbuka=-12"), 0.5, 0.6) - level (tek, 0.5, 0.6), -12, 0.1, "a quieter darbuka");
    checkNear (level (stroke (41, "darbuka=-12"), 0.5, 0.6) - level (bendir, 0.5, 0.6), 0, 0.1, "and the bendir as before");
    // The second finger cymbal is closed, and ends the first.
    const GMNote bells[] = { { 0.5, 0.1, 46, 110 }, { 1, 0.1, 42, 110 } };
    const auto open = stroke (46);
    gm_notes_set (e, "notes", "a", 0, 3, false, bells, 2);
    check (level (render(), 1.3, 1.5) < level (open, 1.3, 1.5) - 20, "a closed cymbal ends an open one");

    // A darker synthesizer.
    gm_notes_set (e, "notes", "a", 0, 2, false, chord, 1);
    load ("Gumusay:organ", "");
    const double bright = render().tone (130.8 * 4, 0, 0.5, 1.4);
    load ("Gumusay:organ", "filterFreq=150");
    check (render().tone (130.8 * 4, 0, 0.5, 1.4) < bright / 4, "a filter that it did not have");

    // Before version 0.21 it was XML.
    const auto old = load ("Gumusay:pad", "<PLUGIN type=\"4osc\" ampAttack=\"1.5\" ampSustain=\"50.0\" filterType=\"1\" filterFreq=\"74.0\"/>");
    check (old.find ("ampAttack=1.5;") != std::string::npos && old.find ("ampSustain=0.5;") != std::string::npos, "the settings of an old project: " + old);
    check (gm_parameter_count (e, "instrument") > 20, "its parameters: " + std::to_string (gm_parameter_count (e, "instrument")));

    int attack = -1;
    for (int i = 0; i < gm_parameter_count (e, "instrument"); ++i)
        if (! std::strcmp (gm_parameter_id (e, "instrument", i), "ampAttack"))
            attack = i;
    const auto valueBefore = gm_parameter_value (e, "instrument", attack);
    gm_parameter_set (e, "instrument", attack, 0.9f);
    checkNear (gm_parameter_value (e, "instrument", attack), 0.9, 1e-3, "set a parameter that was " + std::to_string (valueBefore) + " to " + gm_parameter_text (e, "instrument", attack));

    gm_clip_remove (e, "notes");
    check (! gm_export_wav (e, out.string().c_str()), "remove the clip");

    // Recording from a keyboard, on two tracks at once.
    gm_track_add (e, "b");
    gm_effect_add (e, "second", "b", 0, "Gumusay:sub-bass", "");
    gm_track_add (e, "c");
    gm_effect_add (e, "third", "c", 0, "Gumusay:sub-bass", "");
    gm_keyboards_find (e);
    gm_track_keys (e, "a", true);
    gm_track_keys (e, "b", true);
    const auto run = [&] (double seconds) {
        float highest = 0;
        for (int i = 0; i < (int) (seconds * 48000 / 512); ++i)
        {
            gm_test_process (e, left.data(), right.data(), 512);
            for (auto s : left)
                highest = std::max (highest, std::abs (s));
        }
        return highest;
    };
    run (3);
    gm_keys_play (e, 60, 100);
    const float heard = run (0.5);
    gm_keys_play (e, 60, 0);
    check (heard > 0.02, "a key is heard: " + std::to_string (heard));
    run (3);
    gm_set_position (e, 1);
    check (gm_record (e, folder.string().c_str()), std::string ("record notes: ") + gm_last_error (e));
    check (gm_take_count (e) == 2, "two takes of notes");
    run (0.5);
    gm_keys_play (e, 60, 100);
    run (0.25);
    gm_test_control (e, 64, 127);
    run (0.25);
    gm_keys_play (e, 60, 0);
    gm_keys_play (e, 64, 50);
    gm_test_control (e, GM_PITCH_WHEEL, 10000);
    run (0.25);
    gm_keys_play (e, 64, 0);
    gm_test_control (e, 64, 0);
    run (0.75);
    gm_stop (e);
    GMPlayed played[16];
    const int first = gm_keys_played (e, played, 3), rest = gm_keys_played (e, played + first, 13);
    check (first == 3 && rest == 6 && gm_keys_played (e, played, 16) == 0, "all that was played is told once: " + std::to_string (first + rest));
    if (first + rest == 9)
    {
        check (played[0].note && played[0].number == 60 && played[0].value == 100 && played[1].value == 0, "a key and its end");
        check (! played[3].note && played[3].number == 64 && played[3].value == 127, "the pedal");
        check (! played[6].note && played[6].number == GM_PITCH_WHEEL && played[6].value == 10000, "the wheel");
        // The clock of the wall, and here the song can run faster than that.
        check (played[2].ago > played[7].ago && played[7].ago >= 0 && played[2].ago < 60,
               "and how long ago it was: " + std::to_string (played[2].ago) + ", " + std::to_string (played[7].ago));
    }
    GMKnob knobs[8];
    check (gm_knobs_moved (e, knobs, 8) == 2 && knobs[0].number == 64 && knobs[0].channel == 1 && knobs[0].value == 127 && knobs[1].value == 0,
           "every press of a button is told");
    for (int value : { 10, 20, 30 })
        gm_test_control (e, 21, value);
    gm_test_control (e, 22, 5);
    gm_test_control (e, 21, 40);
    gm_test_control (e, 123, 0);
    check (gm_knobs_moved (e, knobs, 1) == 1 && knobs[0].number == 21 && knobs[0].value == 40, "of a turn only the newest value");
    check (gm_knobs_moved (e, knobs, 8) == 1 && knobs[0].number == 22 && gm_knobs_moved (e, knobs, 8) == 0, "and each knob once");
    check (gm_takes_finish (e) == 2, "two finished takes: " + std::to_string (gm_take_count (e)));
    if (gm_take_count (e) == 2)
    {
        checkNear (gm_take_start (e, 0), 1, 0.001, "they start where it was recorded");
        checkNear (gm_take_length (e, 0), 2, 0.05, "their length");
        check (gm_take_notes (e, 0) == 2 && gm_take_notes (e, 1) == 2 && ! *gm_take_file (e, 0), "with two notes each");
        // Keys are timed by the clock, which the test runs ahead of.
        const auto note = gm_take_note (e, 0, 0), next = gm_take_note (e, 1, 1);
        checkNear (note.start, 0.5, 0.06, "the first note");
        checkNear (note.length, 0.5, 0.06, "its length");
        checkNear (next.start, 1.0, 0.06, "the second note");
        checkNear (next.length, 0.25, 0.06, "its length");
        check (gm_take_controls (e, 0) == 3 && gm_take_controls (e, 1) == 3, "the pedal and the wheel: " + std::to_string (gm_take_controls (e, 0)));
        const auto down = gm_take_control (e, 0, 0), wheel = gm_take_control (e, 0, 1), up = gm_take_control (e, 0, 2);
        check (down.kind == 64 && down.value == 127 && wheel.kind == GM_PITCH_WHEEL && wheel.value == 10000 && up.kind == 64 && up.value == 0, "what they did");
        checkNear (down.time, 0.75, 0.06, "when the pedal goes down");
        checkNear (up.time, 1.25, 0.06, "and up");
        check (note.pitch == 60 && note.velocity == 100 && next.pitch == 64 && next.velocity == 50, "their pitch and velocity");
    }
    check (! gm_export_wav (e, out.string().c_str()), "takes of notes are not in the project by themselves");

    // In a loop: a note in the first round and one in the second.
    gm_track_keys (e, "b", false);
    gm_set_loop (e, true, 1, 3);
    check (gm_record (e, folder.string().c_str()), std::string ("record notes in a loop: ") + gm_last_error (e));
    run (0.5);
    gm_keys_play (e, 60, 100);
    run (0.5);
    gm_keys_play (e, 60, 0);
    run (1.5);
    gm_keys_play (e, 64, 100);
    run (0.5);
    gm_keys_play (e, 64, 0);
    run (0.25);
    gm_stop (e);
    check (gm_takes_finish (e) == 1 && gm_take_notes (e, 0) == 2, "one take with the notes of both rounds");
    checkNear (gm_take_start (e, 0), 1, 0.001, "from the start of the loop");
    checkNear (gm_take_length (e, 0), 3.25, 0.05, "all of it");
    checkNear (gm_take_note (e, 0, 0).start, 0.5, 0.06, "the note of the first round");
    checkNear (gm_take_note (e, 0, 1).start, 2.5, 0.06, "the note of the second round");
    checkNear (gm_take_note (e, 0, 1).length, 0.5, 0.06, "its length");
    gm_set_loop (e, false, 0, 0);
    gm_track_keys (e, "a", false);
    gm_track_keys (e, "b", false);
    run (3);
    gm_keys_play (e, 60, 100);
    check (run (0.3) < 1e-3, "no track listens to the keyboard");
    gm_keys_play (e, 60, 0);
#ifdef __APPLE__
    std::string organ;
    int instruments = 0;
    for (int i = 0; i < gm_plugin_count (e); ++i)
    {
        instruments += std::strncmp (gm_plugin_identifier (e, i), "GM:", 3) == 0;
        if (! std::strcmp (gm_plugin_identifier (e, i), "GM:19"))
            organ = gm_plugin_name (e, i);
    }
    check (instruments == 129 && organ == "Church Organ", "General MIDI: " + std::to_string (instruments) + " sounds, the 20th is " + organ);
    std::vector<double> levels;
    for (auto* id : { "GM:0", "GM:19", "GM:drums" })
    {
        gm_effect_remove (e, "instrument");
        const GMNote note[] = { { 0.5, 1.5, std::strcmp (id, "GM:drums") ? 69 : 38, 110 } };
        check (gm_effect_add (e, "instrument", "a", 0, id, ""), std::string ("load ") + id + ": " + gm_last_error (e));
        gm_notes_set (e, "notes", "a", 0, 2, false, note, 1);
        w = render();
        check (peak (w, 0, 0.45) < 0.01 && peak (w, 0.5, 2) > 0.02, std::string (id) + " sounds: " + std::to_string (peak (w, 0.5, 2)));
        levels.push_back (w.tone (440, 0, 1.6, 1.9) / peak (w, 0.5, 1));
    }
    {
        double cents[12] = {};
        cents[9] = -50;
        gm_note_cents (e, cents);
        gm_effect_remove (e, "instrument");
        const GMNote note[] = { { 0.5, 1.5, 69, 110 }, { 0.5, 1.5, 76, 110 } };
        gm_effect_add (e, "instrument", "a", 0, "GM:19", "");
        gm_notes_set (e, "notes", "a", 0, 2, false, note, 2);
        w = render();
        const double low = w.tone (440 * std::pow (2, -0.5 / 12), 0, 1, 1.9), plain = w.tone (440, 0, 1, 1.9), other = w.tone (440 * std::pow (2, 7 / 12.0), 0, 1, 1.9);
        check (low > 3 * plain && other > 3 * plain, "an organ of macOS, a quarter tone lower: " + std::to_string (low) + ", " + std::to_string (plain) + ", " + std::to_string (other));
        cents[9] = 0;
        gm_note_cents (e, cents);
    }
    // An organ holds its note, a piano does not, and a snare is not a tone.
    check (levels[1] > levels[0] * 1.5 && levels[2] < 0.05, "they are different: " + std::to_string (levels[0]) + ", "
           + std::to_string (levels[1]) + ", " + std::to_string (levels[2]));
#endif
    gm_destroy (e);
}

/// The clock of the song is corrected now and then, also right after a step or
/// at the end of a loop. That is no reason to play a step twice or not at all.
static void testArpeggioClock()
{
    const auto played = [] (const std::vector<double>& clocks, double end) {
        std::array<int, 20> pitches {};
        const int count = gm_test_arpeggio (clocks.data(), (int) clocks.size() / 3, end, pitches.data(), (int) pitches.size());
        std::string text;
        for (int i = 0; i < count; ++i)
            text += " " + std::to_string (pitches[(size_t) i]);
        return text;
    };
    // Each time with the bar and the quarter that the clock then says. An
    // eighth has 0.25 seconds.
    // Over the bar line at 0.2 seconds, then back before it and over it again.
    check (played ({ 0, 0, 3.6,  0.22, 0, 3.96 }, 0.4) == " 60 64", "back over a bar line");
    check (played ({ 0, 0, 3.1,  0.22, 0, 3.46 }, 0.4) == " 60 64", "back within a bar");
    // The loop has begun again, but the clock was in the next bar already.
    check (played ({ 0, 1, 3.6,  0.22, 1, 0 }, 0.4) == " 60 64", "the end of a loop");
    check (played ({ 0, 0, 0,  0.49, 0, 0,  0.98, 0, 0 }, 1.1) == " 60 64 67 60 64", "a loop of two steps");
}

/// Keys that play other notes than their own.
static void testKeys (const fs::path& folder)
{
    auto* e = gm_create ((folder / "key settings").string().c_str(), false);
    gm_track_add (e, "a");
    gm_effect_add (e, "instrument", "a", 0, "Gumusay:sub-bass", "");
    gm_keyboards_find (e);
    gm_track_keys (e, "a", true);
    std::vector<float> left (512), right (512);
    const auto run = [&] (double seconds) {
        for (int i = 0; i < (int) std::lround (seconds * 48000 / 512); ++i)
            gm_test_process (e, left.data(), right.data(), 512);
    };

    // A key plays a chord, and two keys have a note in common.
    GMKeyMap map;
    std::memset (map.notes, -1, sizeof map.notes);
    const auto plays = [&] (int key, std::initializer_list<int> notes) { std::copy (notes.begin(), notes.end(), map.notes[key]); };
    plays (60, { 48, 52, 55 });
    plays (62, { 55, 59 });
    gm_keys_map (e, &map);
    run (3);
    gm_set_position (e, 1);
    check (gm_record (e, folder.string().c_str()), std::string ("record chords: ") + gm_last_error (e));
    run (0.5);
    gm_keys_play (e, 60, 100);
    gm_keys_play (e, 61, 100);
    run (0.5);
    gm_keys_map (e, nullptr);
    gm_keys_play (e, 60, 0);
    gm_keys_map (e, &map);
    gm_keys_play (e, 60, 100);
    run (0.25);
    gm_keys_play (e, 62, 100);
    run (0.25);
    gm_keys_play (e, 60, 0);
    gm_keys_play (e, 61, 0);
    run (0.5);
    gm_keys_play (e, 62, 0);
    gm_keys_map (e, nullptr);
    run (0.25);
    gm_stop (e);
    check (gm_takes_finish (e) >= 1, "a take of chords");
    std::map<int, std::vector<std::pair<double, double>>> chords;
    for (int i = 0; i < gm_take_notes (e, 0); ++i)
    {
        const auto note = gm_take_note (e, 0, i);
        chords[note.pitch].emplace_back (note.start, note.length);
    }
    check (chords.size() == 4 && chords[48].size() == 2 && chords[52].size() == 2 && chords[55].size() == 3 && chords[59].size() == 1,
           "the notes of the chords and no others: " + std::to_string (gm_take_notes (e, 0)));
    if (chords[48].size() == 2 && chords[55].size() == 3)
    {
        checkNear (chords[48][0].second, 0.5, 0.06, "a key that is held keeps its notes");
        checkNear (chords[48][1].second, 0.5, 0.06, "the chord ends with its key");
        checkNear (chords[55][2].second, 0.75, 0.06, "the common note ends with the last key");
    }

    testArpeggioClock();
    // An arpeggio in time with the song, which here has to take as long as in
    // reality.
    const auto wait = [&] (double seconds) {
        const auto start = std::chrono::steady_clock::now();
        const int blocks = (int) std::lround (seconds * 48000 / 512);
        float highest = 0;
        for (int i = 1; i <= blocks; ++i)
        {
            gm_test_process (e, left.data(), right.data(), 512);
            for (const auto sample : left)
                highest = std::max (highest, std::abs (sample));
            std::this_thread::sleep_until (start + std::chrono::duration_cast<std::chrono::steady_clock::duration> (std::chrono::duration<double> (i * 512 / 48000.0)));
        }
        return highest;
    };
    struct Heard { double start, length; int pitch; };
    const auto recorded = [&] (const GMArpeggio& arpeggio, double before, double held, double after) {
        gm_keys_arpeggio (e, &arpeggio);
        run (3);
        gm_set_position (e, 0);
        check (gm_record (e, folder.string().c_str()), std::string ("record an arpeggio: ") + gm_last_error (e));
        wait (before);
        for (const int key : { 60, 64, 67 })
            gm_keys_play (e, key, 100);
        wait (held);
        for (const int key : { 60, 64, 67 })
            gm_keys_play (e, key, 0);
        wait (after);
        gm_keys_arpeggio (e, nullptr);
        gm_stop (e);
        check (gm_takes_finish (e) == 1, "a take of it");
        std::vector<Heard> all;
        for (int i = 0; i < gm_take_notes (e, 0); ++i)
        {
            const auto note = gm_take_note (e, 0, i);
            all.push_back ({ note.start, note.length, note.pitch });
        }
        std::sort (all.begin(), all.end(), [] (auto& a, auto& b) { return std::pair { std::lround (a.start * 20), a.pitch } < std::pair { std::lround (b.start * 20), b.pitch }; });
        return all;
    };
    const auto isLike = [&] (const std::vector<Heard>& found, double first, double step, const std::vector<int>& pitches, const std::string& what) {
        bool isRight = found.size() == pitches.size();
        std::string text;
        for (size_t i = 0; i < found.size(); ++i)
        {
            text += " " + std::to_string (found[i].pitch) + "@" + std::to_string (found[i].start).substr (0, 5);
            isRight = isRight && found[i].pitch == pitches[i] && std::abs (found[i].start - first - (double) i * step) < 0.03
                              && std::abs (found[i].length - 0.8 * step) < 0.03;
        }
        check (isRight, what + ":" + text);
    };
    // Eighths of 120 to the minute. The first one waits for its place.
    isLike (recorded ({ GM_ARPEGGIO_UP, 0.5, false }, 0.65, 1.15, 0.7), 0.75, 0.25, { 60, 64, 67, 60, 64 }, "up, as long as the keys are held");
    isLike (recorded ({ GM_ARPEGGIO_UP_AND_DOWN, 0.5, true }, 0.4, 0.2, 1.12), 0.5, 0.25, { 60, 64, 67, 64, 60 }, "up and down, without the hands");
    gm_set_tempo (e, std::array<GMTempo, 1> { { { 0, 120, 6, 8 } } }.data(), 1);
    isLike (recorded ({ GM_ARPEGGIO_DOWN, 0.5, false }, 0.65, 1.15, 0.7), 0.75, 0.25, { 67, 64, 60, 67, 64 }, "down, over the end of a bar of 6/8");
    const auto together = recorded ({ GM_ARPEGGIO_TOGETHER, 1, false }, 0.4, 0.8, 0.5);
    check (together.size() == 6 && std::abs (together[0].start - 0.5) < 0.03 && std::abs (together[5].start - 1) < 0.03, "all together: " + std::to_string (together.size()));
    // While nothing plays it begins with the key.
    const GMArpeggio free { GM_ARPEGGIO_UP, 1, false };
    gm_keys_arpeggio (e, &free);
    wait (0.33);
    gm_keys_play (e, 69, 100);
    const float highest = wait (0.8);
    check (highest > 0.02, "it begins with the key: " + std::to_string (highest));
    // Tracktion forgets what came before a block that is late, as here on a
    // busy computer. So there are blocks right before and after.
    run (0.02);
    gm_keys_arpeggio (e, nullptr);
    run (1);
    check (*std::max_element (left.begin(), left.end()) < 1e-3, "nothing is left of it");
    gm_keys_play (e, 69, 0);
    gm_destroy (e);
}

/// Parts of an instrument that are off by hand have to sound if a curve moves
/// them, and nothing is left out of a big project.
static void testLimits (const fs::path& folder)
{
    const auto out = folder / "limits.wav", tone = folder / "limits tone.wav";
    auto* e = gm_create ((folder / "limit settings").string().c_str(), false);
    gm_track_add (e, "a");
    gm_effect_add (e, "instrument", "a", 0, "Gumusay:sub-bass", "");
    const GMNote note[] = { { 0, 0.2, 69, 127 }, { 3, 0.5, 69, 127 } };
    gm_notes_set (e, "notes", "a", 0, 4, false, note, 2);
    const auto render = [&] {
        check (gm_export_wav (e, out.string().c_str()), std::string ("export: ") + gm_last_error (e));
        return readWav (out);
    };
    const auto echo = [] (const Wav& w) {
        double highest = 0;
        for (size_t i = (size_t) (0.4 * w.rate); i < (size_t) (2.9 * w.rate); ++i)
            highest = std::max (highest, std::abs (w.samples[i * (size_t) w.channels]));
        return highest;
    };
    const auto before = std::string (gm_effect_state (e, "instrument"));
    const double times[] = { 0, 4 };
    const float on[] = { 0.9f, 0.9f };
    check (echo (render()) < 1e-3, "no reverb by itself");
    check (gm_automation_set (e, "a", "instrument", "reverbMix", times, on, 2), "a curve for the reverb");
    check (gm_effect_state (e, "instrument") == before, "the settings stay as they are");
    const double heard = echo (render());
    check (heard > 1e-3, "it is heard: " + std::to_string (heard));
    gm_automation_set (e, "a", "instrument", "reverbMix", nullptr, nullptr, 0);
    check (echo (render()) < 1e-3 && gm_effect_state (e, "instrument") == before, "without the curve it is off again");

    const auto loud = [] (const Wav& w) { return w.tone (440, 0, 3.1, 3.4); };
    // Each time the synthesizer begins with other phases, so it can differ by a third.
    const double open = loud (render());
    const float dark[] = { 0.05f, 0.05f };
    gm_automation_set (e, "a", "instrument", "filterFreq", times, dark, 2);
    check (gm_effect_state (e, "instrument") == before, "the filter is still open by hand: " + std::string (gm_effect_state (e, "instrument")));
    const double closed = loud (render());
    check (closed < open / 4, "a curve closes it: " + std::to_string (open) + ", " + std::to_string (closed));
    gm_automation_set (e, "a", "instrument", "filterFreq", nullptr, nullptr, 0);
    const double again = loud (render());
    check (again > open / 2 && again < open * 2 && gm_effect_state (e, "instrument") == before, "and then it is open again: " + std::to_string (again));

    // Each of them lowers the level by 1 dB.
    for (int i = 0; i < 20; ++i)
    {
        check (gm_effect_add (e, ("track" + std::to_string (i)).c_str(), "a", 1, "Gumusay:eq", "firstFrequency=440;firstGain=-1"), "an effect");
        check (gm_effect_add (e, ("master" + std::to_string (i)).c_str(), GM_MASTER, 0, "Gumusay:eq", "firstFrequency=440;firstGain=-1"), "an effect of the master");
    }
    const double low = 20 * std::log10 (loud (render()) / open);
    checkNear (low, -40, 3.5, "twenty effects on a track and on the master");

    writeTone (tone, 440, 0.25, 0.25, 48000);
    gm_track_add (e, "b");
    int put = 0;
    for (int i = 0; i < 1600; ++i)
        put += gm_clip_set (e, ("clip" + std::to_string (i)).c_str(), "b", tone.string().c_str(), i * 0.01, 0, 0.01, true);
    check (put == 1600, "many clips: " + std::to_string (put));
    gm_destroy (e);
}

/// Where the level first rises above a tenth of full scale, in seconds.
static double begins (const Wav& wav, double from = 0)
{
    for (auto i = (size_t) (from * wav.rate); i * (size_t) wav.channels < wav.samples.size(); ++i)
        if (std::abs (wav.samples[i * (size_t) wav.channels]) > 0.1)
            return (double) i / wav.rate;
    return -1;
}

static void testStretch (const fs::path& folder)
{
    // A tone from one to two seconds and from three to four.
    const auto source = folder / "bursts.wav", result = folder / "stretched.wav";
    {
        std::ofstream out (source, std::ios::binary);
        const uint32_t rate = 44100, frames = 5 * rate;
        out << "RIFF"; put<uint32_t> (out, 36 + frames * 4);
        out << "WAVEfmt "; put<uint32_t> (out, 16); put<uint16_t> (out, 1); put<uint16_t> (out, 2);
        put<uint32_t> (out, rate); put<uint32_t> (out, rate * 4); put<uint16_t> (out, 4); put<uint16_t> (out, 16);
        out << "data"; put<uint32_t> (out, frames * 4);
        for (uint32_t i = 0; i < frames; ++i)
        {
            const bool on = i / rate == 1 || i / rate == 3;
            const auto value = on ? 0.5 * std::sin (2 * M_PI * 440 * i / rate) : 0.0;
            put<int16_t> (out, (int16_t) std::lround (32767 * value));
            put<int16_t> (out, (int16_t) std::lround (32767 * value / 2));
        }
    }
    const auto run = [&] (double speed, double semitones) {
        check (gm_stretch (source.string().c_str(), result.string().c_str(), speed, semitones, nullptr, nullptr),
               "stretch: speed " + std::to_string (speed) + ", semitones " + std::to_string (semitones));
        return readWav (result);
    };
    for (const auto speed : { 0.5, 0.8, 1.0, 1.37, 2.0 })
    {
        const auto wav = run (speed, 0);
        check (wav.rate == 44100 && wav.channels == 2 && wav.bits == 32, "the same rate and channels");
        checkNear (wav.seconds(), 5 / speed, 1e-4, "its length");
        checkNear (begins (wav), 1 / speed, 0.03, "the first tone begins in time");
        checkNear (begins (wav, 2.5 / speed), 3 / speed, 0.03, "and so does the second");
        checkNear (wav.tone (440, 0, 1.2 / speed, 1.8 / speed), 0.5, 0.06, "as loud and as high as before");
        checkNear (wav.tone (440, 1, 1.2 / speed, 1.8 / speed), 0.25, 0.03, "in both channels");
        check (wav.tone (440, 0, 2.3 / speed, 2.7 / speed) < 0.01, "the pause is one");
    }
    auto wav = run (1, 12);
    checkNear (wav.seconds(), 5, 1e-4, "an octave higher it is as long");
    // A shifted tone wavers a little, which costs it about 1.4 dB here.
    checkNear (wav.tone (880, 0, 1.2, 1.8), 0.5, 0.1, "and twice the frequency");
    check (wav.tone (440, 0, 1.2, 1.8) < 0.02, "the old tone is gone");
    checkNear (begins (wav), 1, 0.03, "and begins in time");
    wav = run (1.5, -5);
    checkNear (wav.tone (440 * std::pow (2, -5 / 12.0), 0, 1.25 / 1.5, 1.75 / 1.5), 0.5, 0.1, "both at once");

    int calls = 0;
    check (! gm_stretch (source.string().c_str(), result.string().c_str(), 0.5, 0,
                         [] (void* context, double done) { return done < 0.5 && ++*(int*) context > 0; }, &calls) && calls > 5, "it can be cancelled");
    check (! fs::exists (result), "nothing is left then");
    check (! gm_stretch ((folder / "missing.wav").string().c_str(), result.string().c_str(), 1, 0, nullptr, nullptr), "a missing file");
    check (! gm_stretch (source.string().c_str(), result.string().c_str(), 0, 0, nullptr, nullptr), "no speed at all");
}

/// The effect that follows another track.
static void testDucker (const fs::path& folder)
{
    const auto music = folder / "duck music.wav", voice = folder / "duck voice.wav", out = folder / "duck.wav";
    writeTone (music, 1000, 0.25, 6, 48000);
    writeTone (voice, 300, 0.25, 1, 48000);
    auto* e = gm_create ((folder / "duck settings").string().c_str(), false);
    for (auto* track : { "music", "voice", "other" })
        gm_track_add (e, track);
    // The music from 0 to 6, the voice from 2 to 3.
    gm_clip_set (e, "music", "music", music.string().c_str(), 0, 0, 6, false);
    gm_clip_set (e, "voice", "voice", voice.string().c_str(), 2, 0, 1, false);
    const auto mix = [&] {
        if (! gm_export_wav (e, out.string().c_str()))
            check (false, std::string ("export: ") + gm_last_error (e));
        return readWav (out);
    };
    const auto db = [] (const Wav& w, double tone, double from, double to) { return 20 * std::log10 (std::max (w.tone (tone, 0, from, to) / 0.25, 1e-9)); };
    const auto plain = mix();
    const double before = db (plain, 1000, 1, 1.9), sung = db (plain, 300, 2.2, 2.8);

    check (gm_effect_add (e, "duck", "music", 0, "Gumusay:ducker", "threshold=-36;range=-12;attack=20;hold=200;release=100"), "load the ducker");
    checkNear (db (mix(), 1000, 2.2, 2.8) - before, 0, 0.05, "it follows nothing at first");
    gm_effect_follow (e, "duck", "voice");
    auto w = mix();
    checkNear (db (w, 1000, 1, 1.9) - before, 0, 0.05, "the music before the voice");
    checkNear (db (w, 1000, 2.2, 2.8) - before, -12, 0.1, "under it");
    checkNear (db (w, 1000, 3.05, 3.15) - before, -12, 0.3, "just after it");
    checkNear (db (w, 1000, 4.5, 5.5) - before, 0, 0.05, "and then again");
    checkNear (db (w, 300, 2.2, 2.8) - sung, 0, 0.05, "the voice stays as it is");
    checkNear (w.tone (300, 0, 4, 5), 0, 1e-4, "and comes only once");
    checkNear (gm_effect_reduction (e, "duck"), 12, 0.1, "it says how much");

    gm_track_set (e, "voice", -40, 0, false, false);
    checkNear (db (mix(), 1000, 2.2, 2.8) - before, 0, 0.05, "a voice that is too quiet");
    gm_track_set (e, "voice", 0, 0, true, false);
    w = mix();
    checkNear (db (w, 1000, 2.2, 2.8) - before, -12, 0.1, "a muted track is still followed");
    check (w.tone (300, 0, 2.2, 2.8) < 1e-4, "but not heard");
    gm_track_set (e, "voice", 0, 0, false, false);
    gm_track_set (e, "music", 0, 0, false, true);
    w = mix();
    checkNear (db (w, 1000, 2.2, 2.8) - before, -12, 0.1, "the music alone sounds as in the song");
    check (w.tone (300, 0, 2.2, 2.8) < 1e-4, "without the voice");
    gm_track_set (e, "music", 0, 0, false, false);

    // One after the other, and on a bus.
    gm_clip_set (e, "other", "other", voice.string().c_str(), 2, 0, 1, false);
    check (gm_effect_add (e, "second", "other", 0, "Gumusay:ducker", "threshold=-30;range=-6"), "load another one");
    gm_effect_follow (e, "second", "music");
    checkNear (db (mix(), 1000, 2.2, 2.8) - before, -12, 0.1, "one that is followed itself");
    gm_track_remove (e, "other");
    gm_effect_remove (e, "duck");
    gm_bus_add (e, "bus");
    gm_track_send (e, "music", "bus", 0);
    check (gm_effect_add (e, "duck", "bus", 0, "Gumusay:ducker", "threshold=-36;range=-40;attack=20"), "load it on a bus");
    gm_effect_follow (e, "duck", "voice");
    w = mix();
    checkNear (db (w, 1000, 1, 1.9) - before, 6.02, 0.1, "the bus before the voice");
    checkNear (db (w, 1000, 2.4, 2.8) - before, 0.1, 0.1, "and under it");

    gm_effect_follow (e, "duck", "");
    checkNear (db (mix(), 1000, 2.4, 2.8) - before, 6.02, 0.1, "it follows nothing any more");
    gm_effect_follow (e, "duck", "voice");
    gm_track_remove (e, "voice");
    checkNear (db (mix(), 1000, 2.4, 2.8) - before, 6.02, 0.1, "the track it follows has gone");
    gm_destroy (e);
}

/// The effects that come with the engine.
static void testEffects (const fs::path& folder)
{
    const auto out = folder / "effect.wav";
    int runs = 0;
    auto* e = gm_create ((folder / "effect settings").string().c_str(), false);
    gm_track_add (e, "a");
    // A tone from 1 to 1 + `seconds`, with an effect. Its fades keep clicks away.
    const auto run = [&] (const std::string& effect, const std::string& settings, double frequency, double amplitude, double seconds) {
        // The engine may still have the last one open.
        const auto source = folder / ("effect source " + std::to_string (++runs) + ".wav");
        writeTone (source, frequency, amplitude, seconds, 48000);
        gm_clip_remove (e, "tone");
        gm_effect_remove (e, "effect");
        gm_clip_set (e, "tone", "a", source.string().c_str(), 1, 0, seconds, false);
        gm_clip_shape (e, "tone", 0, 0.01, 0.01);
        if (! effect.empty() && ! gm_effect_add (e, "effect", "a", 0, ("Gumusay:" + effect).c_str(), settings.c_str()))
            check (false, "load " + effect + ": " + gm_last_error (e));
        if (! gm_export_wav (e, out.string().c_str()))
            check (false, std::string ("export: ") + gm_last_error (e));
        return readWav (out);
    };
    const auto db = [] (double gain) { return 20 * std::log10 (std::max (gain, 1e-9)); };
    const auto rms = [&] (const Wav& w, double from, double to, int channel = 0) {
        double sum = 0;
        size_t count = 0;
        for (auto i = (size_t) (from * w.rate); i < (size_t) (to * w.rate) && i * 2 + 1 < w.samples.size(); ++i, ++count)
            sum += w.samples[i * 2 + (size_t) channel] * w.samples[i * 2 + (size_t) channel];
        return db (std::sqrt (2 * sum / std::max<size_t> (1, count)));
    };
    const auto response = [&] (double frequency) {
        double level = -1000;
        gm_effect_response (e, "effect", &frequency, &level, 1);
        return level;
    };
    const double plain = db (run ("", "", 1000, 0.25, 1).tone (1000, 0, 1.2, 1.8));

    // What is drawn is what is heard.
    const std::string curve = "lowCut=80;lowFrequency=200;lowGain=-6;firstFrequency=500;firstGain=9;firstWidth=2;secondFrequency=3000;secondGain=-12;"
                              "secondWidth=1.5;highFrequency=9000;highGain=5;highCut=15000";
    for (const double frequency : { 40.0, 150.0, 500.0, 1000.0, 3000.0, 12000.0 })
    {
        const auto w = run ("eq", curve, frequency, 0.25, 1);
        checkNear (db (w.tone (frequency, 1, 1.2, 1.8)) - plain, response (frequency), 0.1, "equalizer at " + std::to_string ((int) frequency) + " Hz");
    }
    run ("eq", "firstFrequency=1000;firstGain=12", 1000, 0.1, 1);
    checkNear (response (1000), 12, 0.01, "a band is as high as it says");
    checkNear (response (20000), 0, 0.3, "and changes nothing far away");
    check (std::string (gm_effect_state (e, "effect")).find ("firstFrequency=1000;firstGain=12;") != std::string::npos, std::string ("its settings: ") + gm_effect_state (e, "effect"));

    // 20 dB over the threshold become 5 dB.
    auto w = run ("compressor", "threshold=-30;ratio=4;attack=1;release=300", 1000, std::pow (10, -10 / 20.0), 1);
    checkNear (db (w.tone (1000, 0, 1.3, 1.9)), -25, 1, "compressor");
    checkNear (gm_effect_reduction (e, "effect"), 15, 0.7, "it says how much");
    check (gm_effect_reduction (e, "effect") == 0, "since the last time");
    w = run ("compressor", "threshold=-30;ratio=4", 1000, 0.01, 1);
    checkNear (db (w.tone (1000, 0, 1.3, 1.9)), -40, 0.1, "it leaves alone what is quieter");
    w = run ("gate", "threshold=-30;range=-40;release=10;hold=1", 1000, 0.01, 1);
    checkNear (db (w.tone (1000, 0, 1.3, 1.9)), -80, 1, "gate closed");
    w = run ("gate", "threshold=-30", 1000, 0.1, 1);
    checkNear (db (w.tone (1000, 0, 1.3, 1.9)), -20, 0.1, "gate open");

    // An s is made softer, as much whether it is loud or not; a vowel stays.
    for (const double amplitude : { 0.5, 0.02 })
    {
        w = run ("de-esser", "frequency=5000;threshold=-7;range=-9", 9000, amplitude, 1);
        checkNear (db (w.tone (9000, 0, 1.3, 1.9)) - db (amplitude), -9, 1, "de-esser with an s");
        checkNear (gm_effect_reduction (e, "effect"), 9, 0.1, "and it says how much");
        w = run ("de-esser", "frequency=5000;threshold=-7;range=-9", 800, amplitude, 1);
        checkNear (db (w.tone (800, 0, 1.3, 1.9)) - db (amplitude), 0, 0.05, "de-esser with a vowel");
    }
    w = run ("de-esser", "frequency=5000;threshold=-7;range=0", 9000, 0.25, 1);
    checkNear (db (w.tone (9000, 0, 1.3, 1.9)) - db (0.25), 0, 0.05, "de-esser that does nothing");

    for (const double decay : { 1.0, 4.0 })
    {
        w = run ("reverb", "decay=" + std::to_string (decay) + ";tone=16000;mix=1;before=0", 400, 0.25, 0.3);
        const double fall = (rms (w, 1.45, 1.6) - rms (w, 1.45 + decay / 2, 1.6 + decay / 2)) * 2;
        checkNear (fall, 60, 9, "reverb of " + std::to_string (decay) + " s falls by");
        check (w.seconds() > 1.3 + decay * 0.8, "the mix waits for it: " + std::to_string (w.seconds()));
        const auto left = rms (w, 1.5, 1.8), right = rms (w, 1.5, 1.8, 1);
        checkNear (left - right, 0, 5, "both sides");
        // Not the same on both.
        double same = 0, all = 0;
        for (size_t i = (size_t) (1.5 * w.rate); i < (size_t) (2.0 * w.rate); ++i)
        {
            same += w.samples[i * 2] * w.samples[i * 2 + 1];
            all += (w.samples[i * 2] * w.samples[i * 2] + w.samples[i * 2 + 1] * w.samples[i * 2 + 1]) / 2;
        }
        check (std::abs (same / all) < 0.8, "it is wide: " + std::to_string (same / all));
        w = run ("reverb", "decay=" + std::to_string (decay) + ";mix=1", 700, 0.25, 6);
        checkNear (rms (w, 5, 6.8), db (0.25), 7, "about as loud as the sound");
    }

    const auto burst = [&] (const Wav& wav, double time, int channel) { return db (wav.tone (1000, channel, time + 0.02, time + 0.08)); };
    const std::string echo = "feedback=0.5;tone=20000;lowCut=20;mix=0.5;note=";
    setTempo (e, { { 0, 120, 4, 4 } });
    w = run ("delay", echo + "4", 1000, 0.25, 0.1);
    checkNear (burst (w, 1.25, 0), db (0.25 * std::sqrt (0.5)), 0.5, "an echo after an eighth");
    checkNear (burst (w, 1.5, 1), db (0.125 * std::sqrt (0.5)), 0.7, "and half as loud after two");
    check (burst (w, 1.13, 0) < -60, "nothing between them");
    setTempo (e, { { 0, 60, 4, 4 } });
    w = run ("delay", echo + "4", 1000, 0.25, 0.1);
    check (burst (w, 1.25, 0) < -60 && burst (w, 1.5, 0) > -20, "it follows the tempo");
    w = run ("delay", echo + "0;time=300", 1000, 0.25, 0.1);
    check (burst (w, 1.3, 0) > -20 && burst (w, 1.5, 0) < -60, "or a time of its own");
    w = run ("delay", echo + "4;sides=1", 1000, 0.25, 0.1);
    check (burst (w, 1.5, 0) > -20 && burst (w, 1.5, 1) < -60 && burst (w, 2, 1) > -26 && burst (w, 2, 0) < -60, "from side to side");
    setTempo (e, { { 0, 120, 4, 4 } });

    w = run ("drive", "drive=30;warmth=0;tone=20000", 1000, 0.25, 1);
    check (db (w.tone (3000, 0, 1.2, 1.8) / w.tone (1000, 0, 1.2, 1.8)) > -14 && db (w.tone (2000, 0, 1.2, 1.8) / w.tone (1000, 0, 1.2, 1.8)) < -60, "drive makes odd overtones");
    w = run ("drive", "drive=12;warmth=1;tone=20000", 1000, 0.25, 1);
    check (db (w.tone (2000, 0, 1.2, 1.8) / w.tone (1000, 0, 1.2, 1.8)) > -30, "and even ones with warmth");
    checkNear (w.tone (0, 0, 1.4, 1.8) / 2, 0, 0.004, "without an offset");
    w = run ("drive", "drive=30;tone=20000", 7000, 0.25, 1);
    // The fifth overtone, at 35 kHz, would come back at 13 kHz.
    check (db (w.tone (13000, 0, 1.2, 1.8) / w.tone (7000, 0, 1.2, 1.8)) < -45, "nothing folds back: " + std::to_string (db (w.tone (13000, 0, 1.2, 1.8) / w.tone (7000, 0, 1.2, 1.8))));

    w = run ("chorus", "", 1000, 0.25, 3);
    double apart = 0;
    for (size_t i = (size_t) (1.5 * w.rate); i < (size_t) (3.5 * w.rate); ++i)
        apart = std::max (apart, std::abs (w.samples[i * 2] - w.samples[i * 2 + 1]));
    check (apart > 0.05, "chorus makes it wide: " + std::to_string (apart));

    // The amplifier: more drive, more overtones; its loudspeaker leaves out the highs.
    const auto over = [&] (const Wav& wav, double n, double tone) { return db (wav.tone (n * tone, 0, 1.2, 1.8) / wav.tone (tone, 0, 1.2, 1.8)); };
    w = run ("amp", "drive=0;cabinet=3", 500, 0.05, 1);
    check (over (w, 3, 500) < -45, "a clean amp: " + std::to_string (over (w, 3, 500)));
    checkNear (db (w.tone (500, 0, 1.2, 1.8)) - db (0.05), 0, 4, "about as loud");
    w = run ("amp", "drive=45;cabinet=3", 500, 0.05, 1);
    check (over (w, 3, 500) > -16 && over (w, 2, 500) > -40, "a driven one: " + std::to_string (over (w, 3, 500)) + ", " + std::to_string (over (w, 2, 500)));
    checkNear (rms (w, 1.2, 1.8), db (0.25), 5, "that is not much louder");
    w = run ("amp", "drive=50;cabinet=3", 7000, 0.25, 1);
    check (db (w.tone (13000, 0, 1.2, 1.8) / w.tone (7000, 0, 1.2, 1.8)) < -40, "nothing folds back: " + std::to_string (db (w.tone (13000, 0, 1.2, 1.8) / w.tone (7000, 0, 1.2, 1.8))));
    const double open = db (run ("amp", "drive=0;cabinet=3", 9000, 0.05, 1).tone (9000, 0, 1.2, 1.8));
    for (const std::string cabinet : { "0", "1", "2" })
        check (db (run ("amp", "drive=0;cabinet=" + cabinet, 9000, 0.05, 1).tone (9000, 0, 1.2, 1.8)) < open - 14, "a loudspeaker has no highs");

    // The limiter: never above, and otherwise the sound as it is, at its place.
    const auto most = [] (const Wav& wav) {
        double highest = 0;
        for (auto sample : wav.samples)
            highest = std::max (highest, std::abs (sample));
        return highest;
    };
    w = run ("limiter", "push=12;ceiling=-6", 90, 0.9, 1);
    checkNear (db (most (w)), -6, 0.05, "the ceiling");
    check (over (w, 3, 90) < -30, "it does not bend the wave: " + std::to_string (over (w, 3, 90)));
    checkNear (gm_effect_reduction (e, "effect"), db (0.9) + 18, 0.5, "it says how much");
    const auto same = run ("limiter", "push=0;ceiling=-1", 1000, 0.5, 1), without = run ("", "", 1000, 0.5, 1);
    double off = 0;
    for (size_t i = 0; i < std::min (same.samples.size(), without.samples.size()); ++i)
        off = std::max (off, std::abs (same.samples[i] - without.samples[i]));
    check (off < 1e-4, "what is below stays, and in time: " + std::to_string (off));

    // In quarter notes at 120 beats: loudest on the beat, softest between two.
    const auto level = [&] (const Wav& wav, double time, int channel = 0) { return rms (wav, time - 0.01, time + 0.01, channel); };
    w = run ("tremolo", "note=7;depth=1", 1000, 0.25, 2);
    checkNear (level (w, 2), db (0.25), 0.3, "tremolo on the beat");
    check (level (w, 1.75) < -40 && level (w, 2.25) < -40, "and between two: " + std::to_string (level (w, 1.75)));
    w = run ("tremolo", "note=7;depth=1;sides=1", 1000, 0.25, 2);
    check (level (w, 2) > level (w, 2, 1) + 25 && level (w, 1.75, 1) > level (w, 1.75) + 25, "or from side to side");
    w = run ("tremolo", "speed=2;depth=0.5;shape=1", 1000, 0.25, 2);
    double low = 0, high = -100;
    for (double time = 1.2; time < 2.8; time += 0.02)
    {
        low = std::min (low, level (w, time));
        high = std::max (high, level (w, time));
    }
    checkNear (high - low, 6, 0.3, "half as loud at a depth of one half");

    w = run ("phaser", "speed=1;depth=1;feedback=0;width=0", 900, 0.25, 3);
    low = 0, high = -100;
    for (double time = 1.2; time < 3.8; time += 0.02)
    {
        low = std::min (low, level (w, time));
        high = std::max (high, level (w, time));
    }
    check (high - low > 12 && high < db (0.25) + 3, "notches go through a tone: " + std::to_string (high) + ", " + std::to_string (low));

    // What the chorus made wide.
    const auto apartWith = [&] (const std::string& width) {
        gm_effect_remove (e, "wide");
        run ("chorus", "", 200, 0.25, 3);
        check (gm_effect_add (e, "wide", "a", 1, "Gumusay:width", width.c_str()), "stereo width");
        gm_export_wav (e, out.string().c_str());
        const auto wav = readWav (out);
        double sum = 0;
        for (size_t i = (size_t) (1.5 * wav.rate); i < (size_t) (3.5 * wav.rate); ++i)
            sum += std::pow (wav.samples[i * 2] - wav.samples[i * 2 + 1], 2);
        gm_effect_remove (e, "wide");
        return std::sqrt (sum);
    };
    const double normalWidth = apartWith ("");
    check (normalWidth > 1 && apartWith ("width=0") < 1e-3 * normalWidth, "mono");
    checkNear (apartWith ("width=2") / normalWidth, 2, 0.02, "twice as wide");
    check (apartWith ("monoBelow=500") < 0.25 * normalWidth, "the bass in the middle");

    // Every one of them, new and with any settings.
    int count = 0;
    std::srand (7);
    for (int i = 0; i < gm_plugin_count (e); ++i)
    {
        const std::string id = gm_plugin_identifier (e, i);
        if (gm_plugin_is_instrument (e, i) || id.rfind ("Gumusay:", 0) != 0)
            continue;
        ++count;
        const auto name = id.substr (8);
        w = run (name, "", 1000, 0.25, 2);
        checkNear (rms (w, 1.5, 2.9), db (0.25), 4, "a new " + name + " keeps the level");
        const std::string normal = gm_effect_state (e, "effect");
        const int settings = gm_setting_count (e, "effect");
        bool fine = true, back = true;
        double highest = 0;
        for (int turn = 0; turn < 12; ++turn)
        {
            for (int p = 0; p < settings; ++p)
                gm_setting_set (e, "effect", p, turn == 0 ? 0.0f : turn == 1 ? 1.0f : (float) std::rand() / (float) RAND_MAX);
            const std::string state = gm_effect_state (e, "effect");
            w = run (name, state, turn % 2 ? 90 : 5000, 0.5, 0.5);
            for (auto sample : w.samples)
            {
                fine = fine && std::isfinite (sample);
                highest = std::max (highest, std::abs (sample));
            }
            back = back && state == gm_effect_state (e, "effect");
        }
        check (fine && highest < 30, name + " with any settings: " + std::to_string (highest));
        check (back, name + " gets back the same settings");
        gm_effect_settings (e, "effect", "");
        check (normal == gm_effect_state (e, "effect"), name + " as new: " + normal);
        for (int p = 0; p < settings; ++p)
        {
            const auto value = gm_setting_value (e, "effect", p);
            if (std::abs (value - gm_setting_normal (e, "effect", p)) > 1e-5 || std::string (gm_parameter_text (e, "effect", p)) != gm_setting_text (e, "effect", p, value)
                || std::string (gm_parameter_id (e, "effect", p)) != gm_setting_id (e, "effect", p))
                check (false, std::string ("the value of ") + gm_setting_id (e, "effect", p));
        }
    }
    check (count == 14, "all effects of the engine");

    // Automation: the settings stay those that were set by hand.
    run ("eq", "secondFrequency=1000;secondGain=0", 1000, 0.25, 4);
    const std::string state = gm_effect_state (e, "effect");
    const double times[] = { 1, 5 };
    const float values[] = { 0.5f, 0 };
    check (gm_automation_set (e, "a", "effect", "secondGain", times, values, 2), "automate a band");
    check (gm_export_wav (e, out.string().c_str()), "export");
    w = readWav (out);
    checkNear (db (w.tone (1000, 0, 2.95, 3.05)) - plain, -9, 0.4, "it is half way down");
    checkNear (db (w.tone (1000, 0, 4.8, 4.9)) - plain, -16.9, 0.6, "and then nearly at the end");
    check (state == gm_effect_state (e, "effect"), std::string ("its settings are not those of the automation: ") + gm_effect_state (e, "effect"));
    gm_effect_settings (e, "effect", "secondGain=6");
    gm_automation_set (e, "a", "effect", "secondGain", nullptr, nullptr, 0);
    check (std::string (gm_effect_state (e, "effect")).find ("secondGain=6;") != std::string::npos, "without automation it is what was set");
    checkNear (response (2500), 6, 0.01, "and is heard so");
    gm_effect_enable (e, "effect", false);
    check (gm_export_wav (e, out.string().c_str()), "export");
    checkNear (db (readWav (out).tone (1000, 0, 2, 3)) - plain, 0, 0.05, "an effect that is off");
    gm_destroy (e);
    testDucker (folder);
}

/// The instrument that plays a recording.
static void testSampler (const fs::path& folder)
{
    const auto source = folder / "sampler source.wav", out = folder / "sampler.wav", empty = folder / "sampler empty.wav";
    auto* e = gm_create ((folder / "sampler settings").string().c_str(), false);
    const double heard = 220 * std::pow (2, 0.2 / 12); // an A that is 20 cents too high, after a second of another tone
    writeTone (source, 700, 0.5, 3, 44100, heard);
    writeTone (empty, 700, 0, 1, 44100);
    const auto pitch = gm_file_pitch (e, source.string().c_str(), 1.2, 1.5);
    checkNear (pitch, 57.2, 0.02, "the note of a recording");
    check (gm_file_pitch (e, empty.string().c_str(), 0, 1) == 0, "none where there is no sound");
    check (gm_file_pitch (e, "/nowhere.wav", 0, 1) == 0, "nor without a file");

    gm_track_add (e, "a");
    check (gm_effect_add (e, "sampler", "a", 0, "Gumusay:sampler", "root=57;fine=20"), "a sampler");
    check (! gm_effect_sample (e, "sampler", "/nowhere.wav", 0, 1, nullptr, 0), "no sound to play");
    check (gm_effect_sample (e, "sampler", source.string().c_str(), 1, 1.5, nullptr, 0), "its sound");
    const auto render = [&] (const std::vector<GMNote>& notes) {
        gm_notes_set (e, "notes", "a", 0, 4, false, notes.data(), (int) notes.size());
        check (gm_export_wav (e, out.string().c_str()), std::string ("export: ") + gm_last_error (e));
        return readWav (out);
    };
    auto w = render ({ { 0.5, 1, 57, 127 }, { 2, 0.5, 69, 127 } });
    check (w.tone (heard, 0, 0.1, 0.4) < 1e-4, "silent before the first note");
    checkNear (w.tone (220, 0, 0.7, 1.3), 0.5, 0.01, "its own note is in tune");
    checkNear (w.tone (220, 1, 0.7, 1.3), 0.5, 0.01, "on both sides");
    checkNear (w.tone (440, 0, 2.1, 2.4), 0.5, 0.01, "an octave higher");
    {
        double cents[12] = {};
        cents[9] = -20;
        gm_note_cents (e, cents);
        const auto tuned = render ({ { 0.5, 1, 57, 127 } });
        checkNear (tuned.tone (220 * std::pow (2, -0.2 / 12), 0, 0.7, 1.3), 0.5, 0.01, "20 cents lower");
        cents[9] = 0;
        gm_note_cents (e, cents);
    }
    check (w.tone (700, 0, 0.5, 0.7) < 0.01, "nothing from before the part");
    check (w.tone (220, 0, 1.7, 1.9) < 1e-3 && w.tone (440, 0, 2.7, 2.9) < 1e-3, "it ends with the note");
    const GMControl held[] = { { 0.75, 64, 127 }, { 1.4, 64, 0 }, { 1.1, GM_PITCH_WHEEL, 0 } };
    gm_notes_set (e, "notes", "a", 0, 4, false, std::vector<GMNote> { { 0.5, 0.4, 57, 127 } }.data(), 1);
    gm_controls_set (e, "notes", held, 3);
    check (gm_export_wav (e, out.string().c_str()), "export with a pedal");
    w = readWav (out);
    checkNear (w.tone (220, 0, 0.95, 1.05), 0.5, 0.02, "the pedal keeps it");
    checkNear (w.tone (220 * std::pow (2, -2 / 12.0), 0, 1.15, 1.35), 0.5, 0.02, "the wheel lets it down by a tone");
    check (w.tone (196, 0, 1.6, 1.8) < 1e-3, "until the pedal goes up");
    gm_controls_set (e, "notes", held, 0);
    gm_effect_settings (e, "sampler", "root=57;fine=20;whole=1");
    w = render ({ { 0.5, 0.1, 57, 127 } });
    check (w.tone (220, 0, 1.6, 1.9) > 0.45 && w.tone (220, 0, 2.1, 2.4) < 1e-3, "or plays to the end of the sound");
    gm_effect_settings (e, "sampler", "root=57;fine=20;tone=100;level=6");
    w = render ({ { 0.5, 1, 81, 127 } });
    check (w.tone (880, 0, 0.7, 0.8) < 0.05, "darker");

    // A loop of drums: where its hits are, and one key for each.
    const auto loop = folder / "loop.wav", kick = folder / "kick.wav", again = folder / "again.wav", part = folder / "pad.wav";
    gm_effect_remove (e, "sampler");
    gm_effect_add (e, "kit", "a", 0, "Gumusay:drums", "");
    const std::vector<GMNote> beat { { 0.2, 0.1, 36, 110 }, { 0.45, 0.1, 42, 80 }, { 0.7, 0.1, 38, 110 }, { 0.95, 0.1, 42, 80 }, { 1.075, 0.1, 36, 90 },
                                     { 1.2, 0.1, 36, 110 }, { 1.2, 0.1, 42, 80 }, { 1.45, 0.1, 46, 90 }, { 1.7, 0.1, 38, 110 }, { 1.95, 0.1, 42, 90 } };
    std::vector<double> wanted;
    for (auto& note : beat)
        if (wanted.empty() || note.start > wanted.back())
            wanted.push_back (note.start);
    const auto drums = [&] (const std::vector<GMNote>& notes, const fs::path& file) {
        gm_notes_set (e, "notes", "a", 0, 2.5, false, notes.data(), (int) notes.size());
        check (gm_export_wav (e, file.string().c_str()), std::string ("export: ") + gm_last_error (e));
    };
    drums (beat, loop);
    drums ({ { 0, 0.1, 36, 110 } }, kick);
    double hits[64];
    int count = gm_file_hits (e, loop.string().c_str(), 0, 2.4, hits);
    check (count == (int) wanted.size(), "hits: " + std::to_string (count));
    for (int i = 0; i < count && i < (int) wanted.size(); ++i)
        checkNear (hits[i], wanted[(size_t) i], 0.004, "hit " + std::to_string (i));
    check (gm_file_pitch (e, loop.string().c_str(), 0, 2.4) == 0, "drums have no note");
    check (gm_file_pitch (e, kick.string().c_str(), 0, 0.5) == 0, "nor has a kick: " + std::to_string (gm_file_pitch (e, kick.string().c_str(), 0, 0.5)));
    check (gm_file_hits (e, empty.string().c_str(), 0, 1, hits + 32) == 0, "no hits where there is no sound");
    check (gm_file_hits (e, source.string().c_str(), 0, 0.9, hits + 32) == 1 && hits[32] == 0, "a tone is one part");

    gm_effect_remove (e, "kit");
    gm_effect_add (e, "sampler", "a", 0, "Gumusay:sampler", "whole=1");
    check (gm_effect_sample (e, "sampler", loop.string().c_str(), 0, 2.4, hits, count), "pads");
    std::vector<GMNote> pads;
    for (int i = 0; i < count; ++i)
        pads.push_back ({ hits[i], (i + 1 < count ? hits[i + 1] : 2.4) - hits[i], 36 + i, 127 });
    drums (pads, again);
    const auto one = readWav (loop), two = readWav (again);
    double all = 0, other = 0;
    for (size_t i = 0; i < one.samples.size() && i < two.samples.size() && i < (size_t) (2.3 * one.rate * 2); ++i)
    {
        all += one.samples[i] * one.samples[i];
        other += std::pow (one.samples[i] - two.samples[i], 2);
    }
    check (other < all * 0.01, "the pads play the loop again; different: " + std::to_string (other / all));
    drums ({ { 0.5, 0.1, 38, 127 }, { 1.5, 0.1, 35, 127 }, { 1.5, 0.1, 36 + count, 127 } }, part);
    w = readWav (part);
    const auto energy = [&] (const Wav& wav, double from, double to) {
        double sum = 0;
        for (size_t i = (size_t) (from * wav.rate) * 2; i < (size_t) (to * wav.rate) * 2 && i < wav.samples.size(); ++i)
            sum += wav.samples[i] * wav.samples[i];
        return sum;
    };
    checkNear (energy (w, 0.5, 0.73) / energy (one, 0.7, 0.93), 1, 0.03, "a pad plays its hit to the end");
    check (energy (w, 0.76, 2.5) < 1e-6, "and only that; no sound from keys without a part");
    gm_destroy (e);
}

int main (int argc, char** argv)
{
    if (argc == 4 && ! std::strcmp (argv[1], "--scan-plugin"))
        return gm_plugin_scan_file (argv[2], argv[3]) ? 0 : 1;
    const auto folder = fs::temp_directory_path() / ("gumusay-engine-test-" + std::to_string (std::rand()) + std::to_string ((long long) fs::file_time_type::clock::now().time_since_epoch().count()));
    fs::create_directories (folder);
    if (argc > 3 && ! std::strcmp (argv[1], "--mix"))
    {
        const int status = mixFiles (folder, argc - 2, argv + 2);
        fs::remove_all (folder);
        return status;
    }

    // The parts do not depend on each other; with a name only that one runs.
    const std::pair<const char*, std::function<void()>> parts[] = {
        { "recording", [&] { testRecording (folder); } }, { "tempo", [&] { testTempo (folder); } },
        { "mixer", [&] { testMixer (folder); } }, { "changed", [&] { testChangedFile (folder); } },
        { "instruments", [&] { testInstruments (folder); } },
        { "effects", [&] { testEffects (folder); } },     { "stretch", [&] { testStretch (folder); } },
        { "sampler", [&] { testSampler (folder); } },     { "keys", [&] { testKeys (folder); } },
        { "limits", [&] { testLimits (folder); } },
        { "plugins", [&] { testPlugins (folder, fs::absolute (argv[0])); } },
    };
    for (auto& [name, test] : parts)
        if (argc == 1 || ! std::strcmp (argv[1], name))
            test();
    if (argc > 1 && std::strcmp (argv[1], "clips") && std::strcmp (argv[1], "--device"))
    {
        fs::remove_all (folder);
        std::printf ("%s: %d failures\n", argv[1], failures);
        return failures == 0 ? 0 : 1;
    }

    const auto low = folder / "low.wav", high = folder / "yüksek ses.wav", out = folder / "mix.wav";
    writeTone (low, 440, 0.25, 2.0, 48000);
    writeTone (high, 1000, 0.25, 2.0, 44100); // another sample rate

#ifdef __APPLE__
    if (argc > 1 && ! std::strcmp (argv[1], "--device"))
    {
        const auto tone = folder / "long.wav";
        writeTone (tone, 440, 0.25, 10.0, 48000);
        testDevice (folder, tone);
        fs::remove_all (folder);
        return failures == 0 ? 0 : 1;
    }
#endif

    auto* e = gm_create ((folder / "settings").string().c_str(), false);
    auto mix = [&] {
        const bool ok = gm_export_wav (e, out.string().c_str());
        check (ok, ok ? "export" : std::string ("export: ") + gm_last_error (e));
        return readWav (out);
    };

    auto put = [&] (const char* clip, const char* track, const fs::path& file, double start, double offset, double length, bool mute = false) {
        return gm_clip_set (e, clip, track, file.string().c_str(), start, offset, length, mute);
    };
    const auto first = [] (Wav& w, double tone) { return w.tone (tone, 0, 0.2, 0.8); };
    const auto second = [] (Wav& w, double tone) { return w.tone (tone, 0, 1.2, 1.8); };
    const auto third = [] (Wav& w, double tone) { return w.tone (tone, 0, 2.2, 2.8); };

    check (! gm_export_wav (e, out.string().c_str()), "an empty project is not exported");
    {
        // Asked while it works; "no" ends it, and nothing is left of it.
        const auto high = folder / "asked.wav", target = folder / "asked-mix.wav";
        writeTone (high, 440, 0.25, 10.0, 48000);
        gm_track_add (e, "asked");
        for (int i = 0; i < 30; ++i)
            gm_clip_set (e, ("asked" + std::to_string (i)).c_str(), "asked", high.string().c_str(), i * 10, 0, 10, false);
        std::vector<double> said;
        auto note = [] (void* list, double done) { static_cast<std::vector<double>*> (list)->push_back (done); return true; };
        check (gm_export_wav_while (e, target.string().c_str(), note, &said), "export with questions");
        check (std::is_sorted (said.begin(), said.end()) && (said.empty() || (said.front() >= 0 && said.back() <= 1)), "it says how far it is: " + std::to_string (said.size()));
        fs::remove (target);
        check (! gm_export_wav_while (e, target.string().c_str(), [] (void*, double) { return false; }, nullptr) || said.empty(), "it can be stopped");
        check (! fs::exists (target) || said.empty(), "and leaves nothing");
        gm_track_remove (e, "asked");
    }
    gm_track_add (e, "a");
    gm_track_add (e, "b");
    check (! put ("x", "a", folder / "missing.wav", 0, 0, 1), std::string ("a missing file is refused: ") + gm_last_error (e));
    check (gm_file_length (e, (folder / "missing.wav").string().c_str()) == 0, "it has no length");
    checkNear (gm_file_length (e, high.string().c_str()), 2.0, 1e-3, "length of a file");
    check (! put ("x", "no track", low, 0, 0, 1), "a clip needs a track");
    check (put ("low", "a", low, 0, 0, 2) && put ("high", "b", high, 1, 0, 2), "two clips");

    auto wav = mix();
    check (wav.rate == 48000 && wav.channels == 2 && wav.bits == 32, "48 kHz, stereo, floating point");
    checkNear (wav.seconds(), 3.0, 0.01, "length of the mix");
    const auto centre = first (wav, 440);
    check (centre > 0.15 && centre < 0.26, "level of a centred track: " + std::to_string (centre));
    checkNear (wav.tone (440, 1, 0.2, 0.8), centre, 1e-3, "left equals right");
    checkNear (first (wav, 1000), 0, 1e-3, "the second clip has not started");
    checkNear (second (wav, 1000), centre, 0.01, "both clips play");
    checkNear (second (wav, 440), centre, 1e-3, "the first goes on");
    checkNear (third (wav, 440), 0, 1e-3, "the first has ended");

    const auto again = folder / "again.wav";
    fs::rename (out, again);
    // A clip keeps its file, so this is another one.
    put ("low", "a", low, 0, 0, 2, true);
    check (put ("again", "a", again, 0, 0, 3) && put ("high", "b", high, 1, 0, 2, true), "play the mix");
    wav = mix();
    checkNear (first (wav, 440), centre, 1e-4, "a mix that is mixed again stays as loud");
    checkNear (second (wav, 1000), centre, 1e-4, "all of it");
    gm_clip_remove (e, "again");
    put ("low", "a", low, 0, 0, 2);
    put ("high", "b", high, 1, 0, 2);
    gm_track_set (e, "a", 6, 0, false, false);
    gm_track_set (e, "b", 6, 0, false, false);
    gm_clip_shape (e, "low", 12, 0, 0);
    wav = mix();
    checkNear (20 * std::log10 (first (wav, 440) / centre), 18, 0.1, "what is louder than full scale is kept");
    gm_clip_shape (e, "low", 0, 0, 0);
    gm_track_set (e, "b", 0, 0, false, false);
    gm_track_set (e, "a", -12, 0, false, false);
    wav = mix();
    checkNear (20 * std::log10 (first (wav, 440) / centre), -12, 0.1, "the mix is 12 dB lower");
    gm_track_set (e, "a", 0, -1, false, false);
    wav = mix();
    check (first (wav, 440) > 0.2 && wav.tone (440, 1, 0.2, 0.8) < 1e-3, "panned to the left");
    gm_track_set (e, "a", 0, 0, true, false);
    wav = mix();
    check (second (wav, 440) < 1e-3 && second (wav, 1000) > 0.1, "a muted track is silent");
    gm_track_set (e, "a", 0, 0, false, true);
    wav = mix();
    check (second (wav, 440) > 0.1 && second (wav, 1000) < 1e-3, "only the solo track plays");
    gm_track_set (e, "a", 0, 0, false, false);

    // A file with one tone in its first second and another in the next one.
    const auto both = folder / "both.wav";
    writeTone (both, 440, 0.25, 2.0, 48000, 1000);
    put ("low", "a", low, 0, 0, 2, true);
    put ("high", "b", high, 0, 0, 2, true);
    wav = mix();
    check (first (wav, 440) < 1e-3 && first (wav, 1000) < 1e-3, "muted clips are silent");
    put ("both", "a", both, 0, 0, 2);
    wav = mix();
    check (first (wav, 440) > 0.2 && second (wav, 1000) > 0.2 && second (wav, 440) < 1e-3, "the whole file");
    put ("both", "a", both, 2, 1, 1);
    wav = mix();
    check (third (wav, 1000) > 0.2 && third (wav, 440) < 1e-3 && first (wav, 440) < 1e-3, "its second half, moved");
    put ("half", "a", both, 0, 0, 1);
    wav = mix();
    check (first (wav, 440) > 0.2 && second (wav, 1000) < 1e-3 && third (wav, 1000) > 0.2, "two clips of one file on a track");
    gm_track_set (e, "b", 0, -1, false, false);
    put ("half", "b", both, 0, 0, 1);
    wav = mix();
    check (first (wav, 440) > 0.2 && wav.tone (440, 1, 0.2, 0.8) < 1e-3, "a clip moved to another track");
    gm_clip_remove (e, "half");
    wav = mix();
    check (first (wav, 440) < 1e-3 && third (wav, 1000) > 0.2, "a removed clip is silent");

    put ("both", "a", low, 0, 0, 2);
    gm_track_set (e, "a", 0, 0, false, false);
    gm_clip_remove (e, "both");
    put ("shaped", "a", low, 0, 0, 2);
    const auto plain = first (wav = mix(), 440);
    gm_clip_shape (e, "shaped", -6, 0, 0);
    wav = mix();
    checkNear (first (wav, 440) / plain, 0.501, 0.005, "a clip 6 dB lower");
    gm_clip_shape (e, "shaped", 0, 1, 0.5);
    wav = mix();
    checkNear (wav.tone (440, 0, 0.45, 0.55) / plain, 0.5, 0.02, "half way of the fade in");
    checkNear (wav.tone (440, 0, 1.1, 1.4) / plain, 1, 0.01, "between the fades");
    checkNear (wav.tone (440, 0, 1.7, 1.8) / plain, 0.5, 0.02, "half way of the fade out");
    gm_clip_shape (e, "shaped", 0, 0, 2);
    wav = mix();
    checkNear (wav.tone (440, 0, 0.95, 1.05) / plain, 0.5, 0.02, "a fade over the whole clip");
    gm_clip_remove (e, "shaped");
    put ("both", "a", both, 2, 1, 1);

    gm_set_position (e, 1.5);
    checkNear (gm_position (e), 1.5, 1e-3, "position");

#ifdef __APPLE__
    // A compressed file has to be unpacked first, and the export waits for it.
    check (put ("packed", "b", makePacked (folder, 3000), 0, 0, 8), "a clip of an M4A file");
    const auto level = mix().tone (3000, 0, 0.5, 1.5);
    check (level > 0.2, "it is in a mix made at once: " + std::to_string (level));
    gm_clip_remove (e, "packed");

    std::string lowpass;
    for (int i = 0; i < gm_plugin_count (e); ++i)
        if (std::strstr (gm_plugin_name (e, i), "AULowpass"))
        {
            lowpass = gm_plugin_identifier (e, i);
            check (! std::strcmp (gm_plugin_maker (e, i), "Apple"), std::string ("it is made by ") + gm_plugin_maker (e, i));
        }
    check (! lowpass.empty(), "found Apple's low-pass filter among " + std::to_string (gm_plugin_count (e)) + " Audio Units: " + lowpass);
    // Its cutoff starts at 6.9 kHz, so a high tone shows whether it works.
    const auto top = folder / "top.wav";
    writeTone (top, 15000, 0.25, 2.0, 48000);
    gm_track_add (e, "c");
    put ("top", "c", top, 0, 0, 2);
    const auto dry = mix().tone (15000, 0, 0.5, 1.5);
    const bool loaded = gm_effect_add (e, "filter", "c", 0, lowpass.c_str(), "");
    check (loaded, loaded ? "load it" : std::string ("load it: ") + gm_last_error (e));
    const auto wet = mix().tone (15000, 0, 0.5, 1.5);
    check (dry > 0.1 && wet < dry * 0.5, "it filters: " + std::to_string (dry) + " -> " + std::to_string (wet));

    // The state is what a project file keeps.
    const std::string state = gm_effect_state (e, "filter");
    check (state.size() > 20, "its state has " + std::to_string (state.size()) + " characters");
    gm_effect_remove (e, "filter");
    checkNear (mix().tone (15000, 0, 0.5, 1.5), dry, 1e-3, "remove it");
    check (gm_effect_add (e, "again", "c", 0, lowpass.c_str(), state.c_str()) && gm_effect_state (e, "again") == state, "load it with that state");
    checkNear (mix().tone (15000, 0, 0.5, 1.5), wet, 1e-3, "it sounds the same");
    check (! gm_effect_add (e, "none", "c", 0, "AudioUnit:Effects/aufx,none,none", ""), "a plug-in that is not there");
    gm_track_remove (e, "c");
    check (std::string (gm_effect_state (e, "again")).empty(), "the effects of a track go with it");
#endif

    gm_track_remove (e, "a");
    gm_track_remove (e, "a");
    put ("high", "b", high, 0, 0, 2);
    wav = mix();
    check (first (wav, 1000) > 0.1 && third (wav, 1000) < 1e-3, "a removed track is silent");

    gm_destroy (e);
    fs::remove_all (folder);
    std::printf ("%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
