// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only
//
// Turns the keys of the keyboards into the notes that they are to play: other
// ones, several at once, or one after the other in time with the song.

#pragma once

#include "gumusay_engine.h"

#include <juce_audio_basics/juce_audio_basics.h>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <functional>
#include <mutex>
#include <utility>

/// Its functions may be called on any thread. What it sends never overlaps.
class KeyNotes final : private juce::HighResolutionTimer
{
public:
    explicit KeyNotes (std::function<void (const juce::MidiMessage&)> receiver) : send (std::move (receiver))
    {
        for (auto& notes : held)
            notes.fill (-1);
    }

    ~KeyNotes() override { stopTimer(); }

    /// NULL lets each key play its own note. A held key goes on with what it
    /// plays, but an arpeggio changes at once.
    void setMap (const GMKeyMap* wanted)
    {
        const std::scoped_lock guard (lock);
        isMapped = wanted != nullptr;
        if (isMapped)
            map = *wanted;
    }

    /// NULL ends the arpeggio.
    void setArpeggio (const GMArpeggio* wanted)
    {
        {
            const std::scoped_lock guard (lock);
            if (wanted == nullptr)
            {
                isArpeggio = false;
                endStep();
                latched.fill (false);
            }
            else
            {
                if (! isArpeggio)
                    for (size_t key = 0; key < held.size(); ++key)
                        letGo (key, 1, now());
                isArpeggio = true;
                if (! wanted->hold)
                    latched.fill (false);
                arpeggio = *wanted;
                arpeggio.step = juce::jlimit (0.05, 4.0, arpeggio.step);
            }
        }
        // Not under the lock, as it waits for the callback.
        if (wanted == nullptr)
            stopTimer();
        else if (! isTimerRunning())
            startTimer (2);
    }

    /// Ends what goes on without a hand.
    void endHold()
    {
        const std::scoped_lock guard (lock);
        latched.fill (false);
    }

    /// Where the song is, in quarter notes of a bar that is so long, and how
    /// many of them pass in a second. Comes many times a second.
    void setClock (bool isMoving, int bar, double quarter, double length, double perSecond)
    {
        const std::scoped_lock guard (lock);
        const double time = now();
        auto wanted = Clock { isMoving, bar, quarter, juce::jmax (0.25, length), juce::jlimit (0.1, 20.0, perSecond), time };
        if (isMoving && clock.isMoving)
        {
            // The position comes in blocks of the device. A clock that is
            // corrected slowly runs evenly.
            const auto [bar_, quarter_] = clock.at (time);
            if (const double off = quarter - quarter_; bar_ == bar && std::abs (off) < 0.04 * perSecond)
                wanted.quarter = quarter_ + 0.1 * off;
        }
        else if (! isMoving && ! clock.isMoving)
        {
            // It goes on from the first key.
            wanted.quarter = clock.quarter + (time - clock.time) * clock.perSecond;
            wanted.bar = 0;
            wanted.length = 1e9;
        }
        else if (! isMoving)
        {
            wanted.bar = 0;
            wanted.quarter = 0;
            wanted.length = 1e9;
        }
        clock = wanted;
    }

    /// Sends everything that is played instead of a message.
    void play (const juce::MidiMessage& message)
    {
        const std::scoped_lock guard (lock);
        if (! message.isNoteOnOrOff())
        {
            // The pressure of a single key has no note of its own any more.
            if (! (message.isAftertouch() && (isMapped || isArpeggio)))
                send (message);
            return;
        }
        const auto key = (size_t) message.getNoteNumber();
        const int channel = message.getChannel();
        const bool isFirst = std::none_of (down.begin(), down.end(), [] (bool is) { return is; });
        down[key] = message.isNoteOn();
        if (isArpeggio)
        {
            if (message.isNoteOn())
                press (key, message.getVelocity(), isFirst);
            return;
        }
        letGo (key, channel, message.getTimeStamp());
        if (! message.isNoteOn())
            return;
        size_t i = 0;
        for (const int note : notes (key))
        {
            if (note >= 0)
            {
                if (playing[(size_t) note]++ > 0)
                    send (juce::MidiMessage::noteOff (channel, note).withTimeStamp (message.getTimeStamp()));
                send (juce::MidiMessage::noteOn (channel, note, message.getVelocity()).withTimeStamp (message.getTimeStamp()));
            }
            held[key][i++] = (signed char) note;
        }
    }

private:
    using Notes = std::array<int, GM_KEY_NOTES>;

    struct Clock
    {
        bool isMoving = false;
        int bar = 0;
        double quarter = 0, length = 1e9, perSecond = 2, time = 0;

        /// The bar and the quarter in it.
        std::pair<int, double> at (double when) const
        {
            const double there = quarter + juce::jmax (0.0, when - time) * perSecond;
            return there < length ? std::pair { bar, there } : std::pair { bar + 1, there - length };
        }
    };

