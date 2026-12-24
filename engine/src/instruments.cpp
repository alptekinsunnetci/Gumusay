// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "instruments.h"

#include <array>
#include <cmath>

namespace te = tracktion;
using namespace juce;

namespace
{

//==============================================================================
// The settings that differ from those of a new 4OSC. Waves: 1 sine, 2 square,
// 3 saw, 4 triangle, 5 noise; the filter is a low-pass, whose frequency is a
// MIDI note.

struct Sound
{
    const char* id;
    const char* name;
    std::vector<std::pair<const char*, double>> settings;
};

const std::vector<Sound>& sounds()
{
    static const std::vector<Sound> list {
        { "electric-piano", "Electric Piano", {
            { "masterLevel", -8 },
            { "waveShape1", 1 }, { "level1", -4 }, { "waveShape2", 1 }, { "tune2", 12 }, { "level2", -20 },
            { "waveShape3", 1 }, { "tune3", 36 }, { "level3", -34 }, { "waveShape4", 4 }, { "level4", -18 },
            { "ampAttack", 0.002 }, { "ampDecay", 1.6 }, { "ampSustain", 15 }, { "ampRelease", 0.25 },
            { "chorusOn", 1 }, { "chorusMix", 0.25 }, { "reverbOn", 1 }, { "reverbSize", 0.4 }, { "reverbWidth", 1 }, { "reverbMix", 0.12 } } },
        { "organ", "Organ", {
            { "masterLevel", -15 },
            { "waveShape1", 1 }, { "level1", -6 }, { "waveShape2", 1 }, { "tune2", 12 }, { "level2", -9 },
            { "waveShape3", 1 }, { "tune3", 19 }, { "level3", -14 }, { "waveShape4", 1 }, { "tune4", 24 }, { "level4", -16 },
            { "ampAttack", 0.004 }, { "ampSustain", 100 }, { "ampRelease", 0.05 }, { "ampVelocity", 40 },
            { "chorusOn", 1 }, { "chosusSpeed", 5.5 }, { "chorusDepth", 1.5 }, { "chorusMix", 0.4 },
            { "reverbOn", 1 }, { "reverbSize", 0.5 }, { "reverbWidth", 1 }, { "reverbMix", 0.12 } } },
        { "bells", "Bells", {
            { "masterLevel", -7 },
            { "waveShape1", 1 }, { "level1", -6 }, { "waveShape2", 1 }, { "tune2", 19 }, { "fineTune2", 12 }, { "level2", -14 },
            { "waveShape3", 1 }, { "tune3", 28 }, { "fineTune3", -20 }, { "level3", -22 },
            { "ampAttack", 0.001 }, { "ampDecay", 2.5 }, { "ampSustain", 0 }, { "ampRelease", 1.5 },
            { "reverbOn", 1 }, { "reverbSize", 0.7 }, { "reverbWidth", 1 }, { "reverbMix", 0.25 } } },
        { "pluck", "Pluck", {
            { "masterLevel", -4 },
            { "waveShape1", 3 }, { "voices1", 2 }, { "detune1", 0.08 }, { "spread1", 60 }, { "level1", -6 },
            { "waveShape2", 2 }, { "tune2", -12 }, { "level2", -16 },
            { "filterType", 1 }, { "filterSlope", 24 }, { "filterFreq", 58 }, { "filterAmount", 0.4 }, { "filterResonance", 15 },
            { "filterAttack", 0 }, { "filterDecay", 0.25 }, { "filterSustain", 0 }, { "filterRelease", 0.2 }, { "filterKey", 40 },
            { "ampAttack", 0.002 }, { "ampDecay", 0.7 }, { "ampSustain", 0 }, { "ampRelease", 0.25 },
            { "reverbOn", 1 }, { "reverbSize", 0.5 }, { "reverbWidth", 1 }, { "reverbMix", 0.18 } } },
        { "bass", "Synth Bass", {
            { "waveShape1", 3 }, { "level1", -6 }, { "waveShape2", 2 }, { "fineTune2", 6 }, { "level2", -12 },
            { "waveShape3", 1 }, { "tune3", -12 }, { "level3", -8 },
            { "filterType", 1 }, { "filterSlope", 24 }, { "filterFreq", 46 }, { "filterAmount", 0.35 }, { "filterResonance", 20 },
            { "filterAttack", 0 }, { "filterDecay", 0.22 }, { "filterSustain", 15 }, { "filterRelease", 0.1 }, { "filterKey", 30 },
            { "ampAttack", 0.002 }, { "ampDecay", 0.3 }, { "ampSustain", 75 }, { "ampRelease", 0.06 }, { "voiceMode", 0 } } },
        { "sub-bass", "Sub Bass", {
            { "waveShape1", 1 }, { "level1", -4 }, { "waveShape2", 4 }, { "level2", -18 },
            { "ampAttack", 0.004 }, { "ampSustain", 90 }, { "ampRelease", 0.08 }, { "voiceMode", 0 } } },
        { "lead", "Lead", {
            { "waveShape1", 3 }, { "voices1", 2 }, { "detune1", 0.1 }, { "level1", -8 }, { "waveShape2", 2 }, { "level2", -14 },
            { "filterType", 1 }, { "filterFreq", 98 }, { "filterResonance", 10 },
            { "ampAttack", 0.005 }, { "ampSustain", 85 }, { "ampRelease", 0.12 }, { "voiceMode", 1 }, { "legato", 50 },
            { "delayOn", 1 }, { "delay", 0.75 }, { "delayFeedback", -14 }, { "delayMix", 0.18 },
            { "reverbOn", 1 }, { "reverbSize", 0.5 }, { "reverbWidth", 1 }, { "reverbMix", 0.12 } } },
        { "strings", "Strings", {
            { "masterLevel", -5 },
            { "waveShape1", 3 }, { "voices1", 4 }, { "detune1", 0.14 }, { "spread1", 80 }, { "level1", -8 },
            { "waveShape2", 3 }, { "tune2", 12 }, { "voices2", 2 }, { "detune2", 0.1 }, { "spread2", 60 }, { "level2", -20 },
            { "filterType", 1 }, { "filterFreq", 92 },
            { "ampAttack", 0.14 }, { "ampSustain", 90 }, { "ampRelease", 0.4 },
            { "chorusOn", 1 }, { "chorusMix", 0.3 }, { "reverbOn", 1 }, { "reverbSize", 0.7 }, { "reverbWidth", 1 }, { "reverbMix", 0.22 } } },
        { "pad", "Warm Pad", {
            { "masterLevel", -9 },
            { "waveShape1", 3 }, { "voices1", 4 }, { "detune1", 0.18 }, { "spread1", 90 }, { "level1", -8 },
            { "waveShape2", 4 }, { "tune2", -12 }, { "level2", -10 },
            { "filterType", 1 }, { "filterFreq", 74 }, { "filterAmount", 0.12 }, { "filterAttack", 1.2 }, { "filterSustain", 100 }, { "filterRelease", 1 },
            { "ampAttack", 0.7 }, { "ampSustain", 90 }, { "ampRelease", 1.4 },
            { "chorusOn", 1 }, { "chorusMix", 0.4 }, { "reverbOn", 1 }, { "reverbSize", 0.85 }, { "reverbWidth", 1 }, { "reverbMix", 0.3 } } },
    };
    return list;
}

//==============================================================================
constexpr double tau = 6.283185307179586;

/// One drum, calculated sample by sample.
struct DrumSound
{
    std::vector<float> samples;
    float left = 1, right = 1;
    int choke = 0; // sounds of the same group end each other
};

struct DrumBuilder
{
    DrumBuilder (double rate, double seconds, int seed) : sampleRate (rate), random (seed), out ((size_t) (rate * seconds)) {}

