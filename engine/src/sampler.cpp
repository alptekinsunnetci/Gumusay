// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "sampler.h"
#include "note_tuning.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <numeric>

#include <juce_dsp/juce_dsp.h>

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

    void setSound (AudioBuffer<float> next, double nextRate, std::vector<int> nextPads) override
    {
        {
            const SpinLock::ScopedLockType wait (lock);
            std::swap (sound, next);
            std::swap (pads, nextPads);
            soundRate = nextRate;
            voices = {};
        }
        // The old ones are freed here, not where the sound is calculated.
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
        {
            voices = {};
            pedal = false;
            bend = 0;
        }
        const double bentBefore = bend;

        const auto now = [this] (int setting) { return value (setting, parameters[(size_t) setting]->getCurrentValue()); };
        const bool whole = now (wholeSound) > 0.5;
        if (auto* midi = context.bufferForMidiMessages)
        {
            if (midi->isAllNotesOff)
            {
                for (auto& voice : voices)
                    voice.end = jmin (voice.end, 0);
                pedal = false;
                bend = 0;
            }
            for (auto& message : *midi)
            {
                const int place = jlimit (0, jmax (0, context.bufferNumSamples - 1), roundToInt (message.getTimeStamp() * rate));
                if (message.isNoteOn())
                    start (message.getNoteNumber(), message.getFloatVelocity(), place);
                else if (message.isNoteOff() && ! whole)
                {
                    for (auto& voice : voices)
                        if (voice.note == message.getNoteNumber() && voice.end == never)
                            pedal ? (void) (voice.held = true) : letGo (voice, place);
                }
                else if (message.isSustainPedalOn())
                    pedal = true;
                else if (message.isSustainPedalOff())
                {
                    pedal = false;
                    for (auto& voice : voices)
                        if (voice.held)
                            letGo (voice, place);
                }
                else if (message.isPitchWheel())
                    bend = 2 * (message.getPitchWheelValue() - 8192) / 8192.0;
            }
        }

        const double pitch = now (root) + now (fine) / 100, bright = now (tone);
        const double gain = std::pow (10.0, now (level) / 20);
        const double rise = 1 / jmax (1.0, now (attack) * rate), fall = std::exp (-6.9 / (now (release) * rate)); // 60 dB
        const double pace = bright >= open * 0.999 ? 1 : 1 - std::exp (-MathConstants<double>::twoPi * jmin (bright, rate * 0.45) / rate);
        for (auto& voice : voices)
            if (voice.note >= 0)
            {
                const double higher = pads.empty() ? voice.note - pitch + noteCents[(size_t) (voice.note % 12)] / 100.0 : -now (fine) / 100;
                const auto speed = [&] (double bent) { return std::pow (2.0, (higher + bent) / 12) * soundRate / rate; };
                play (voice, audio, context.bufferStartSample, context.bufferNumSamples, speed (bentBefore), speed (bend), gain, rise, fall, pace);
            }
    }

