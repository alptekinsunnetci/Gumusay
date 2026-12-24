// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// The effects that come with the app, and the settings that they and its
// instruments have. A project keeps those in their own units, as in
// "threshold=-20;ratio=4".

#pragma once

#include <tracktion_engine/tracktion_engine.h>

#include <functional>
#include <string>
#include <vector>

// How values are written. An empty text is for "off".
juce::String decibels (double);
juce::String milliseconds (double);
juce::String hertz (double);
juce::String percent (double);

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

/// Whether it wants to hear another track.
bool follows (tracktion::Plugin&);

/// An effect or an instrument whose settings the app shows.
struct Adjustable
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

    virtual ~Adjustable() = default;

    virtual const std::vector<Setting>& settings() const = 0;
    /// What Tracktion knows it as, for automation.
    virtual tracktion::AutomatableParameter& parameter (int setting) = 0;
    /// Between the value of that and the one in the unit of the setting.
    virtual double value (int setting, float raw) const = 0;
    virtual float raw (int setting, double value) const = 0;
    virtual double normal (int setting) const { return settings()[(size_t) setting].normal; }
    /// After a new value.
    virtual void adjusted (int, double) {}
};

/// Its parameters go from 0 to 1, so that automation is drawn as it sounds.
struct EffectPlugin : tracktion::Plugin, Adjustable
{
    using Plugin::Plugin;

    tracktion::AutomatableParameter& parameter (int setting) override { return *parameters[(size_t) setting]; }
    double value (int setting, float raw) const override { return settings()[(size_t) setting].value (raw); }
    float raw (int setting, double value) const override { return (float) settings()[(size_t) setting].position (value); }

    /// How much louder it makes a frequency, in dB; only an equalizer knows.
    virtual bool response (double, double&) { return false; }
    /// By how many dB it has made the sound quieter, at most, since the last
    /// call; only what follows the level knows.
    virtual float reduction() { return 0; }

protected:
    /// For the constructor.
    void addParameters();
    std::vector<tracktion::AutomatableParameter*> parameters;
};