    template <typename Function> void add (Function&& sample)
    {
        for (size_t i = 0; i < out.size(); ++i)
            out[i] += (float) sample ((double) i / sampleRate);
    }

    /// A tone that falls from one frequency to another.
    void sweep (double from, double to, double fall, double decay, double level)
    {
        double phase = 0;
        add ([&] (double t) {
            phase += tau * (to + (from - to) * std::exp (-t / fall)) / sampleRate;
            return level * std::sin (phase) * std::exp (-t / decay);
        });
    }

    /// Noise between two frequencies, roughly.
    void noise (double low, double high, double decay, double level, double attack = 0.0005)
    {
        const double a = 1 - std::exp (-tau * high / sampleRate), b = 1 - std::exp (-tau * low / sampleRate);
        double top = 0, top2 = 0, bottom = 0, bottom2 = 0;
        add ([&] (double t) {
            const double white = random.nextDouble() * 2 - 1;
            top += a * (white - top);
            top2 += a * (top - top2);
            bottom += b * (top2 - bottom);
            const double once = top2 - bottom;
            bottom2 += b * (once - bottom2);
            return level * (once - bottom2) * std::exp (-t / decay) * jmin (1.0, t / attack);
        });
    }

    /// Six square waves that do not fit together sound like metal.
    void metal (double pitch, double low, double decay, double level)
    {
        const std::array ratios { 2.0, 3.0, 4.16, 5.43, 6.79, 8.21 };
        std::array<double, 6> phases {};
        const double b = 1 - std::exp (-tau * low / sampleRate);
        double bottom = 0, bottom2 = 0;
        add ([&] (double t) {
            double sum = 0;
            for (size_t i = 0; i < ratios.size(); ++i)
            {
                phases[i] = std::fmod (phases[i] + pitch * ratios[i] / sampleRate, 1.0);
                sum += phases[i] < 0.5 ? 1.0 : -1.0;
            }
            sum /= 6;
            bottom += b * (sum - bottom);
            const double once = sum - bottom;
            bottom2 += b * (once - bottom2);
            return level * (once - bottom2) * std::exp (-t / decay);
        });
    }