private:
    static constexpr int never = std::numeric_limits<int>::max();

    struct Voice
    {
        int note = -1;
        int delay = 0;     // samples until it starts
        int end = never;   // samples until it is let go
        int last = 0;      // where its part of the sound ends
        bool held = false; // only by the pedal
        int64 age = 0;
        double position = 0, loudness = 0, rise = 0, fall = 1;
        std::array<std::array<double, 2>, 2> filter {};
    };

    static void letGo (Voice& voice, int place)
    {
        voice.end = place;
        voice.held = false;
    }

    void start (int note, float velocity, int delay)
    {
        const int pad = note - firstPad;
        if (! pads.empty() && (pad < 0 || pad >= (int) pads.size()))
            return;
        // The same key again ends what it played before.
        auto* chosen = &voices[0];
        for (auto& voice : voices)
        {
            if (voice.note == note && voice.end == never)
                letGo (voice, delay);
            if (chosen->note >= 0 && (voice.note < 0 || voice.age > chosen->age))
                chosen = &voice;
        }
        *chosen = {};
        chosen->note = note;
        chosen->delay = delay;
        chosen->loudness = std::pow (velocity, 1.5);
        chosen->last = sound.getNumSamples();
        if (! pads.empty())
        {
            chosen->position = pads[(size_t) pad];
            if (pad + 1 < (int) pads.size())
                chosen->last = pads[(size_t) pad + 1];
        }
    }

    void play (Voice& voice, AudioBuffer<float>& audio, int first, int count, double speed, double nextSpeed, double gain, double rise, double fall, double pace) const
    {
        // A part goes on for a moment into the next one, while it fades.
        const int length = sound.getNumSamples(), over = jmax (1, (int) (0.002 * soundRate)), channels = jmin (2, sound.getNumChannels(), audio.getNumChannels());
        for (int i = voice.delay; i < count; ++i)
        {
            const int whole = (int) voice.position;
            if (whole >= jmin (length, voice.last + over) || voice.fall < 0.001)
            {
                voice = {};
                return;
            }
            voice.rise = jmin (1.0, voice.rise + rise);
            if (i >= voice.end)
                voice.fall *= fall;
            const double part = voice.position - whole, leaving = whole < voice.last ? 1 : 1 - (voice.position - voice.last) / over;
            const double loud = gain * voice.loudness * voice.rise * voice.fall * leaving;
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
            voice.position += speed + (nextSpeed - speed) * i / count;
            ++voice.age;
        }
        voice.delay = jmax (0, voice.delay - count);
        if (voice.end != never)
            voice.end = jmax (0, voice.end - count);
    }

    SpinLock lock;
    AudioBuffer<float> sound;
    std::vector<int> pads;
    double soundRate = 48000, rate = 48000;
    std::array<Voice, 32> voices {};
    bool pedal = false;
    double bend = 0; // in semitones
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
    const auto energyAt = [&] (int place) {
        const auto* data = mono.data() + (size_t) (((double) mono.size() - needed) * place / (places - 1));
        return std::inner_product (data, data + window, data, 0.0);
    };
    double loudest = 0, audible = 0;
    for (int place = 0; place < places; ++place)
        loudest = jmax (loudest, energyAt (place));
    for (int place = 0; place < places; ++place)
    {
        const auto* data = mono.data() + (size_t) (((double) mono.size() - needed) * place / (places - 1));
        const double energy = energyAt (place);
        if (energy / window < 1e-6 || energy < loudest * 0.003)
            continue;
        audible += std::sqrt (energy);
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
    double half = 0, note = heard.back().note;
    for (auto& one : heard)
        if ((half += one.weight) >= all / 2)
        {
            note = one.note;
            break;
        }
    // Drums and melodies have no note that the whole sound could be tuned by.
    double same = 0;
    for (auto& one : heard)
        if (std::abs (one.note - note) < 0.7)
            same += one.weight;
    return same > audible * 0.6 ? note : 0;
}

