// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "effects.h"

#include <array>
#include <atomic>
#include <cmath>
#include <complex>
#include <optional>

namespace te = tracktion;
using namespace juce;

using Setting = Adjustable::Setting;
using Scale = Setting::Scale;

double Setting::value (double position) const
{
    position = jlimit (0.0, 1.0, position);
    switch (scale)
    {
        case Scale::octaves: return low * std::pow (high / low, position);
        case Scale::choices: return std::round (low + position * (high - low));
        case Scale::even: break;
    }
    return low + position * (high - low);
}

double Setting::position (double value) const
{
    value = jlimit (low, high, value);
    return scale == Scale::octaves ? std::log (value / low) / std::log (high / low) : (value - low) / (high - low);
}

void EffectPlugin::addParameters()
{
    for (auto& setting : settings())
    {
        auto* parameter = addParam (setting.id, setting.name, { 0.0f, 1.0f },
                                    [&setting] (float position) { return setting.text (setting.value (position)); },
                                    [] (const String& text) { return text.getFloatValue(); });
        parameter->setParameter ((float) setting.position (setting.normal), dontSendNotification);
        parameters.push_back (parameter);
    }
}

String hertz (double value)
{
    return value < 1000 ? String (roundToInt (value)) + " Hz" : String (value / 1000, value < 10000 ? 2 : 1) + " kHz";
}
String decibels (double value) { return (value > 0.05 ? "+" : "") + String (std::abs (value) < 0.05 ? 0.0 : value, 1) + " dB"; }
String milliseconds (double value)
{
    return value < 1000 ? String (value, value < 10 ? 1 : 0) + " ms" : String (value / 1000, 2) + " s";
}
String percent (double value) { return String (roundToInt (value * 100)) + " %"; }

namespace
{

String number (double value) { return String (value, 2); }
String onOff (double value) { return value < 0.5 ? "" : "1"; }

double toGain (double db) { return std::pow (10.0, db / 20); }

//==============================================================================
/// Every so many samples the settings take a step to where they should be.
constexpr int stepLength = 32;

/// Handles the settings; `Kernel` calculates the sound. It has
///   static constexpr const char* id, name, xml;
///   static std::vector<Setting> settings();
///   void prepare (double rate);
///   void update (const Values&, double secondsPerQuarter);   every few samples
///   void clear();   forgets the sound
///   void process (float* left, float* right, int count);
///   double tail() const;
/// and if it needs them
///   static constexpr double latency;   in seconds
///   void at (double quarters);         where the song is, before each block
/// One that follows another track has instead
///   void process (float* left, float* right, const float* keyLeft, const float* keyRight, int count);
/// where the keys are null while there is no such track.
template <typename Kernel>
struct EffectOf final : EffectPlugin
{
    explicit EffectOf (te::PluginCreationInfo info) : EffectPlugin (info)
    {
        addParameters();
        values.resize (parameters.size());
    }

    ~EffectOf() override { notifyListenersOfDeletion(); }

    static const char* getPluginName() { return Kernel::name; }
    static constexpr const char* xmlTypeName = Kernel::xml;

    const std::vector<Setting>& settings() const override
    {
        static const auto list = Kernel::settings();
        return list;
    }

    String getName() const override { return Kernel::name; }
    String getPluginType() override { return xmlTypeName; }
    String getSelectableDescription() override { return Kernel::name; }
    int getNumOutputChannelsGivenInputs (int channels) override { return jmin (channels, 2); }
    BusLayout getBusses() const override { return BusLayout::singleStereoInOut(); }
    bool noTail() override { return kernel.tail() <= 0; }
    double getTailLength() const override { return kernel.tail(); }

    /// The other tracks wait as long.
    double getLatencySeconds() override
    {
        if constexpr (requires { Kernel::latency; })
            return roundToInt (Kernel::latency * rate) / rate;
        return 0;
    }

    void initialise (const te::PluginInitialisationInfo& info) override
    {
        rate = info.sampleRate;
        kernel = Kernel();
        kernel.prepare (rate);
        tempo = std::make_unique<te::tempo::Sequence::Position> (te::createPosition (edit.tempoSequence));
        spare.setSize (1, stepLength);
        reset();
    }

    void deinitialise() override {}

    /// Can come while the sound is calculated.
    void reset() override { forget = true; }

    void applyToBuffer (const te::PluginRenderContext& context) override
    {
        if (context.destBuffer == nullptr || context.bufferNumSamples == 0)
            return;
        auto& audio = *context.destBuffer;
        ScopedNoDenormals quick;
        if (forget.exchange (false))
        {
            kernel.clear();
            fresh = true;
        }
        double newQuarter = quarter;
        if (tempo != nullptr)
        {
            tempo->set (context.editTime.getStart());
            newQuarter = 60.0 / jlimit (10.0, 1000.0, tempo->getTempo());
        }
        if constexpr (requires { kernel.at (0.0); })
            beats = tempo != nullptr && (context.isPlaying || context.isRendering) ? std::optional (tempo->getPPQTime()) : std::nullopt;
        bool changed = fresh || ! approximatelyEqual (newQuarter, quarter);
        quarter = newQuarter;
        // A step to the wanted value takes away about a tenth of what is left.
        const double pace = 1 - std::exp (-stepLength / (0.008 * rate));
        for (int done = 0; done < context.bufferNumSamples;)
        {
            const int count = jmin (stepLength, context.bufferNumSamples - done);
            for (size_t i = 0; i < parameters.size(); ++i)
            {
                const double wanted = parameters[i]->getCurrentValue();
                auto& value = values[i];
                if (value == wanted && ! fresh)
                    continue;
                changed = true;
                value = fresh || settings()[i].scale == Scale::choices || std::abs (wanted - value) < 1e-5 ? wanted : value + pace * (wanted - value);
            }
            if (changed)
                kernel.update (*this, quarter);
            changed = fresh = false;
            if constexpr (requires { kernel.at (0.0); })
                if (beats && done == 0)
                    kernel.at (*beats);
            auto* left = audio.getWritePointer (0, context.bufferStartSample + done);
            auto* right = spare.getWritePointer (0);
            if (audio.getNumChannels() > 1)
                right = audio.getWritePointer (1, context.bufferStartSample + done);
            else
                FloatVectorOperations::copy (right, left, count);
            if constexpr (requires { kernel.process (left, right, left, right, count); })
            {
                // What comes in through the side-chain is behind the two channels.
                const auto key = [&] (int channel) {
                    return channel < audio.getNumChannels() ? audio.getReadPointer (channel, context.bufferStartSample + done) : nullptr;
                };
                kernel.process (left, right, key (2), key (3), count);
            }
            else
                kernel.process (left, right, count);
            done += count;
        }
        for (int channel = 2; channel < audio.getNumChannels(); ++channel)
            audio.clear (channel, context.bufferStartSample, context.bufferNumSamples);
    }