    DrumSound finish (double peak, double pan = 0, int choke = 0)
    {
        float highest = 1e-6f;
        for (auto s : out)
            highest = jmax (highest, std::abs (s));
        const size_t fade = jmin (out.size(), (size_t) (sampleRate * 0.01)); // no click at the end
        for (size_t i = 0; i < out.size(); ++i)
            out[i] *= (float) peak / highest * jmin (1.0f, (float) (out.size() - i) / (float) fade);
        return { std::move (out), (float) std::cos ((pan + 1) * tau / 8) * 1.414f, (float) std::sin ((pan + 1) * tau / 8) * 1.414f, choke };
    }

    const double sampleRate;
    Random random;
    std::vector<float> out;
};

/// The keys of General MIDI. `deep` gives the long, round sounds of an
/// electronic kit.
std::map<int, DrumSound> buildDrums (double rate, bool deep)
{
    std::map<int, DrumSound> kit;
    const auto make = [rate] (double seconds, int seed) { return DrumBuilder (rate, seconds, seed); };

    for (int note : { 35, 36 })
    {
        auto d = make (deep ? 1.4 : 0.6, note);
        d.sweep (deep ? 130 : 180, deep ? 42 : (note == 35 ? 48 : 54), deep ? 0.03 : 0.035, deep ? 0.42 : 0.16, 1);
        d.noise (800, 6000, 0.004, deep ? 0.15 : 0.5);
        kit[note] = d.finish (0.95);
    }
    for (int note : { 38, 40 })
    {
        auto d = make (0.6, note);
        const double pitch = note == 38 ? 1 : 1.18;
        d.sweep (240 * pitch, 178 * pitch, 0.02, deep ? 0.09 : 0.07, 0.6);
        d.sweep (400 * pitch, 331 * pitch, 0.02, 0.05, 0.35);
        d.noise (deep ? 1800 : 1100, 9000, deep ? 0.09 : 0.12, 1.4);
        kit[note] = d.finish (0.8);
    }
    {
        auto d = make (0.12, 37); // side stick
        d.sweep (1750, 1700, 0.01, 0.012, 1);
        d.sweep (480, 470, 0.01, 0.012, 0.7);
        d.noise (1000, 8000, 0.006, 0.6);
        kit[37] = d.finish (0.6, 0.15);
    }
    {
        auto d = make (0.6, 39); // three hands and a room
        auto burst = make (0.6, 139);
        burst.noise (900, 3200, 0.007, 1);
        for (double delay : { 0.0, 0.011, 0.023 })
            for (size_t i = 0, from = (size_t) (delay * rate); from + i < d.out.size(); ++i)
                d.out[from + i] += burst.out[i];
        auto room = make (0.6, 239);
        room.noise (900, 3200, 0.09, 0.8);
        for (size_t i = 0, from = (size_t) (0.03 * rate); from + i < d.out.size(); ++i)
            d.out[from + i] += room.out[i];
        kit[39] = d.finish (0.65);
    }
    const std::vector<std::pair<int, double>> toms { { 41, 82 }, { 43, 98 }, { 45, 116 }, { 47, 138 }, { 48, 164 }, { 50, 196 } };
    for (size_t i = 0; i < toms.size(); ++i)
    {
        auto d = make (0.9, toms[i].first);
        d.sweep (toms[i].second * 1.6, toms[i].second, 0.04, deep ? 0.3 : 0.22, 1);
        d.noise (500, 5000, 0.012, 0.25);
        kit[toms[i].first] = d.finish (0.75, 0.6 - 0.24 * (double) i);
    }
    for (int note : { 42, 44, 46 })
    {
        const bool open = note == 46;
        auto d = make (open ? 1.2 : 0.25, note);
        d.metal (205, 7000, open ? 0.28 : note == 44 ? 0.025 : 0.04, 1);
        d.noise (7000, 16000, open ? 0.25 : 0.03, deep ? 0.2 : 0.6);
        kit[note] = d.finish (open ? 0.42 : 0.4, 0.25, 1);
    }
    for (int note : { 49, 57, 52, 55 }) // crash, China and splash
    {
        const double length = note == 55 ? 0.3 : 0.75;
        auto d = make (length * 4, note);
        d.metal (note == 57 ? 260 : note == 52 ? 190 : 235, 3500, length, 0.8);
        d.noise (3500, 14000, length * 0.8, 1.2);
        kit[note] = d.finish (0.5, note == 57 || note == 55 ? 0.35 : -0.35);
    }
    for (int note : { 51, 59, 53 })
    {
        auto d = make (2.4, note);
        d.metal (note == 59 ? 330 : 310, 5000, 0.55, note == 53 ? 0.3 : 0.6);
        d.sweep (note == 53 ? 2650 : 3300, note == 53 ? 2650 : 3300, 1, note == 53 ? 0.4 : 0.12, note == 53 ? 0.5 : 0.12);
        kit[note] = d.finish (0.38, -0.3);
    }
    {
        auto d = make (0.3, 54); // tambourine
        d.metal (520, 6500, 0.06, 0.7);
        d.noise (6000, 15000, 0.07, 0.7);
        kit[54] = d.finish (0.4, -0.2);
    }
    {
        auto d = make (0.5, 56); // cowbell
        double a = 0, b = 0;
        d.add ([&] (double t) {
            a = std::fmod (a + 540 / rate, 1.0);
            b = std::fmod (b + 800 / rate, 1.0);
            return ((a < 0.5 ? 1 : -1) + (b < 0.5 ? 1 : -1)) * (0.6 * std::exp (-t / 0.015) + 0.4 * std::exp (-t / 0.09));
        });
        kit[56] = d.finish (0.4, 0.2);
    }
    {
        auto d = make (0.15, 70); // maracas
        d.noise (6000, 14000, 0.025, 1, 0.012);
        kit[70] = d.finish (0.35, 0.3);
    }
    {
        auto d = make (0.15, 75); // claves
        d.sweep (2500, 2500, 1, 0.02, 1);
        kit[75] = d.finish (0.5, -0.25);
    }
    return kit;
}

/// Plays the drums above.
struct DrumPlugin final : te::Plugin
{
    explicit DrumPlugin (te::PluginCreationInfo info) : Plugin (info) {}
    ~DrumPlugin() override { notifyListenersOfDeletion(); }

