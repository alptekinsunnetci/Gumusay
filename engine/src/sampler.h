// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// An instrument that plays a recording: higher notes play it faster.

#pragma once

#include "effects.h"

#include <memory>

constexpr auto samplerID = "Gumusay:sampler";

struct Sampler : EffectPlugin
{
    using EffectPlugin::EffectPlugin;
    /// The sound with its sample rate, also while it plays.
    virtual void setSound (juce::AudioBuffer<float>, double rate) = 0;
};

/// To be called before the first one is created.
void registerSampler (tracktion::Engine&);
juce::ValueTree createSampler();

/// The note that is heard in a sound, as in 69.1 for an A that is a little too
/// high; 0 if there is none.
double pitchOf (const juce::AudioBuffer<float>&, double rate);
