// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// The effects that come with the app. All their settings go from 0 to 1 for
// the engine, so that automation is drawn as it sounds; a project keeps them
// in their own units, as in "threshold=-20;ratio=4".

#pragma once

#include <tracktion_engine/tracktion_engine.h>

#include <functional>
#include <string>
#include <vector>

struct BuiltInEffect
{
    std::string id;   // what a project keeps
    std::string name;
};

const std::vector<BuiltInEffect>& builtInEffects();

/// To be called before the first one is created.
void registerEffects (tracktion::Engine&);

/// A plug-in for one of them; not valid for others.
juce::ValueTree createEffect (const std::string& id);

/// What they have in common.
struct EffectPlugin : tracktion::Plugin
{
    /// One setting. The values between `low` and `high` are spread evenly, or
    /// evenly in octaves; one with choices has the whole numbers.
    struct Setting
    {
        enum class Scale { even, octaves, choices };

        const char* id;
        const char* name;
        double low, high, normal;
        Scale scale;
        std::function<juce::String (double)> text;

        double value (double position) const;
        double position (double value) const;
        int choices() const { return scale == Scale::choices ? juce::roundToInt (high - low) + 1 : 0; }
    };

    using Plugin::Plugin;

    virtual const std::vector<Setting>& settings() const = 0;
    /// How much louder it makes a frequency, in dB; only an equalizer knows.
    virtual bool response (double, double&) { return false; }
    /// By how many dB it has made the sound quieter, at most, since the last
    /// call; only what follows the level knows.
    virtual float reduction() { return 0; }
};