    static const char* getPluginName() { return "Drums"; }
    static constexpr const char* xmlTypeName = "gumusay-drums";

    String getName() const override { return getPluginName(); }
    String getPluginType() override { return xmlTypeName; }
    String getSelectableDescription() override { return getPluginName(); }
    bool takesMidiInput() override { return true; }
    bool isSynth() override { return true; }
    bool producesAudioWhenNoAudioInput() override { return true; }
    int getNumOutputChannelsGivenInputs (int) override { return 2; }
    BusLayout getBusses() const override { return BusLayout::singleStereoInOut(); }
    double getTailLength() const override { return 2.0; }

    void initialise (const te::PluginInitialisationInfo& info) override
    {
        if (kit.empty() || builtFor != info.sampleRate)
        {
            kit = buildDrums (info.sampleRate, state["kit"].toString() == "deep");
            builtFor = info.sampleRate;
        }
        voices = {};
    }

    void deinitialise() override {}
    void reset() override { voices = {}; }
    void midiPanic() override { voices = {}; }

    void applyToBuffer (const te::PluginRenderContext& context) override
    {
        if (context.destBuffer == nullptr)
            return;
        auto& audio = *context.destBuffer;
        audio.clear (context.bufferStartSample, context.bufferNumSamples);
        if (auto* midi = context.bufferForMidiMessages)
        {
            if (midi->isAllNotesOff)
                voices = {};
            for (auto& message : *midi)
                if (message.isNoteOn())
                    start (message.getNoteNumber(), message.getFloatVelocity(),
                           jlimit (0, context.bufferNumSamples - 1, roundToInt (message.getTimeStamp() * builtFor)));
        }
        for (auto& voice : voices)
            play (voice, audio, context.bufferStartSample, context.bufferNumSamples);
    }

private:
    struct Voice
    {
        const DrumSound* sound = nullptr;
        size_t position = 0;
        int delay = 0; // samples until it starts
        int end = -1;  // samples until another sound ends it; -1 for never
        float gain = 0;
    };

