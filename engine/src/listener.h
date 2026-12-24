// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// Keeps what passes through it for the window that measures the song. It
// changes nothing.

#pragma once

#include <tracktion_engine/tracktion_engine.h>

struct Listener final : tracktion::Plugin
{
    explicit Listener (tracktion::PluginCreationInfo);
    ~Listener() override;

    static const char* getPluginName() { return "Listener"; }
    static constexpr const char* xmlTypeName = "gumusay-listener";

    juce::String getName() const override { return getPluginName(); }
    juce::String getPluginType() override { return xmlTypeName; }
    juce::String getSelectableDescription() override { return getPluginName(); }
    int getNumOutputChannelsGivenInputs (int channels) override { return channels; }
    BusLayout getBusses() const override { return BusLayout::singleStereoInOut(); }
    void initialise (const tracktion::PluginInitialisationInfo&) override;
    void deinitialise() override {}
    void applyToBuffer (const tracktion::PluginRenderContext&) override;

    /// Begins to keep the sound, or stops.
    void listen (bool);
    /// Takes what came since the last time: two channels in turn, not more
    /// than `frames`. Returns how many frames there were.
    int take (float* samples, int frames);
    double rate() const { return sampleRate; }

private:
    // Half a second at the highest rate; if nobody takes it, the newest is lost.
    static constexpr int size = 1 << 17;
    juce::AbstractFifo fifo { size };
    std::vector<float> kept = std::vector<float> (2 * size);
    std::atomic<bool> listening { false };
    std::atomic<double> sampleRate { 48000 };
};

/// To be called before the first one is created.
void registerListener (tracktion::Engine&);
