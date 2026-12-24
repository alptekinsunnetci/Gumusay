// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "listener.h"

namespace te = tracktion;
using namespace juce;

Listener::Listener (te::PluginCreationInfo info) : Plugin (info) {}
Listener::~Listener() { notifyListenersOfDeletion(); }

void Listener::initialise (const te::PluginInitialisationInfo& info) { sampleRate = info.sampleRate; }

void Listener::applyToBuffer (const te::PluginRenderContext& context)
{
    // An export is not heard.
    if (! listening || context.isRendering || context.destBuffer == nullptr || context.destBuffer->getNumChannels() == 0)
        return;
    const auto& audio = *context.destBuffer;
    const auto* left = audio.getReadPointer (0, context.bufferStartSample);
    const auto* right = audio.getReadPointer (jmin (1, audio.getNumChannels() - 1), context.bufferStartSample);
    int from = 0;
    const auto part = fifo.write (context.bufferNumSamples);
    part.forEach ([&] (int place) {
        kept[(size_t) place * 2] = left[from];
        kept[(size_t) place * 2 + 1] = right[from++];
    });
}

void Listener::listen (bool on)
{
    if (on && ! listening)
        take (nullptr, size); // what is left from the last time
    listening = on;
}

int Listener::take (float* samples, int frames)
{
    const auto part = fifo.read (jmin (frames, fifo.getNumReady()));
    part.forEach ([&] (int place) {
        if (samples == nullptr)
            return;
        *samples++ = kept[(size_t) place * 2];
        *samples++ = kept[(size_t) place * 2 + 1];
    });
    return part.blockSize1 + part.blockSize2;
}

void registerListener (te::Engine& engine) { engine.getPluginManager().createBuiltInType<Listener>(); }
