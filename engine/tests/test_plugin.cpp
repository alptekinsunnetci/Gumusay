// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

// A plug-in for the tests: it changes the level by one setting, or crashes as
// soon as it is loaded.

#include <juce_audio_utils/juce_audio_utils.h>

using namespace juce;

struct TestPlugin final : AudioProcessor
{
    TestPlugin()
        : AudioProcessor (BusesProperties().withInput ("Input", AudioChannelSet::stereo()).withOutput ("Output", AudioChannelSet::stereo()))
    {
       #if TEST_CRASH
        std::abort();
       #endif
        addParameter (gain = new AudioParameterFloat (ParameterID { "gain", 1 }, "Gain", 0.0f, 1.0f, 0.5f));
    }

    void processBlock (AudioBuffer<float>& audio, MidiBuffer&) override { audio.applyGain (gain->get()); }

    void getStateInformation (MemoryBlock& state) override { MemoryOutputStream (state, false).writeFloat (gain->get()); }
    void setStateInformation (const void* data, int size) override { *gain = MemoryInputStream (data, (size_t) size, false).readFloat(); }

    AudioProcessorEditor* createEditor() override { return new GenericAudioProcessorEditor (*this); }
    bool hasEditor() const override { return true; }
    const String getName() const override { return JucePlugin_Name; }
    void prepareToPlay (double, int) override {}
    void releaseResources() override {}
    double getTailLengthSeconds() const override { return 0; }
    bool acceptsMidi() const override { return false; }
    bool producesMidi() const override { return false; }
    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram (int) override {}
    const String getProgramName (int) override { return {}; }
    void changeProgramName (int, const String&) override {}

    AudioParameterFloat* gain = nullptr;
};

AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new TestPlugin(); }
