// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// An instrument that plays a recording: higher notes play it faster, or every
// key plays a part of it.

#pragma once

#include "effects.h"

#include <memory>
#include <vector>

constexpr auto samplerID = "Gumusay:sampler";
/// The key of the first part, C1, and how many there can be.
constexpr int firstPad = 36, mostPads = 64;

struct Sampler : EffectPlugin
{
    using EffectPlugin::EffectPlugin;
    /// The sound with its sample rate, also while it plays. If there are
    /// `pads`, the samples where parts of it begin, then every key plays one.
    virtual void setSound (juce::AudioBuffer<float>, double rate, std::vector<int> pads) = 0;
};

/// To be called before the first one is created.
void registerSampler (tracktion::Engine&);
juce::ValueTree createSampler();

/// The note that is heard in a sound, as in 69.1 for an A that is a little too
/// high; 0 if there is none, or not only one.
double pitchOf (const juce::AudioBuffer<float>&, double rate);

/// Where something is hit in a sound, in seconds: the strongest ones, in order.
/// If there is sound before the first one, that is the first.
std::vector<double> hitsOf (const juce::AudioBuffer<float>&, double rate, size_t most);
