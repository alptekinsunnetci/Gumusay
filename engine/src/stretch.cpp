// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

#include "gumusay_engine.h"

#include <juce_audio_formats/juce_audio_formats.h>

#if JUCE_MAC
 #define SIGNALSMITH_USE_ACCELERATE 1
 #include <Accelerate/Accelerate.h>
#endif

#ifdef __GNUC__
 #pragma GCC diagnostic push
 #pragma GCC diagnostic ignored "-Wall"
 #pragma GCC diagnostic ignored "-Wextra"
#endif
#include <tracktion_engine/3rd_party/signalsmith-stretch/signalsmith-stretch.h>
#ifdef __GNUC__
 #pragma GCC diagnostic pop
#endif

using namespace juce;

/// Reads a file from any place on; before and after it there is silence.
static void read (AudioFormatReader& reader, AudioBuffer<float>& buffer, int64 from, int count)
{
    buffer.setSize (buffer.getNumChannels(), count, false, false, true);
    buffer.clear();
    const auto first = jmax ((int64) 0, from), last = jmin (reader.lengthInSamples, from + count);
    if (last > first)
        reader.read (&buffer, (int) (first - from), (int) (last - first), first, true, buffer.getNumChannels() > 1);
}

bool gm_stretch (const char* source, const char* result, double speed, double semitones,
                 bool (*progress) (void* context, double done), void* context)
{
    if (! (speed >= 0.1 && speed <= 10.0) || ! (std::abs (semitones) <= 48.0))
        return false;
    AudioFormatManager formats;
    formats.registerBasicFormats();
    std::unique_ptr<AudioFormatReader> reader (formats.createReaderFor (File (String::fromUTF8 (source))));
    if (reader == nullptr || reader->lengthInSamples <= 0 || reader->sampleRate <= 0)
        return false;

    const File file (String::fromUTF8 (result));
    file.deleteFile();
    const auto channels = (int) jmin (2u, reader->numChannels);
    std::unique_ptr<OutputStream> stream = file.createOutputStream();
    if (stream == nullptr)
        return false;
    // Floating point: what is stretched can get a little louder than full scale.
    auto writer = WavAudioFormat().createWriterFor (stream, AudioFormatWriterOptions{}
        .withSampleRate (reader->sampleRate).withNumChannels (channels).withBitsPerSample (32)
        .withSampleFormat (AudioFormatWriterOptions::SampleFormat::floatingPoint));
    if (writer == nullptr)
        return false;

    // The same file every time, so that a mix sounds the same tomorrow.
    signalsmith::stretch::SignalsmithStretch<float> stretch (1);
    stretch.presetDefault (channels, (float) reader->sampleRate);
    // Above 8 kHz there is mostly noise, which sounds better if it only moves.
    stretch.setTransposeSemitones ((float) semitones, (float) (8000.0 / reader->sampleRate));

    AudioBuffer<float> in (channels, 1), out (channels, 4096);
    // This much is heard in advance, so that the beginning is the beginning.
    const auto ahead = stretch.outputSeekLength ((float) speed);
    read (*reader, in, 0, ahead);
    stretch.outputSeek (in.getArrayOfReadPointers(), ahead);

    const auto total = (int64) std::llround ((double) reader->lengthInSamples / speed);
    const auto place = [&] (int64 written) { return ahead + (int64) std::llround ((double) written * speed); };
    for (int64 done = 0; done < total;)
    {
        const auto count = (int) jmin ((int64) out.getNumSamples(), total - done);
        const auto from = place (done), to = place (done + count);
        read (*reader, in, from, (int) (to - from));
        stretch.process (in.getArrayOfReadPointers(), (int) (to - from), out.getArrayOfWritePointers(), count);
        if (! writer->writeFromAudioSampleBuffer (out, 0, count) || (progress != nullptr && ! progress (context, (double) done / (double) total)))
        {
            writer.reset();
            file.deleteFile();
            return false;
        }
        done += count;
    }
    return writer->flush();
}
