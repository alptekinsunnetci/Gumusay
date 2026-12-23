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
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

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
    const std::string device = gm_device_name (e);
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
    }
    gm_destroy (e);
}
#endif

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

int main (int argc, char** argv)
{
    const auto folder = fs::temp_directory_path() / ("gumusay-engine-test-" + std::to_string (std::rand()) + std::to_string ((long long) fs::file_time_type::clock::now().time_since_epoch().count()));
    fs::create_directories (folder);
    if (argc > 3 && ! std::strcmp (argv[1], "--mix"))
    {
        const int status = mixFiles (folder, argc - 2, argv + 2);
        fs::remove_all (folder);
        return status;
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
    gm_track_add (e, "a");
    gm_track_add (e, "b");
    check (! put ("x", "a", folder / "missing.wav", 0, 0, 1), std::string ("a missing file is refused: ") + gm_last_error (e));
    check (gm_file_length (e, (folder / "missing.wav").string().c_str()) == 0, "it has no length");
    checkNear (gm_file_length (e, high.string().c_str()), 2.0, 1e-3, "length of a file");
    check (! put ("x", "no track", low, 0, 0, 1), "a clip needs a track");
    check (put ("low", "a", low, 0, 0, 2) && put ("high", "b", high, 1, 0, 2), "two clips");

    auto wav = mix();
    check (wav.rate == 48000 && wav.channels == 2 && wav.bits == 24, "48 kHz, stereo, 24 bit");
    checkNear (wav.seconds(), 3.0, 0.01, "length of the mix");
    const auto centre = first (wav, 440);
    check (centre > 0.15 && centre < 0.26, "level of a centred track: " + std::to_string (centre));
    checkNear (wav.tone (440, 1, 0.2, 0.8), centre, 1e-3, "left equals right");
    checkNear (first (wav, 1000), 0, 1e-3, "the second clip has not started");
    checkNear (second (wav, 1000), centre, 0.01, "both clips play");
    checkNear (second (wav, 440), centre, 1e-3, "the first goes on");
    checkNear (third (wav, 440), 0, 1e-3, "the first has ended");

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
            lowpass = gm_plugin_identifier (e, i);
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
