// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// How far each of the twelve notes is from where a piano has it, as makams
// need it. It counts for the instruments of the engine and of macOS.

#pragma once

#include <tracktion_engine/tracktion_engine.h>

#include <array>
#include <atomic>

/// In cents, beginning with C. There is one for the whole app.
extern std::array<std::atomic<float>, 12> noteCents;

/// For synthesizers that know nothing about it: each of the twelve notes goes
/// to a channel of its own, whose pitch wheel holds it where it belongs.
/// Without a tuning nothing is changed.
class NoteChannels
{
public:
    /// Whether it changed the way the notes take, so that the channels need
    /// their sound again.
    bool spread (tracktion::MidiMessageArray&);
    /// The synthesizer has forgotten the wheels.
    void forget() { sent.fill (never); }
    bool isOn() const { return on; }

    /// Not the tenth, which has the drums.
    static int channel (int note) { return note % 12 < 9 ? note % 12 + 1 : note % 12 + 2; }

private:
    static constexpr int never = -1;
    std::array<int, 12> sent { never, never, never, never, never, never, never, never, never, never, never, never };
    int wheel = 8192;
    bool on = false;
};