    static double now() { return juce::Time::getMillisecondCounterHiRes() * 0.001; }

    Notes notes (size_t key) const
    {
        Notes result;
        for (size_t i = 0; i < result.size(); ++i)
            result[i] = isMapped ? map.notes[key][i] : i == 0 ? (int) key : -1;
        return result;
    }

    /// Two keys can play the same note, which ends with the last of them.
    void letGo (size_t key, int channel, double time)
    {
        for (auto& entry : held[key])
            if (const int note = std::exchange (entry, (signed char) -1); note >= 0 && --playing[(size_t) note] == 0)
                send (juce::MidiMessage::noteOff (channel, note).withTimeStamp (time));
    }

    /// Which step it is, counted so that each bar begins a new one.
    std::int64_t stepNow (double* part = nullptr) const
    {
        const auto [bar, quarter] = clock.at (now());
        const double steps = quarter / arpeggio.step + 1e-6;
        if (part != nullptr)
            *part = steps - std::floor (steps);
        return (std::int64_t) bar * 100000 + (std::int64_t) std::floor (steps);
    }

    void press (size_t key, juce::uint8 loud, bool isFirst)
    {
        velocity = loud;
        if (isFirst)
        {
            // The first note need not wait for the length of the last one.
            begun = -1e9;
            const bool isSilent = std::none_of (latched.begin(), latched.end(), [] (bool is) { return is; });
            latched.fill (false);
            turn = 0;
            if (! clock.isMoving && isSilent)
            {
                clock.quarter = 0;
                clock.time = now();
                step = -1;
            }
            else if (isSilent)
            {
                // A key that comes a little late still belongs to its step.
                double part = 0;
                step = stepNow (&part);
                if (part < 0.35)
                    --step;
            }
        }
        if (arpeggio.hold)
            latched[key] = true;
    }

    void endStep()
    {
        for (auto& note : sounding)
            if (note >= 0)
                send (juce::MidiMessage::noteOff (1, std::exchange (note, -1)).withTimeStamp (now()));
    }

    void hiResTimerCallback() override
    {
        const std::scoped_lock guard (lock);
        if (! isArpeggio)
            return;
        double part = 0;
        const auto here = stepNow (&part);
        const double time = now();
        if ((time - begun) * clock.perSecond < 0.5 * arpeggio.step)
        {
            // The clock was corrected right after the step had begun: back
            // over a bar line, or to the start of a loop. It is still the same.
            step = here;
            return;
        }
        // It may also go back a little across the beginning of a step.
        const bool isNew = here != step && ! (here == step - 1 && part > 0.5);
        if (isNew || part > 0.8)
            endStep();
        if (! isNew)
            return;
        step = here;
        begun = time;

        std::array<int, 128> found;
        int count = 0;
        std::array<bool, 128> wanted {};
        for (size_t key = 0; key < down.size(); ++key)
            if (down[key] || latched[key])
                for (const int note : notes (key))
                    if (note >= 0)
                        wanted[(size_t) note] = true;
        for (size_t note = 0; note < wanted.size(); ++note)
            if (wanted[note])
                found[(size_t) count++] = (int) note;
        if (count == 0)
            return;

        const auto start = [this] (size_t place, int note) {
            send (juce::MidiMessage::noteOn (1, note, velocity).withTimeStamp (now()));
            sounding[place] = note;
        };
        const int round = turn++;
        switch (arpeggio.pattern)
        {
            case GM_ARPEGGIO_TOGETHER:
                for (int i = 0; i < juce::jmin (count, (int) sounding.size()); ++i)
                    start ((size_t) i, found[(size_t) i]);
                break;
            case GM_ARPEGGIO_DOWN: start (0, found[(size_t) (count - 1 - round % count)]); break;
            case GM_ARPEGGIO_UP_AND_DOWN:
            {
                const int place = round % juce::jmax (1, 2 * count - 2);
                start (0, found[(size_t) (place < count ? place : 2 * count - 2 - place)]);
                break;
            }
            default: start (0, found[(size_t) (round % count)]);
        }
    }

    std::mutex lock;
    const std::function<void (const juce::MidiMessage&)> send;
    bool isMapped = false, isArpeggio = false;
    GMKeyMap map {};
    GMArpeggio arpeggio {};
    /// The notes that each key began, and how many keys hold each note.
    std::array<std::array<signed char, GM_KEY_NOTES>, 128> held;
    std::array<int, 128> playing {};
    /// The keys that are down, and those that go on without a hand.
    std::array<bool, 128> down {}, latched {};
    juce::uint8 velocity = 100;
    Clock clock;
    std::int64_t step = -1;
    /// When it began.
    double begun = -1e9;
    int turn = 0;
    std::array<int, 12> sounding { -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1 };
};
