// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// The instruments that come with the app: sounds for Tracktion's synthesizer,
// and drums that are calculated, so that no recordings have to be shipped.

#pragma once

#include <tracktion_engine/tracktion_engine.h>

#include <string>
#include <vector>

struct BuiltInInstrument
{
    std::string id;   // what a project keeps
    std::string name;
};

const std::vector<BuiltInInstrument>& builtInInstruments();

/// To be called before the first one is created.
void registerInstruments (tracktion::Engine&);

/// A Tracktion plug-in with the sound of one of them; not valid for others.
juce::ValueTree createInstrument (const std::string& id);