    /// For the kernel: a setting in its own unit.
    double operator[] (const char* id) const
    {
        for (size_t i = 0; i < values.size(); ++i)
            if (std::strcmp (settings()[i].id, id) == 0)
                return settings()[i].value (values[i]);
        jassertfalse;
        return 0;
    }

    bool isFresh() const { return fresh; }

    bool response (double frequency, double& db) override
    {
        if constexpr (requires { Kernel::response (*this, 0.0, 0.0); })
        {
            struct Wanted
            {
                const EffectOf& effect;
                double operator[] (const char* id) const
                {
                    for (size_t i = 0; i < effect.parameters.size(); ++i)
                        if (std::strcmp (effect.settings()[i].id, id) == 0)
                            return effect.settings()[i].value (effect.parameters[i]->getCurrentValue());
                    return 0;
                }
            };
            db = Kernel::response (Wanted { *this }, frequency, rate);
            return true;
        }
        return false;
    }

    float reduction() override
    {
        if constexpr (requires { kernel.reduced; })
            return kernel.reduced.exchange (0);
        return 0;
    }

private:
    Kernel kernel;
    std::vector<double> values;
    std::unique_ptr<te::tempo::Sequence::Position> tempo;
    AudioBuffer<float> spare;
    double rate = 48000, quarter = 0.5;
    std::optional<double> beats;
    bool fresh = true;
    std::atomic<bool> forget { true };
};

/// A number that the picture of the effect reads while it plays.
struct Shared
{
    std::atomic<float> value { 0 };
    Shared() = default;
    Shared& operator= (Shared&& other) { value = other.value.load(); return *this; }
    void raise (float other) { if (other > value.load (std::memory_order_relaxed)) value = other; }
    float exchange (float other) { return value.exchange (other); }
};

//==============================================================================
/// A filter after Robert Bristow-Johnson's cookbook.
struct Biquad
{
    enum class Kind { lowCut, lowShelf, bell, highShelf, highCut };

    double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
    double state[2][2] {};

    void set (Kind kind, double frequency, double q, double db, double rate)
    {
        const double w = MathConstants<double>::twoPi * jmin (frequency, rate * 0.49) / rate, c = std::cos (w), alpha = std::sin (w) / (2 * q);
        const double a = std::pow (10.0, db / 40), root = 2 * std::sqrt (a) * alpha;
        double a0 = 1;
        switch (kind)
        {
            case Kind::lowCut:
                b0 = b2 = (1 + c) / 2; b1 = -(1 + c);
                a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha;
                break;
            case Kind::highCut:
                b0 = b2 = (1 - c) / 2; b1 = 1 - c;
                a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha;
                break;
            case Kind::bell:
                b0 = 1 + alpha * a; b1 = a1 = -2 * c; b2 = 1 - alpha * a;
                a0 = 1 + alpha / a; a2 = 1 - alpha / a;
                break;
            case Kind::lowShelf:
                b0 = a * ((a + 1) - (a - 1) * c + root); b1 = 2 * a * ((a - 1) - (a + 1) * c); b2 = a * ((a + 1) - (a - 1) * c - root);
                a0 = (a + 1) + (a - 1) * c + root; a1 = -2 * ((a - 1) + (a + 1) * c); a2 = (a + 1) + (a - 1) * c - root;
                break;
            case Kind::highShelf:
                b0 = a * ((a + 1) + (a - 1) * c + root); b1 = -2 * a * ((a - 1) + (a + 1) * c); b2 = a * ((a + 1) + (a - 1) * c - root);
                a0 = (a + 1) - (a - 1) * c + root; a1 = 2 * ((a - 1) - (a + 1) * c); a2 = (a + 1) - (a - 1) * c - root;
                break;
        }
        b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0;
    }

    void clear() { state[0][0] = state[0][1] = state[1][0] = state[1][1] = 0; }

    double process (double in, int channel)
    {
        auto& s = state[channel];
        const double out = b0 * in + s[0];
        s[0] = b1 * in - a1 * out + s[1];
        s[1] = b2 * in - a2 * out;
        return out;
    }

    double response (double frequency, double rate) const
    {
        const auto z = std::polar (1.0, -MathConstants<double>::twoPi * frequency / rate);
        return 20 * std::log10 (jmax (1e-6, std::abs ((b0 + z * (b1 + z * b2)) / (1.0 + z * (a1 + z * a2)))));
    }
};

struct Equalizer
{
    static constexpr auto *id = "Gumusay:eq", *name = "Equalizer", *xml = "gumusay-eq";

    static constexpr double lowest = 20, highest = 20000;

    static std::vector<Setting> settings()
    {
        const auto cutLow = [] (double value) { return value <= lowest * 1.001 ? String() : hertz (value); };
        const auto cutHigh = [] (double value) { return value >= highest * 0.999 ? String() : hertz (value); };
        return {
            { "lowCut", "Low Cut", lowest, 1000, lowest, Scale::octaves, cutLow },
            { "lowFrequency", "Low Frequency", 30, 500, 120, Scale::octaves, hertz },
            { "lowGain", "Low Gain", -18, 18, 0, Scale::even, decibels },
            { "firstFrequency", "Mid 1 Frequency", 60, 8000, 400, Scale::octaves, hertz },
            { "firstGain", "Mid 1 Gain", -18, 18, 0, Scale::even, decibels },
            { "firstWidth", "Mid 1 Q", 0.3, 10, 1, Scale::octaves, number },
            { "secondFrequency", "Mid 2 Frequency", 200, 16000, 2500, Scale::octaves, hertz },
            { "secondGain", "Mid 2 Gain", -18, 18, 0, Scale::even, decibels },
            { "secondWidth", "Mid 2 Q", 0.3, 10, 1, Scale::octaves, number },
            { "highFrequency", "High Frequency", 1500, 16000, 8000, Scale::octaves, hertz },
            { "highGain", "High Gain", -18, 18, 0, Scale::even, decibels },
            { "highCut", "High Cut", 1000, highest, highest, Scale::octaves, cutHigh },
        };
    }

    struct Bands
    {
        std::array<Biquad, 6> filters;
        std::array<bool, 6> on {};

        template <typename Values> void set (const Values& values, double rate)
        {
            const double flat = 1 / MathConstants<double>::sqrt2;
            const auto use = [&] (size_t i, bool used, Biquad::Kind kind, double frequency, double q, double db) {
                on[i] = used;
                filters[i].set (kind, frequency, q, db, rate);
            };
            using Kind = Biquad::Kind;
            const double lowCut = values["lowCut"], highCut = values["highCut"];
            use (0, lowCut > lowest * 1.001, Kind::lowCut, lowCut, flat, 0);
            use (1, std::abs (values["lowGain"]) > 0.01, Kind::lowShelf, values["lowFrequency"], flat, values["lowGain"]);
            use (2, std::abs (values["firstGain"]) > 0.01, Kind::bell, values["firstFrequency"], values["firstWidth"], values["firstGain"]);
            use (3, std::abs (values["secondGain"]) > 0.01, Kind::bell, values["secondFrequency"], values["secondWidth"], values["secondGain"]);
            use (4, std::abs (values["highGain"]) > 0.01, Kind::highShelf, values["highFrequency"], flat, values["highGain"]);
            use (5, highCut < highest * 0.999, Kind::highCut, highCut, flat, 0);
        }
    };

