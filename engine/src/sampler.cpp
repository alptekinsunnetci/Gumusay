// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "sampler.h"

#include <algorithm>
#include <array>
#include <cmath>

namespace te = tracktion;
using namespace juce;

namespace
{

struct SamplerPlugin final : Sampler
{
    explicit SamplerPlugin (te::PluginCreationInfo info) : Sampler (info) { addParameters(); }
    ~SamplerPlugin() override { notifyListenersOfDeletion(); }

    static const char* getPluginName() { return "Sampler"; }
    static constexpr const char* xmlTypeName = "gumusay-sampler";

    static constexpr double open = 20000;
    enum { root, fine, wholeSound, tone, attack, release, level };

    const std::vector<Setting>& settings() const override
    {
        using Scale = Setting::Scale;
        const auto time = [] (double seconds) { return milliseconds (seconds * 1000); };
        static const std::vector<Setting> list {
            { "root", "Root Note", 24, 96, 60, Scale::choices, [] (double value) { return MidiMessage::getMidiNoteName (roundToInt (value), true, true, 3); } },
            { "fine", "Fine Tuning", -50, 50, 0, Scale::even, [] (double value) { return (value >= 0.5 ? "+" : "") + String (roundToInt (value)) + " cent"; } },
            { "whole", "Play to the End", 0, 1, 0, Scale::choices, [] (double value) { return String (value < 0.5 ? "" : "1"); } },
            { "tone", "Tone", 100, open, open, Scale::octaves, [] (double value) { return value >= open * 0.999 ? String() : hertz (value); } },
            { "attack", "Attack", 0.001, 2, 0.001, Scale::octaves, time },
            { "release", "Release", 0.005, 5, 0.08, Scale::octaves, time },
            { "level", "Level", -30, 12, 0, Scale::even, decibels },
        };
        return list;
    }

    String getName() const override { return getPluginName(); }
    String getPluginType() override { return xmlTypeName; }
    String getSelectableDescription() override { return getPluginName(); }
    bool takesMidiInput() override { return true; }
    bool isSynth() override { return true; }
    bool producesAudioWhenNoAudioInput() override { return true; }
    bool noTail() override { return false; }
    double getTailLength() const override { return 5; }
    int getNumOutputChannelsGivenInputs (int) override { return 2; }
    BusLayout getBusses() const override { return BusLayout::singleStereoInOut(); }

    void initialise (const te::PluginInitialisationInfo& info) override
    {
        rate = info.sampleRate;
        voices = {};
    }

    void deinitialise() override {}
    void reset() override { silent = true; }
    void midiPanic() override { silent = true; }

    void setSound (AudioBuffer<float> next, double nextRate) override
    {
        {
            const SpinLock::ScopedLockType wait (lock);
            std::swap (sound, next);
            soundRate = nextRate;
            voices = {};
        }
        // The old one is freed here, not where the sound is calculated.
    }

    void applyToBuffer (const te::PluginRenderContext& context) override
    {
        if (context.destBuffer == nullptr)
            return;
        auto& audio = *context.destBuffer;
        audio.clear (context.bufferStartSample, context.bufferNumSamples);
        const SpinLock::ScopedTryLockType held (lock);
        if (! held.isLocked() || sound.getNumSamples() < 8)
            return;
        if (silent.exchange (false))
            voices = {};

        const auto now = [this] (int setting) { return value (setting, parameters[(size_t) setting]->getCurrentValue()); };
        const bool whole = now (wholeSound) > 0.5;
        if (auto* midi = context.bufferForMidiMessages)
        {
            if (midi->isAllNotesOff)
                for (auto& voice : voices)
                    voice.end = jmin (voice.end, 0);
            for (auto& message : *midi)
            {
                const int place = jlimit (0, jmax (0, context.bufferNumSamples - 1), roundToInt (message.getTimeStamp() * rate));
                if (message.isNoteOn())
                    start (message.getNoteNumber(), message.getFloatVelocity(), place);
                else if (message.isNoteOff() && ! whole)
                    for (auto& voice : voices)
                        if (voice.note == message.getNoteNumber() && voice.end == never)
                            voice.end = place;
            }
        }

        const double pitch = now (root) + now (fine) / 100, bright = now (tone);
        const double gain = std::pow (10.0, now (level) / 20);
        const double rise = 1 / jmax (1.0, now (attack) * rate), fall = std::exp (-6.9 / (now (release) * rate)); // 60 dB
        const double pace = bright >= open * 0.999 ? 1 : 1 - std::exp (-MathConstants<double>::twoPi * jmin (bright, rate * 0.45) / rate);
        for (auto& voice : voices)
            if (voice.note >= 0)
                play (voice, audio, context.bufferStartSample, context.bufferNumSamples, std::pow (2.0, (voice.note - pitch) / 12) * soundRate / rate, gain, rise, fall, pace);
    }

private:
    static constexpr int never = std::numeric_limits<int>::max();

    struct Voice
    {
        int note = -1;
        int delay = 0;     // samples until it starts
        int end = never;   // samples until it is let go
        double position = 0, loudness = 0, rise = 0, fall = 1;
        std::array<std::array<double, 2>, 2> filter {};
    };

