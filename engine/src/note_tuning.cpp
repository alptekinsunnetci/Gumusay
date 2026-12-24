// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "note_tuning.h"

using namespace juce;
namespace te = tracktion;

std::array<std::atomic<float>, 12> noteCents {};

bool NoteChannels::spread (te::MidiMessageArray& midi)
{
    std::array<float, 12> cents;
    for (size_t i = 0; i < 12; ++i)
        cents[i] = noteCents[i].load (std::memory_order_relaxed);
    const bool wanted = std::any_of (cents.begin(), cents.end(), [] (float c) { return c != 0; }), turned = wanted != on;
    if (! wanted && ! turned)
    {
        for (auto& message : midi)
            if (message.isPitchWheel())
                wheel = message.getPitchWheelValue();
        return false;
    }

    te::MidiMessageArray all;
    all.isAllNotesOff = midi.isAllNotesOff;
    if (turned)
    {
        // Notes that sound would not hear when they are let go.
        on = wanted;
        for (int note = 0; note < 12; ++note)
        {
            all.addMidiMessage (MidiMessage::controllerEvent (channel (note), 64, 0), 0.0, {});
            all.addMidiMessage (MidiMessage::allNotesOff (channel (note)), 0.0, {});
        }
        forget();
        if (! on)
        {
            all.addMidiMessage (MidiMessage::pitchWheel (1, wheel), 0.0, {});
            for (auto& message : midi)
                all.add (message);
            midi.swapWith (all);
            return true;
        }
    }
    if (midi.isAllNotesOff)
        forget();
    const auto turnWheels = [&] (double time) {
        for (int note = 0; note < 12; ++note)
        {
            // A wheel goes two semitones to each side.
            const int value = jlimit (0, 16383, wheel + roundToInt (cents[(size_t) note] * 8192 / 200));
            if (value != sent[(size_t) note])
                all.addMidiMessage (MidiMessage::pitchWheel (channel (note), value), time, {});
            sent[(size_t) note] = value;
        }
    };
    turnWheels (0);
    for (auto& message : midi)
    {
        if (message.isNoteOnOrOff() || message.isAftertouch())
        {
            all.add (message);
            all[all.size() - 1].setChannel (channel (message.getNoteNumber()));
        }
        else if (message.isPitchWheel())
        {
            wheel = message.getPitchWheelValue();
            turnWheels (message.getTimeStamp());
        }
        else
            for (int note = 0; note < 12; ++note)
            {
                all.add (message);
                if (message.getChannel() > 0)
                    all[all.size() - 1].setChannel (channel (note));
            }
    }
    midi.swapWith (all);
    return turned;
}