    void start (int note, float velocity, int delay)
    {
        const auto found = kit.find (note);
        if (found == kit.end())
            return;
        auto* free = &voices[0];
        for (auto& voice : voices)
        {
            if (voice.sound != nullptr && found->second.choke != 0 && voice.sound->choke == found->second.choke && voice.end < 0)
                voice.end = delay + fade;
            // One that is not used, or else the one that has played longest.
            if (free->sound != nullptr && (voice.sound == nullptr || voice.position > free->position))
                free = &voice;
        }
        *free = { &found->second, 0, delay, -1, velocity * velocity * 0.7f };
    }

    static void play (Voice& voice, AudioBuffer<float>& audio, int first, int count)
    {
        if (voice.sound == nullptr)
            return;
        auto& samples = voice.sound->samples;
        for (int i = voice.delay; i < count && voice.position < samples.size(); ++i)
        {
            float gain = voice.gain;
            if (voice.end >= 0)
            {
                if (i >= voice.end)
                {
                    voice = {};
                    return;
                }
                gain *= jmin (1.0f, (float) (voice.end - i) / fade);
            }
            const float sample = samples[voice.position++] * gain;
            audio.addSample (0, first + i, sample * voice.sound->left);
            if (audio.getNumChannels() > 1)
                audio.addSample (1, first + i, sample * voice.sound->right);
        }
        voice.delay = jmax (0, voice.delay - count);
        if (voice.end >= 0)
            voice.end -= count;
        if (voice.position >= samples.size())
            voice = {};
    }