    void start (int note, float velocity, int delay)
    {
        // The same key again ends what it played before.
        auto* chosen = &voices[0];
        for (auto& voice : voices)
        {
            if (voice.note == note && voice.end == never)
                voice.end = delay;
            if (chosen->note >= 0 && (voice.note < 0 || voice.position > chosen->position))
                chosen = &voice;
        }
        *chosen = {};
        chosen->note = note;
        chosen->delay = delay;
        chosen->loudness = std::pow (velocity, 1.5);
    }

    void play (Voice& voice, AudioBuffer<float>& audio, int first, int count, double speed, double gain, double rise, double fall, double pace) const
    {
        const int length = sound.getNumSamples(), channels = jmin (2, sound.getNumChannels(), audio.getNumChannels());
        for (int i = voice.delay; i < count; ++i)
        {
            const int whole = (int) voice.position;
            if (whole >= length || voice.fall < 0.001)
            {
                voice = {};
                return;
            }
            voice.rise = jmin (1.0, voice.rise + rise);
            if (i >= voice.end)
                voice.fall *= fall;
            const double part = voice.position - whole, loud = gain * voice.loudness * voice.rise * voice.fall;
            for (int channel = 0; channel < audio.getNumChannels() && channel < 2; ++channel)
            {
                const auto* data = sound.getReadPointer (jmin (channel, channels - 1));
                const auto at = [&] (int place) { return place >= 0 && place < length ? (double) data[place] : 0.0; };
                // A curve through four samples.
                const double a = at (whole - 1), b = at (whole), c = at (whole + 1), d = at (whole + 2);
                double sample = b + 0.5 * part * (c - a + part * (2 * a - 5 * b + 4 * c - d + part * (3 * (b - c) + d - a)));
                if (pace < 1)
                    for (auto& state : voice.filter[(size_t) channel])
                        sample = state += pace * (sample - state);
                audio.addSample (channel, first + i, (float) (sample * loud));
            }
            voice.position += speed;
        }
        voice.delay = jmax (0, voice.delay - count);
        if (voice.end != never)
            voice.end = jmax (0, voice.end - count);
    }

    SpinLock lock;
    AudioBuffer<float> sound;
    double soundRate = 48000, rate = 48000;
    std::array<Voice, 32> voices {};
    std::atomic<bool> silent { false };
};

} // namespace

void registerSampler (te::Engine& engine) { engine.getPluginManager().createBuiltInType<SamplerPlugin>(); }

ValueTree createSampler() { return { te::IDs::PLUGIN, { { te::IDs::type, SamplerPlugin::xmlTypeName } } }; }

//==============================================================================
// YIN, after de Cheveigné and Kawahara (2002): the shortest time after which
// the sound repeats itself. Several places of the sound vote.
double pitchOf (const AudioBuffer<float>& sound, double rate)
{
    // Every few samples are enough for the notes of instruments and voices.
    const int step = jmax (1, (int) (rate / 11025));
    const double slow = rate / step;
    const int channels = sound.getNumChannels();
    if (channels == 0)
        return 0;
    std::vector<float> mono ((size_t) (sound.getNumSamples() / step));
    for (size_t i = 0; i < mono.size(); ++i)
    {
        for (int channel = 0; channel < channels; ++channel)
            for (int j = 0; j < step; ++j)
                mono[i] += sound.getSample (channel, (int) i * step + j);
        mono[i] /= (float) (channels * step);
    }

    const int longest = (int) (slow / 40), shortest = jmax (2, (int) (slow / 1500)), window = longest * 2;
    const int needed = window + longest + 2, places = 24;
    if ((int) mono.size() < needed)
        return 0;
    struct Heard { double note, weight; };
    std::vector<Heard> heard;
    for (int place = 0; place < places; ++place)
    {
        const auto* data = mono.data() + (size_t) (((double) mono.size() - needed) * place / (places - 1));
        double energy = 0;
        for (int i = 0; i < window; ++i)
            energy += data[i] * data[i];
        if (energy / window < 1e-6)
            continue;
        std::vector<double> difference ((size_t) longest + 2, 1.0);
        double sum = 0;
        for (int lag = 1; lag <= longest + 1; ++lag)
        {
            double d = 0;
            for (int i = 0; i < window; ++i)
                d += (data[i] - data[i + lag]) * (data[i] - data[i + lag]);
            sum += d;
            difference[(size_t) lag] = sum > 0 ? d * lag / sum : 1;
        }
        for (int lag = shortest; lag <= longest; ++lag)
            if (difference[(size_t) lag] < 0.15)
            {
                while (lag < longest && difference[(size_t) lag + 1] < difference[(size_t) lag])
                    ++lag;
                const double before = difference[(size_t) lag - 1], here = difference[(size_t) lag], after = difference[(size_t) lag + 1];
                const double bend = before - 2 * here + after;
                const double exact = lag + (bend > 1e-12 ? 0.5 * (before - after) / bend : 0);
                heard.push_back ({ 69 + 12 * std::log2 (slow / exact / 440), std::sqrt (energy) });
                break;
            }
    }
    if (heard.empty())
        return 0;
    // The one in the middle, counted by how loud they are.
    std::sort (heard.begin(), heard.end(), [] (auto& a, auto& b) { return a.note < b.note; });
    double all = 0;
    for (auto& one : heard)
        all += one.weight;
    double half = 0;
    for (auto& one : heard)
        if ((half += one.weight) >= all / 2)
            return one.note;
    return heard.back().note;
}