//==============================================================================
// Where the spectrum grows, after the "SuperFlux" of Böck and Widmer (2013).
std::vector<double> hitsOf (const AudioBuffer<float>& sound, double rate, size_t most)
{
    const int order = jmax (8, roundToInt (std::log2 (rate * 0.021))), size = 1 << order, hop = jmax (1, roundToInt (rate * 0.003));
    const int count = sound.getNumSamples(), channels = sound.getNumChannels();
    if (channels == 0 || count < size)
        return {};
    // With silence before it, so that a hit at the very beginning grows as well.
    std::vector<float> mono ((size_t) (count + 2 * size));
    for (int channel = 0; channel < channels; ++channel)
        FloatVectorOperations::addWithMultiply (mono.data() + size, sound.getReadPointer (channel), 1.0f / (float) channels, count);
    const auto seconds = [&] (double place) { return (place - size) / rate; };

    constexpr int bandCount = 40;
    std::array<int, bandCount + 1> edges {};
    for (int i = 0; i <= bandCount; ++i)
        edges[(size_t) i] = jlimit (1, size / 2, roundToInt (40 * std::pow (jmin (16000.0, rate * 0.45) / 40, (double) i / bandCount) * size / rate));
    dsp::FFT fft (order);
    dsp::WindowingFunction<float> window ((size_t) size, dsp::WindowingFunction<float>::hann);
    std::vector<float> buffer ((size_t) size * 2);
    std::vector<std::array<float, bandCount>> frames ((size_t) ((mono.size() - (size_t) size) / (size_t) hop));
    float loudest = 0;
    for (size_t i = 0; i < frames.size(); ++i)
    {
        std::fill (std::copy_n (mono.begin() + (std::ptrdiff_t) (i * (size_t) hop), size, buffer.begin()), buffer.end(), 0.0f);
        window.multiplyWithWindowingTable (buffer.data(), (size_t) size);
        fft.performFrequencyOnlyForwardTransform (buffer.data(), true);
        for (size_t band = 0; band < bandCount; ++band)
        {
            float sum = 0;
            for (int bin = edges[band]; bin <= jmax (edges[band], edges[band + 1] - 1); ++bin)
                sum = jmax (sum, buffer[(size_t) bin]);
            frames[i][band] = sum;
            loudest = jmax (loudest, sum);
        }
    }
    if (loudest / (float) size < 1e-4f)
        return {};
    for (auto& frame : frames)
        for (auto& value : frame)
            value = std::log10 (1 + 300 * value / loudest);

    // A hit is a frame that has more new sound than those around it.
    const int back = 3, near = roundToInt (0.045 * rate / hop), wide = roundToInt (0.1 * rate / hop), last = (int) frames.size();
    std::vector<double> growth ((size_t) last);
    for (int i = back; i < last; ++i)
        for (size_t band = 0; band < bandCount; ++band)
        {
            const auto& before = frames[(size_t) (i - back)];
            const float known = jmax (before[band], before[band > 0 ? band - 1 : 0], before[jmin (band + 1, (size_t) bandCount - 1)]);
            growth[(size_t) i] += jmax (0.0f, frames[(size_t) i][band] - known) / bandCount;
        }
    const double strongest = *std::max_element (growth.begin(), growth.end());
    struct Hit { double time, strength; };
    std::vector<Hit> hits;
    for (int i = 0; i < last; ++i)
    {
        const auto from = growth.begin() + jmax (0, i - near), to = growth.begin() + jmin (last, i + near + 1), here = growth.begin() + i;
        if (*here < strongest * 0.015 || std::max_element (from, to) != here)
            continue;
        const auto first = growth.begin() + jmax (0, i - wide), end = growth.begin() + jmin (last, i + wide + 1);
        if (*here < 2 * std::accumulate (first, end, 0.0) / (double) (end - first))
            continue;
        // The frame says it to a few milliseconds. The hit begins where the
        // loudness within a millisecond leaves what was there before: that of
        // the whole sound or only of its treble, wherever it stands out most.
        const int step = jmax (1, roundToInt (rate * 0.0005)), begin = jmax (2, i * hop + size / 2 - roundToInt (0.02 * rate));
        const int steps = jmin ((int) (0.032 * rate) / step, ((int) mono.size() - begin) / step - 2);
        int place = begin + roundToInt (0.02 * rate);
        double contrast = 0;
        std::vector<double> loud ((size_t) jmax (0, steps));
        for (int kind = 0; kind < 3 && steps > 0; ++kind)
        {
            for (int k = 0; k < steps; ++k)
            {
                double sum = 0;
                for (int j = begin + k * step; j < begin + (k + 2) * step; ++j)
                {
                    const double x = mono[(size_t) j], y = mono[(size_t) j - 1], z = mono[(size_t) j - 2];
                    sum += square (kind == 0 ? x : kind == 1 ? x - y : x - 2 * y + z);
                }
                loud[(size_t) k] = std::sqrt (sum);
            }
            const auto top = std::max_element (loud.begin(), loud.end());
            // As loud as it was before the hit, at most.
            double before = 0;
            const auto quiet = std::min_element (loud.begin(), top + 1);
            for (auto k = loud.begin(); k < loud.begin() + jmin ((std::ptrdiff_t) 12, top - loud.begin()); ++k)
                before = jmax (before, *k);
            before = jmax (jmin (before, *top * 0.9), *quiet);
            if (*top <= 0 || *top / (before + *top * 0.001) <= contrast)
                continue;
            contrast = *top / (before + *top * 0.001);
            auto k = top;
            while (k > loud.begin() && *k > before + 0.1 * (*top - before))
                --k;
            place = begin + (int) (k - loud.begin()) * step;
        }
        const double time = jmax (0.0, seconds (place));
        if (contrast < 1.6) // Noise that fades grows here and there, but is not louder.
            continue;
        if (time < count / rate - 0.03 && (hits.empty() || time > hits.back().time + 0.045))
            hits.push_back ({ time, *here });
    }
    if (hits.empty())
        return {};
    // What sounds before the first hit is a part of its own.
    if (hits[0].time < 0.03)
        hits[0].time = 0;
    else if (const int before = jmin (count, (int) (hits[0].time * rate)); sound.getMagnitude (0, before) > 0.01f * sound.getMagnitude (0, count))
        hits.insert (hits.begin(), { 0, strongest * 2 });
    if (hits.size() > most)
    {
        std::nth_element (hits.begin(), hits.begin() + (std::ptrdiff_t) most, hits.end(), [] (auto& a, auto& b) { return a.strength > b.strength; });
        hits.resize (most);
        std::sort (hits.begin(), hits.end(), [] (auto& a, auto& b) { return a.time < b.time; });
    }
    std::vector<double> times;
    for (auto& hit : hits)
        times.push_back (hit.time);
    return times;
}