    template <typename Values> static double response (const Values& values, double frequency, double rate)
    {
        Bands bands;
        bands.set (values, rate);
        double db = 0;
        for (size_t i = 0; i < bands.filters.size(); ++i)
            if (bands.on[i])
                db += bands.filters[i].response (frequency, rate);
        return db;
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { for (auto& filter : bands.filters) filter.clear(); }
    template <typename Values> void update (const Values& values, double) { bands.set (values, rate); }

    void process (float* left, float* right, int count)
    {
        for (size_t band = 0; band < bands.filters.size(); ++band)
        {
            auto& filter = bands.filters[band];
            if (! bands.on[band])
            {
                filter.clear();
                continue;
            }
            for (int i = 0; i < count; ++i)
            {
                left[i] = (float) filter.process (left[i], 0);
                right[i] = (float) filter.process (right[i], 1);
            }
        }
    }

    double tail() const { return 0; }

    Bands bands;
    double rate = 48000;
};

//==============================================================================
/// Both channels get the same gain, so that nothing moves sideways.
struct Compressor
{
    static constexpr auto *id = "Gumusay:compressor", *name = "Compressor", *xml = "gumusay-compressor";

    static std::vector<Setting> settings()
    {
        return {
            { "threshold", "Threshold", -60, 0, -18, Scale::even, decibels },
            { "ratio", "Ratio", 1, 20, 3, Scale::octaves, [] (double value) { return String (value, 1) + " : 1"; } },
            { "attack", "Attack", 0.1, 200, 10, Scale::octaves, milliseconds },
            { "release", "Release", 10, 1000, 120, Scale::octaves, milliseconds },
            { "gain", "Gain", -12, 24, 0, Scale::even, decibels },
            { "mix", "Mix", 0, 1, 1, Scale::even, percent },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { peak = less = 0; }

    template <typename Values> void update (const Values& values, double)
    {
        threshold = values["threshold"];
        slope = 1 - 1 / values["ratio"];
        attack = std::exp (-1000 / (values["attack"] * rate));
        release = std::exp (-1000 / (values["release"] * rate));
        gain = toGain (values["gain"]);
        mix = values["mix"];
    }

    void process (float* left, float* right, int count)
    {
        constexpr double knee = 6;
        double most = 0;
        for (int i = 0; i < count; ++i)
        {
            const double level = 20 * std::log10 (jmax (1e-6, (double) std::abs (left[i]), (double) std::abs (right[i])));
            const double over = level - threshold;
            const double wanted = over <= -knee / 2 ? 0 : over >= knee / 2 ? slope * over : slope * (over + knee / 2) * (over + knee / 2) / (2 * knee);
            // The peak falls slowly, and what follows it needs its time to rise.
            peak = jmax (wanted, release * peak + (1 - release) * wanted);
            less = attack * less + (1 - attack) * peak;
            most = jmax (most, less);
            const double factor = 1 - mix + mix * gain * toGain (-less);
            left[i] = (float) (left[i] * factor);
            right[i] = (float) (right[i] * factor);
        }
        reduced.raise ((float) most);
    }

    double tail() const { return 0; }

    double rate = 48000, threshold = 0, slope = 0, attack = 0, release = 0, gain = 1, mix = 1;
    double peak = 0, less = 0;
    Shared reduced;
};

//==============================================================================
/// Closes when it is quiet, as between the words of a singer.
struct Gate
{
    static constexpr auto *id = "Gumusay:gate", *name = "Noise Gate", *xml = "gumusay-gate";

    static std::vector<Setting> settings()
    {
        return {
            { "threshold", "Threshold", -80, 0, -45, Scale::even, decibels },
            { "range", "Range", -80, 0, -40, Scale::even, decibels },
            { "attack", "Attack", 0.1, 50, 1, Scale::octaves, milliseconds },
            { "hold", "Hold", 1, 1000, 80, Scale::octaves, milliseconds },
            { "release", "Release", 5, 2000, 150, Scale::octaves, milliseconds },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { db = range; open = 0; }

    template <typename Values> void update (const Values& values, double)
    {
        opens = toGain (values["threshold"]);
        closes = opens * toGain (-4); // so that it does not flutter
        range = values["range"];
        attack = std::exp (-1000 / (values["attack"] * rate));
        release = std::exp (-1000 / (values["release"] * rate));
        hold = roundToInt (values["hold"] * rate / 1000);
    }

    void process (float* left, float* right, int count)
    {
        double most = 0;
        for (int i = 0; i < count; ++i)
        {
            const double level = jmax (std::abs (left[i]), std::abs (right[i]));
            if (level >= opens || (open > 0 && level >= closes))
                open = hold;
            else
                open = jmax (0, open - 1);
            const double wanted = open > 0 ? 0 : range, pace = open > 0 ? attack : release;
            db = pace * db + (1 - pace) * wanted;
            most = jmax (most, -db);
            const auto factor = (float) toGain (db);
            left[i] *= factor;
            right[i] *= factor;
        }
        reduced.raise ((float) most);
    }

    double tail() const { return 0; }

    double rate = 48000, opens = 0, closes = 0, range = 0, attack = 0, release = 0, db = 0;
    int hold = 1, open = 0;
    Shared reduced;
};

//==============================================================================
/// Makes sharp s sounds softer: what is above a frequency gets quieter while it
/// is nearly all that there is. A soft voice is treated like a loud one,
/// because only the share of the highs counts.
struct DeEsser
{
    static constexpr auto *id = "Gumusay:de-esser", *name = "De-Esser", *xml = "gumusay-de-esser";

    static std::vector<Setting> settings()
    {
        return {
            { "frequency", "Frequency", 2000, 12000, 5000, Scale::octaves, hertz },
            { "threshold", "Threshold", -24, 0, -7, Scale::even, decibels },
            { "range", "Range", -24, 0, -8, Scale::even, decibels },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear()
    {
        filter.clear();
        shelf.clear();
        all = highs = db = 0;
    }

    template <typename Values> void update (const Values& values, double)
    {
        frequency = values["frequency"];
        filter.set (Biquad::Kind::lowCut, frequency, 1 / MathConstants<double>::sqrt2, 0, rate);
        threshold = values["threshold"];
        range = values["range"];
        // The levels are those of some milliseconds; an s begins that quickly.
        smooth = std::exp (-1000 / (3 * rate));
        attack = std::exp (-1000 / (1 * rate));
        release = std::exp (-1000 / (40 * rate));
    }

    void process (float* left, float* right, int count)
    {
        double most = 0;
        for (int i = 0; i < count; ++i)
        {
            const double a = filter.process (left[i], 0), b = filter.process (right[i], 1);
            all = smooth * all + (1 - smooth) * ((double) left[i] * left[i] + (double) right[i] * right[i]);
            highs = smooth * highs + (1 - smooth) * (a * a + b * b);
            // Below -70 dB there is nothing but noise.
            const double over = highs > 2e-7 ? 10 * std::log10 (highs / jmax (all, highs)) - threshold : 0;
            const double wanted = jlimit (range, 0.0, -2 * over);
            const double pace = wanted < db ? attack : release;
            db = pace * db + (1 - pace) * wanted;
            most = jmax (most, -db);
        }
        // The highs are taken down as with an equalizer, which leaves the sound
        // as it is while there is nothing to do.
        shelf.set (Biquad::Kind::highShelf, 0.8 * frequency, 1 / MathConstants<double>::sqrt2, db, rate);
        for (int i = 0; i < count; ++i)
        {
            left[i] = (float) shelf.process (left[i], 0);
            right[i] = (float) shelf.process (right[i], 1);
        }
        reduced.raise ((float) most);
    }

    double tail() const { return 0; }

    double rate = 48000, frequency = 5000, threshold = 0, range = 0, smooth = 0, attack = 0, release = 0;
    double all = 0, highs = 0, db = 0;
    Biquad filter, shelf;
    Shared reduced;
};

//==============================================================================
/// Gets quieter while another track is heard, such as music under a voice.
struct Ducker
{
    static constexpr auto *id = "Gumusay:ducker", *name = "Ducker", *xml = "gumusay-ducker";

    static std::vector<Setting> settings()
    {
        return {
            { "threshold", "Threshold", -60, 0, -36, Scale::even, decibels },
            { "range", "Range", -40, 0, -8, Scale::even, decibels },
            { "attack", "Attack", 1, 500, 40, Scale::octaves, milliseconds },
            { "hold", "Hold", 1, 2000, 250, Scale::octaves, milliseconds },
            { "release", "Release", 10, 3000, 400, Scale::octaves, milliseconds },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { level = db = wanted = 0; left = 0; }

    template <typename Values> void update (const Values& values, double)
    {
        threshold = values["threshold"];
        range = values["range"];
        attack = std::exp (-1000 / (values["attack"] * rate));
        release = std::exp (-1000 / (values["release"] * rate));
        hold = roundToInt (values["hold"] * rate / 1000);
        // The lowest tones do not fall below the threshold between their waves.
        fall = std::exp (-1000 / (20 * rate));
    }

    void process (float* leftSide, float* rightSide, const float* keyLeft, const float* keyRight, int count)
    {
        double most = 0;
        for (int i = 0; i < count; ++i)
        {
            level = jmax (fall * level, keyLeft != nullptr ? (double) std::abs (keyLeft[i]) : 0.0, keyRight != nullptr ? (double) std::abs (keyRight[i]) : 0.0);
            // All of it from 6 dB over the threshold on.
            const double over = level > 1e-5 ? 20 * std::log10 (level) - threshold : -1;
            const double now = range * jlimit (0.0, 1.0, over / 6);
            if (now <= wanted)
            {
                wanted = now;
                left = hold;
            }
            else if (--left <= 0)
                wanted = now;
            const double pace = wanted < db ? attack : release;
            db = pace * db + (1 - pace) * wanted;
            most = jmax (most, -db);
            const auto factor = (float) toGain (db);
            leftSide[i] *= factor;
            rightSide[i] *= factor;
        }
        reduced.raise ((float) most);
    }

    double tail() const { return 0; }

    double rate = 48000, threshold = 0, range = 0, attack = 0, release = 0, fall = 0, level = 0, wanted = 0, db = 0;
    int hold = 1, left = 0;
    Shared reduced;
};

//==============================================================================
/// The past of a sound.
struct DelayLine
{
    std::vector<float> samples;
    size_t next = 0;

    void prepare (int length) { samples.assign ((size_t) nextPowerOfTwo (length + 4), 0.0f); }
    void clear() { std::fill (samples.begin(), samples.end(), 0.0f); }
    void write (double sample)
    {
        samples[next] = (float) sample;
        next = (next + 1) & (samples.size() - 1);
    }
    /// What was written so many calls ago; 1 is the newest.
    double read (int age) const { return samples[(next - (size_t) age) & (samples.size() - 1)]; }
    double read (double age) const
    {
        const int whole = (int) age;
        const double part = age - whole;
        return read (whole) + part * (read (whole + 1) - read (whole));
    }
};

/// A filter of the first order.
struct Smoother
{
    double state = 0;
    double low (double in, double pace) { return state += pace * (in - state); }
};
double paceFor (double frequency, double rate) { return 1 - std::exp (-MathConstants<double>::twoPi * frequency / rate); }

//==============================================================================
/// Eight delay lines that feed each other. Every one loses as much as its
/// length asks for, so that the sound falls by 60 dB in the given time.
struct Reverb
{
    static constexpr auto *id = "Gumusay:reverb", *name = "Reverb", *xml = "gumusay-reverb";

    static std::vector<Setting> settings()
    {
        return {
            { "decay", "Decay", 0.2, 12, 1.8, Scale::octaves, [] (double value) { return String (value, 1) + " s"; } },
            { "before", "Pre-Delay", 0, 200, 15, Scale::even, [] (double value) { return String (roundToInt (value)) + " ms"; } },
            { "tone", "Tone", 1000, 16000, 6000, Scale::octaves, hertz },
            { "lowCut", "Low Cut", 20, 1000, 150, Scale::octaves, hertz },
            { "width", "Width", 0, 1, 1, Scale::even, percent },
            { "mix", "Mix", 0, 1, 0.25, Scale::even, percent },
        };
    }

    static constexpr int lines = 8;

    void clear()
    {
        for (auto& one : line) one.clear();
        for (auto& one : before) one.clear();
        for (auto& side : blur) for (auto& one : side) one.line.clear();
        high = {};
        low = {};
    }

    void prepare (double sampleRate)
    {
        rate = sampleRate;
        constexpr std::array lengths { 0.0297, 0.0371, 0.0411, 0.0437, 0.0533, 0.0617, 0.0683, 0.0797 };
        constexpr std::array spread { 0.0047, 0.0036, 0.0127, 0.0093 };
        for (size_t i = 0; i < lines; ++i)
        {
            length[i] = lengths[i] * rate;
            line[i].prepare ((int) length[i] + 64);
        }
        for (size_t channel = 0; channel < 2; ++channel)
        {
            before[channel].prepare ((int) (0.2 * rate) + 64);
            for (size_t i = 0; i < spread.size(); ++i)
            {
                // The channels differ a little.
                blur[channel][i].length = (int) (spread[i] * rate * (channel == 0 ? 1 : 1.07));
                blur[channel][i].line.prepare (blur[channel][i].length + 4);
            }
        }
    }

    template <typename Values> void update (const Values& values, double)
    {
        decay = values["decay"];
        double kept = 0;
        for (size_t i = 0; i < lines; ++i)
        {
            keep[i] = std::pow (10.0, -3 * length[i] / rate / decay);
            kept += keep[i] * keep[i] / lines;
        }
        // About as loud as what goes in, however long it is.
        level = 1.6 * std::sqrt (1 - kept);
        start = values["before"] * rate / 1000;
        damp = paceFor (values["tone"], rate);
        cut = paceFor (values["lowCut"], rate);
        const double mix = values["mix"], width = values["width"];
        dry = std::cos (mix * MathConstants<double>::halfPi);
        const double wet = std::sin (mix * MathConstants<double>::halfPi) * level;
        same = wet * (1 + width) / 2;
        other = wet * (1 - width) / 2;
    }

    void process (float* left, float* right, int count)
    {
        for (int i = 0; i < count; ++i)
        {
            std::array<double, 2> in { left[i], right[i] };
            for (size_t channel = 0; channel < 2; ++channel)
            {
                before[channel].write (in[channel]);
                double sample = before[channel].read (1 + start);
                sample -= low[channel].low (sample, cut);
                for (auto& pass : blur[channel])
                    sample = pass.process (sample);
                in[channel] = sample;
            }
            turn += 0.7 / rate;
            turn -= std::floor (turn);
            const double sway = 6 * std::sin (MathConstants<double>::twoPi * turn);
            std::array<double, lines> out;
            double sum = 0;
            for (size_t n = 0; n < lines; ++n)
            {
                // Two of them sway, or single tones would ring.
                const double age = length[n] + (n == 2 ? sway : n == 5 ? -sway : 0);
                out[n] = high[n].low (line[n].read (age), damp) * keep[n];
                sum += out[n];
            }
            for (size_t n = 0; n < lines; ++n)
                line[n].write (out[n] - sum * 2 / lines + in[n % 2] * (n % 4 < 2 ? 0.5 : -0.5));
            const double l = out[0] - out[2] + out[4] - out[6], r = out[1] - out[3] + out[5] - out[7];
            left[i] = (float) (dry * left[i] + same * l + other * r);
            right[i] = (float) (dry * right[i] + same * r + other * l);
        }
    }

    double tail() const { return decay + 0.2; }

    /// Makes a click a short noise, without changing how loud a tone is.
    struct Blur
    {
        DelayLine line;
        int length = 1;
        double process (double in)
        {
            const double old = line.read (length), now = in - 0.62 * old;
            line.write (now);
            return old + 0.62 * now;
        }
    };

    double rate = 48000, decay = 1, level = 1, start = 0, damp = 1, cut = 0, dry = 1, same = 0, other = 0, turn = 0;
    std::array<DelayLine, lines> line;
    std::array<double, lines> length {}, keep {};
    std::array<Smoother, lines> high;
    std::array<DelayLine, 2> before;
    std::array<Smoother, 2> low;
    std::array<std::array<Blur, 4>, 2> blur;
};

//==============================================================================
struct Echo
{
    static constexpr auto *id = "Gumusay:delay", *name = "Delay", *xml = "gumusay-delay";

    /// In quarter notes; the first follows the time instead.
    static constexpr std::array<std::pair<const char*, double>, 11> notes {{
        { "", 0 }, { "1/32", 0.125 }, { "1/16", 0.25 }, { "1/8T", 1.0 / 3 }, { "1/8", 0.5 }, { "1/8D", 0.75 },
        { "1/4T", 2.0 / 3 }, { "1/4", 1 }, { "1/4D", 1.5 }, { "1/2", 2 }, { "1/1", 4 } }};
    static constexpr double longest = 12; // seconds

    void clear()
    {
        for (auto& one : line) one.clear();
        tops = bottoms = {};
    }

    static std::vector<Setting> settings()
    {
        return {
            { "note", "Note", 0, notes.size() - 1.0, 4, Scale::choices,
              [] (double value) { return String (notes[(size_t) jlimit (0, (int) notes.size() - 1, roundToInt (value))].first); } },
            { "time", "Time", 10, 2000, 350, Scale::octaves, milliseconds },
            { "feedback", "Feedback", 0, 0.95, 0.35, Scale::even, percent },
            { "tone", "Tone", 500, 20000, 6000, Scale::octaves, hertz },
            { "lowCut", "Low Cut", 20, 2000, 100, Scale::octaves, hertz },
            { "sides", "Ping-Pong", 0, 1, 0, Scale::choices, onOff },
            { "mix", "Mix", 0, 1, 0.25, Scale::even, percent },
        };
    }

    void prepare (double sampleRate)
    {
        rate = sampleRate;
        for (auto& side : line)
            side.prepare ((int) (longest * rate) + 64);
    }

    template <typename Values> void update (const Values& values, double quarter)
    {
        const auto note = notes[(size_t) roundToInt (values["note"])].second;
        wanted = jlimit (1.0, longest * rate, (note > 0 ? note * quarter : values["time"] / 1000) * rate);
        if (values.isFresh())
            age = wanted;
        feedback = values["feedback"];
        high = paceFor (values["tone"], rate);
        cut = paceFor (values["lowCut"], rate);
        sides = values["sides"] > 0.5;
        const double mix = values["mix"];
        dry = std::cos (mix * MathConstants<double>::halfPi);
        wet = std::sin (mix * MathConstants<double>::halfPi);
        glide = 1 - std::exp (-1 / (0.05 * rate));
    }

    void process (float* left, float* right, int count)
    {
        for (int i = 0; i < count; ++i)
        {
            // Another time sounds like a tape that changes its speed.
            age += std::abs (wanted - age) < 0.01 ? wanted - age : glide * (wanted - age);
            const double l = shape (line[0].read (age), 0), r = shape (line[1].read (age), 1);
            if (sides)
            {
                line[0].write ((left[i] + right[i]) * 0.5 + feedback * r);
                line[1].write (l);
            }
            else
            {
                line[0].write (left[i] + feedback * l);
                line[1].write (right[i] + feedback * r);
            }
            left[i] = (float) (dry * left[i] + wet * l);
            right[i] = (float) (dry * right[i] + wet * r);
        }
    }

    double shape (double sample, size_t side)
    {
        sample = tops[side].low (sample, high);
        return sample - bottoms[side].low (sample, cut);
    }

    double tail() const
    {
        // Until it is 60 dB quieter.
        return age / rate * (feedback > 0.001 ? jmin (60.0, 1 + std::log (0.001) / std::log (feedback)) : 2);
    }

    double rate = 48000, wanted = 1, age = 1, feedback = 0, high = 1, cut = 0, dry = 1, wet = 0, glide = 0;
    bool sides = false;
    std::array<DelayLine, 2> line;
    std::array<Smoother, 2> tops, bottoms;
};

//==============================================================================
struct Chorus
{
    static constexpr auto *id = "Gumusay:chorus", *name = "Chorus", *xml = "gumusay-chorus";

    static std::vector<Setting> settings()
    {
        return {
            { "speed", "Speed", 0.05, 8, 0.6, Scale::octaves, [] (double value) { return String (value, 2) + " Hz"; } },
            { "depth", "Depth", 0, 1, 0.4, Scale::even, percent },
            { "width", "Width", 0, 1, 1, Scale::even, percent },
            { "mix", "Mix", 0, 1, 0.5, Scale::even, percent },
        };
    }

    void prepare (double sampleRate)
    {
        rate = sampleRate;
        for (auto& side : line)
            side.prepare ((int) (0.04 * rate) + 64);
    }

    void clear() { for (auto& side : line) side.clear(); }

    template <typename Values> void update (const Values& values, double)
    {
        speed = values["speed"] / rate;
        // A slow one can go further before it sounds out of tune.
        depth = values["depth"] * jmin (0.006, 0.004 / values["speed"]) * rate;
        width = values["width"] * 0.25;
        mix = values["mix"] * 0.5;
    }

    void process (float* left, float* right, int count)
    {
        for (int i = 0; i < count; ++i)
        {
            turn += speed;
            turn -= std::floor (turn);
            const std::array<float*, 2> audio { left, right };
            for (size_t side = 0; side < 2; ++side)
            {
                auto& sample = audio[side][i];
                line[side].write (sample);
                double voices = 0;
                for (int voice = 0; voice < 2; ++voice)
                {
                    const double phase = turn + (double) side * width + voice * 0.5;
                    voices += line[side].read ((0.009 + 0.005 * voice) * rate + depth * (1 + std::sin (MathConstants<double>::twoPi * phase)));
                }
                sample = (float) ((1 - mix) * sample + mix * voices * 0.7);
            }
        }
    }

    double tail() const { return 0.04; }

    double rate = 48000, speed = 0, depth = 0, width = 0, mix = 0, turn = 0;
    std::array<DelayLine, 2> line;
};

//==============================================================================
/// Bends the sound like a tube or a tape, at four times the rate, so that the
/// new overtones do not fold back.
struct Drive
{
    static constexpr auto *id = "Gumusay:drive", *name = "Drive", *xml = "gumusay-drive";

    static std::vector<Setting> settings()
    {
        return {
            { "drive", "Drive", 0, 40, 12, Scale::even, decibels },
            { "warmth", "Warmth", 0, 1, 0.3, Scale::even, percent },
            { "tone", "Tone", 1000, 20000, 12000, Scale::octaves, hertz },
            { "gain", "Gain", -24, 12, 0, Scale::even, decibels },
            { "mix", "Mix", 0, 1, 1, Scale::even, percent },
        };
    }

    using Rates = dsp::Oversampling<float>;

    void clear()
    {
        rates->reset();
        tops = middle = {};
    }

    void prepare (double sampleRate)
    {
        rate = sampleRate;
        rates = std::make_unique<Rates> (2, 2, Rates::filterHalfBandPolyphaseIIR, true);
        rates->initProcessing (stepLength);
    }

    template <typename Values> void update (const Values& values, double)
    {
        const double drive = toGain (values["drive"]);
        in = (float) drive;
        // More to one side gives the even overtones.
        lean = (float) (values["warmth"] * 0.6);
        rest = std::tanh (lean);
        // A sound of -12 dB stays about as loud.
        out = (float) (toGain (values["gain"]) * 0.25 / std::tanh (0.25 * drive));
        high = paceFor (values["tone"], rate * 4);
        still = paceFor (8, rate * 4);
        mix = (float) values["mix"];
    }

    void process (float* left, float* right, int count)
    {
        float* audio[] { left, right };
        dsp::AudioBlock<float> block (audio, 2, (size_t) count);
        auto fine = rates->processSamplesUp (block);
        for (size_t side = 0; side < 2; ++side)
        {
            auto* samples = fine.getChannelPointer (side);
            for (size_t i = 0; i < fine.getNumSamples(); ++i)
            {
                const float bent = (std::tanh (samples[i] * in + lean) - rest) / (1 - rest * rest);
                double wet = tops[side].low (bent, high);
                wet -= middle[side].low (wet, still);
                samples[i] += mix * ((float) wet * out - samples[i]);
            }
        }
        rates->processSamplesDown (block);
    }

    double tail() const { return 0; }

    double rate = 48000, high = 1, still = 0;
    float in = 1, lean = 0, rest = 0, out = 1, mix = 1;
    std::unique_ptr<Rates> rates;
    std::array<Smoother, 2> tops, middle;
};

//==============================================================================
/// A guitar amplifier: two tubes that bend the sound one after the other, the
/// knobs for its tone, and the loudspeaker, which leaves out the highs that
/// would hiss.
struct Amp
{
    static constexpr auto *id = "Gumusay:amp", *name = "Guitar Amp", *xml = "gumusay-amp";
    static constexpr std::array<const char*, 4> cabinets { "1 × 12", "4 × 12", "1 × 15", "–" };

    static std::vector<Setting> settings()
    {
        return {
            { "drive", "Drive", 0, 60, 18, Scale::even, decibels },
            { "bass", "Bass", -12, 12, 0, Scale::even, decibels },
            { "middle", "Middle", -12, 12, 0, Scale::even, decibels },
            { "treble", "Treble", -12, 12, 0, Scale::even, decibels },
            { "cabinet", "Cabinet", 0, 3, 0, Scale::choices, [] (double value) { return String (CharPointer_UTF8 (cabinets[(size_t) jlimit (0, 3, roundToInt (value))])); } },
            { "gain", "Gain", -24, 12, 0, Scale::even, decibels },
        };
    }

    using Rates = dsp::Oversampling<float>;

    void clear()
    {
        rates->reset();
        for (auto& side : sides)
            side = {};
        for (auto& filter : filters)
            filter.clear();
    }

    void prepare (double sampleRate)
    {
        rate = sampleRate;
        rates = std::make_unique<Rates> (2, 2, Rates::filterHalfBandPolyphaseIIR, true);
        rates->initProcessing (stepLength);
    }

    template <typename Values> void update (const Values& values, double)
    {
        const double drive = values["drive"];
        first = toGain (drive * 0.6);
        second = toGain (drive * 0.4) * 1.5;
        // A sound of -12 dB stays about as loud.
        out = toGain (values["gain"]) * 0.25 / std::tanh (second * std::tanh (first * 0.25));
        // The more it is driven, the less bass goes in, or it would rumble.
        tight = paceFor (40 + 2.5 * drive, rate * 4);
        between = paceFor (60, rate * 4);
        top = paceFor (9000, rate * 4);

        using Kind = Biquad::Kind;
        filters[0].set (Kind::lowShelf, 180, 0.7, values["bass"], rate);
        filters[1].set (Kind::bell, 650, 0.6, values["middle"], rate);
        filters[2].set (Kind::highShelf, 2200, 0.7, values["treble"], rate);
        const auto speaker = [this] (double low, double body, double bodyGain, double hollow, double hollowGain, double bite, double biteGain, double high) {
            filters[3].set (Kind::lowCut, low, 0.9, 0, rate);
            filters[4].set (Kind::bell, body, 1, bodyGain, rate);
            filters[5].set (Kind::bell, hollow, 0.8, hollowGain, rate);
            filters[6].set (Kind::bell, bite, 1.1, biteGain, rate);
            filters[7].set (Kind::highCut, high, 0.6, 0, rate);
            filters[8].set (Kind::highCut, high, 1.2, 0, rate);
        };
        used = 9;
        switch (roundToInt (values["cabinet"]))
        {
            case 0: speaker (90, 200, 2, 480, -2, 2600, 5, 5200); break;
            case 1: speaker (70, 120, 4, 420, -4, 3000, 4, 4600); break;
            case 2: speaker (38, 90, 3, 500, -3, 1800, 2, 3400); break;
            default: used = 3; break;
        }
    }

    void process (float* left, float* right, int count)
    {
        float* audio[] { left, right };
        dsp::AudioBlock<float> block (audio, 2, (size_t) count);
        auto fine = rates->processSamplesUp (block);
        // The tubes do not bend both halves of the wave alike.
        const double lean = 0.25, rest = std::tanh (lean), slope = 1 - rest * rest;
        for (size_t side = 0; side < 2; ++side)
        {
            auto* samples = fine.getChannelPointer (side);
            auto& s = sides[side];
            for (size_t i = 0; i < fine.getNumSamples(); ++i)
            {
                double x = samples[i];
                x -= s[0].low (x, tight);
                x = (std::tanh (first * x + lean) - rest) / slope;
                x -= s[1].low (x, between);
                x = std::tanh (second * s[2].low (x, top));
                x -= s[3].low (x, between * 0.2);
                samples[i] = (float) (x * out);
            }
        }
        rates->processSamplesDown (block);
        for (int channel = 0; channel < 2; ++channel)
            for (int i = 0; i < count; ++i)
            {
                double x = audio[channel][i];
                for (int f = 0; f < used; ++f)
                    x = filters[(size_t) f].process (x, channel);
                audio[channel][i] = (float) x;
            }
    }

    double tail() const { return 0; }

    double rate = 48000, first = 1, second = 1, out = 1, tight = 0, between = 0, top = 1;
    int used = 3;
    std::unique_ptr<Rates> rates;
    std::array<std::array<Smoother, 4>, 2> sides;
    std::array<Biquad, 9> filters;
};

//==============================================================================
/// Lets nothing above the ceiling. It hears the peaks a little earlier than
/// they come, so that it can go down without a click.
struct Limiter
{
    static constexpr auto *id = "Gumusay:limiter", *name = "Limiter", *xml = "gumusay-limiter";
    static constexpr double latency = 0.002; // seconds

    static std::vector<Setting> settings()
    {
        return {
            { "push", "Input", 0, 24, 0, Scale::even, decibels },
            { "ceiling", "Ceiling", -24, 0, -1, Scale::even, decibels },
            { "release", "Release", 10, 1000, 80, Scale::octaves, milliseconds },
        };
    }

    void prepare (double sampleRate)
    {
        rate = sampleRate;
        ahead = jmax (1, roundToInt (latency * rate));
        for (auto& side : line)
            side.prepare (ahead);
        lows.assign ((size_t) ahead + 1, 1.0);
        gains.assign ((size_t) ahead, 1.0);
        clear();
    }

    void clear()
    {
        for (auto& side : line)
            side.clear();
        std::fill (lows.begin(), lows.end(), 1.0);
        std::fill (gains.begin(), gains.end(), 1.0);
        lowest = 1;
        lowestAge = 0;
        held = 1;
        sum = ahead;
        place = 0;
        lowPlace = 0;
    }

    template <typename Values> void update (const Values& values, double)
    {
        push = toGain (values["push"]);
        ceiling = toGain (values["ceiling"]);
        release = 1 - std::exp (-1000 / (values["release"] * rate));
    }

    void process (float* left, float* right, int count)
    {
        double least = 1;
        for (int i = 0; i < count; ++i)
        {
            const double l = left[i] * push, r = right[i] * push, peak = jmax (std::abs (l), std::abs (r));
            const double wanted = peak > ceiling ? ceiling / peak : 1;
            // The lowest gain of all samples that are still on their way.
            lows[lowPlace] = wanted;
            lowPlace = (lowPlace + 1) % lows.size();
            if (wanted <= lowest)
            {
                lowest = wanted;
                lowestAge = 0;
            }
            else if (++lowestAge > ahead)
            {
                lowest = 2;
                for (size_t n = 0; n < lows.size(); ++n)
                    if (const double other = lows[(lowPlace + n) % lows.size()]; other <= lowest)
                    {
                        lowest = other;
                        lowestAge = (int) (lows.size() - 1 - n);
                    }
            }
            held = jmin (lowest, held + release * (1 - held));
            // Its mean arrives there at the moment when the peak does.
            sum += held - gains[place];
            gains[place] = held;
            place = (place + 1) % gains.size();
            const double gain = jmin (1.0, sum / ahead);
            least = jmin (least, gain);
            line[0].write (l);
            line[1].write (r);
            left[i] = (float) jlimit (-ceiling, ceiling, line[0].read (ahead + 1) * gain);
            right[i] = (float) jlimit (-ceiling, ceiling, line[1].read (ahead + 1) * gain);
        }
        reduced.raise ((float) (-20 * std::log10 (jmax (1e-6, least))));
    }

    double tail() const { return 0; }

    double rate = 48000, push = 1, ceiling = 1, release = 1, lowest = 1, held = 1, sum = 1;
    int ahead = 1, lowestAge = 0;
    size_t place = 0, lowPlace = 0;
    std::vector<double> lows { 1, 1 }, gains { 1 };
    std::array<DelayLine, 2> line;
    Shared reduced;
};

//==============================================================================
/// Makes the sound louder and softer all the time, or lets it go from side to
/// side.
struct Tremolo
{
    static constexpr auto *id = "Gumusay:tremolo", *name = "Tremolo", *xml = "gumusay-tremolo";

    static std::vector<Setting> settings()
    {
        return {
            { "note", "Note", 0, 10, 0, Scale::choices, [] (double value) { return String (Echo::notes[(size_t) jlimit (0, 10, roundToInt (value))].first); } },
            { "speed", "Speed", 0.1, 20, 5, Scale::octaves, [] (double value) { return String (value, 2) + " Hz"; } },
            { "depth", "Depth", 0, 1, 0.5, Scale::even, percent },
            { "shape", "Hardness", 0, 1, 0, Scale::even, percent },
            { "sides", "Side to Side", 0, 1, 0, Scale::even, percent },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { turn = 0; }

    template <typename Values> void update (const Values& values, double quarter)
    {
        beats = Echo::notes[(size_t) roundToInt (values["note"])].second;
        speed = (beats > 0 ? 1 / (beats * quarter) : values["speed"]) / rate;
        depth = values["depth"];
        hard = 0.01 + 12 * values["shape"] * values["shape"];
        apart = values["sides"] * 0.5;
    }

    /// Where the song is: with a note it is loudest on the beat.
    void at (double quarters)
    {
        if (beats > 0)
            turn = quarters / beats - std::floor (quarters / beats);
    }

    void process (float* left, float* right, int count)
    {
        const auto gain = [this] (double phase) {
            const double wave = std::tanh (hard * std::cos (MathConstants<double>::twoPi * phase)) / std::tanh (hard);
            return (float) (1 - depth * (0.5 - 0.5 * wave));
        };
        for (int i = 0; i < count; ++i)
        {
            left[i] *= gain (turn);
            right[i] *= gain (turn + apart);
            turn += speed;
            turn -= std::floor (turn);
        }
    }

    double tail() const { return 0; }

    double rate = 48000, speed = 0, depth = 0, hard = 1, apart = 0, turn = 0, beats = 0;
};

//==============================================================================
/// Notches that wander up and down through the sound.
struct Phaser
{
    static constexpr auto *id = "Gumusay:phaser", *name = "Phaser", *xml = "gumusay-phaser";

    static std::vector<Setting> settings()
    {
        return {
            { "speed", "Speed", 0.05, 8, 0.4, Scale::octaves, [] (double value) { return String (value, 2) + " Hz"; } },
            { "depth", "Depth", 0, 1, 0.7, Scale::even, percent },
            { "feedback", "Feedback", 0, 0.9, 0.3, Scale::even, percent },
            { "width", "Width", 0, 1, 0.5, Scale::even, percent },
            { "mix", "Mix", 0, 1, 0.5, Scale::even, percent },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { states = {}; last = {}; }

    template <typename Values> void update (const Values& values, double)
    {
        speed = values["speed"] / rate;
        depth = 2 * values["depth"]; // octaves to each side
        feedback = values["feedback"];
        apart = values["width"] * 0.5;
        mix = values["mix"];
    }

    void process (float* left, float* right, int count)
    {
        float* audio[] { left, right };
        for (int i = 0; i < count; ++i)
        {
            for (size_t side = 0; side < 2; ++side)
            {
                if (i % 8 == 0)
                {
                    const double frequency = 900 * std::exp2 (depth * std::sin (MathConstants<double>::twoPi * (turn + (double) side * apart)));
                    const double t = std::tan (MathConstants<double>::pi * jmin (frequency, rate * 0.45) / rate);
                    pace[side] = (t - 1) / (t + 1);
                }
                auto& sample = audio[side][i];
                double x = sample + feedback * last[side];
                for (auto& state : states[side])
                {
                    const double y = pace[side] * x + state;
                    state = x - pace[side] * y;
                    x = y;
                }
                last[side] = x;
                sample = (float) (((1 - mix) * sample + mix * x * (1 - 0.5 * feedback)) * (1 + 0.4 * mix));
            }
            turn += speed;
            turn -= std::floor (turn);
        }
    }

    double tail() const { return 0.05; }

    double rate = 48000, speed = 0, depth = 0, feedback = 0, apart = 0, mix = 0, turn = 0;
    std::array<double, 2> pace {}, last {};
    std::array<std::array<double, 6>, 2> states {};
};

//==============================================================================
/// Makes what differs between the sides louder or softer. The bass can stay in
/// the middle.
struct Width
{
    static constexpr auto *id = "Gumusay:width", *name = "Stereo Width", *xml = "gumusay-width";

    static std::vector<Setting> settings()
    {
        return {
            { "width", "Width", 0, 2, 1, Scale::even, percent },
            { "monoBelow", "Mono Below", 20, 500, 20, Scale::octaves, [] (double value) { return value < 20.5 ? String() : hertz (value); } },
        };
    }

    void prepare (double sampleRate) { rate = sampleRate; }
    void clear() { cut.clear(); }

    template <typename Values> void update (const Values& values, double)
    {
        width = values["width"];
        cuts = values["monoBelow"] >= 20.5;
        cut.set (Biquad::Kind::lowCut, values["monoBelow"], std::sqrt (0.5), 0, rate);
    }

    void process (float* left, float* right, int count)
    {
        for (int i = 0; i < count; ++i)
        {
            const double middle = 0.5 * ((double) left[i] + right[i]);
            double side = 0.5 * ((double) left[i] - right[i]);
            if (cuts)
                side = cut.process (side, 0);
            left[i] = (float) (middle + width * side);
            right[i] = (float) (middle - width * side);
        }
    }

    double tail() const { return 0; }

    double rate = 48000, width = 1;
    bool cuts = false;
    Biquad cut;
};

template <typename... Kernels>
struct Family
{
    static std::vector<BuiltInEffect> list() { return { { Kernels::id, Kernels::name }... }; }
    static void enlist (te::Engine& engine) { (engine.getPluginManager().createBuiltInType<EffectOf<Kernels>>(), ...); }
    static const char* type (const std::string& id)
    {
        const char* found = nullptr;
        ((id == Kernels::id ? (void) (found = Kernels::xml) : void()), ...);
        return found;
    }
};
using All = Family<Equalizer, Compressor, Reverb, Echo, Chorus, Drive, Gate, DeEsser, Ducker, Amp, Limiter, Tremolo, Phaser, Width>;

} // namespace

//==============================================================================
const std::vector<BuiltInEffect>& builtInEffects()
{
    static const auto list = All::list();
    return list;
}

void registerEffects (te::Engine& engine) { All::enlist (engine); }

bool follows (te::Plugin& plugin) { return dynamic_cast<EffectOf<Ducker>*> (&plugin) != nullptr; }

ValueTree createEffect (const std::string& id)
{
    if (auto* type = All::type (id))
        return { te::IDs::PLUGIN, { { te::IDs::type, type } } };
    return {};
}