    static constexpr int fade = 200;
    std::map<int, DrumSound> kit;
    std::array<Voice, 32> voices {};
    double builtFor = 0;
};

//==============================================================================
struct ProgramPlugin final : te::Plugin
{
    explicit ProgramPlugin (te::PluginCreationInfo info)
        : Plugin (info), channel (jlimit (1, 16, (int) state["channel"])), program (jlimit (0, 127, (int) state["program"])) {}
    ~ProgramPlugin() override { notifyListenersOfDeletion(); }

    static const char* getPluginName() { return "Program"; }
    static constexpr const char* xmlTypeName = "gumusay-program";

    String getName() const override { return getPluginName(); }
    String getPluginType() override { return xmlTypeName; }
    String getSelectableDescription() override { return getPluginName(); }
    bool takesMidiInput() override { return true; }
    int getNumOutputChannelsGivenInputs (int) override { return 0; }
    BusLayout getBusses() const override { return {}; }
    void initialise (const te::PluginInitialisationInfo&) override { chosen = false; }
    void deinitialise() override {}
    void reset() override { chosen = false; }

    void applyToBuffer (const te::PluginRenderContext& context) override
    {
        auto* midi = context.bufferForMidiMessages;
        if (midi == nullptr)
            return;
        for (auto& message : *midi)
            message.setChannel (channel);
        const bool plays = std::any_of (midi->begin(), midi->end(), [] (auto& message) { return message.isNoteOn(); });
        if (chosen || ! plays)
            return;
        // Before the first note, also if that is at the same time.
        te::MidiMessageArray all;
        all.isAllNotesOff = midi->isAllNotesOff;
        all.addMidiMessage (MidiMessage::programChange (channel, program), 0.0, {});
        for (auto& message : *midi)
            all.add (message);
        midi->swapWith (all);
        chosen = true;
    }

    const int channel, program;
    bool chosen = false;
};

} // namespace

//==============================================================================
const std::vector<BuiltInInstrument>& builtInInstruments()
{
    static const auto list = [] {
        std::vector<BuiltInInstrument> all { { "Gumusay:drums", "Drum Kit" }, { "Gumusay:deep-drums", "Electronic Drums" } };
        for (auto& sound : sounds())
            all.push_back ({ std::string ("Gumusay:") + sound.id, sound.name });
        return all;
    }();
    return list;
}

void registerInstruments (te::Engine& engine)
{
    engine.getPluginManager().createBuiltInType<DrumPlugin>();
    engine.getPluginManager().createBuiltInType<ProgramPlugin>();
}

ValueTree createProgram (int channel, int program)
{
    return { te::IDs::PLUGIN, { { te::IDs::type, ProgramPlugin::xmlTypeName }, { "channel", channel }, { "program", program } } };
}

ValueTree createInstrument (const std::string& id)
{
    ValueTree tree (te::IDs::PLUGIN);
    if (id == "Gumusay:drums" || id == "Gumusay:deep-drums")
    {
        tree.setProperty (te::IDs::type, DrumPlugin::xmlTypeName, nullptr);
        tree.setProperty ("kit", id == "Gumusay:drums" ? "natural" : "deep", nullptr);
        return tree;
    }
    for (auto& sound : sounds())
        if (id == std::string ("Gumusay:") + sound.id)
        {
            tree.setProperty (te::IDs::type, te::FourOscPlugin::xmlTypeName, nullptr);
            for (auto& [name, value] : sound.settings)
                tree.setProperty (name, value, nullptr);
            return tree;
        }
    return {};
}
