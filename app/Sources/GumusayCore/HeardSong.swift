// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation

extension HeardSong {
    /// Listens to a part of an audio file; times are from its beginning on.
    /// Takes a moment, so not on the main thread.
    public init(file: URL, from start: Double = 0, length: Double = .infinity, beats: Int = 4, grid: HeardTempo? = nil) throws {
        let audio = try AVAudioFile(forReading: file)
        let format = audio.processingFormat, rate = format.sampleRate
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else { throw CocoaError(.fileReadCorruptFile) }
        audio.framePosition = min(audio.length, AVAudioFramePosition(max(0, start) * rate))
        // Nobody needs more than ten minutes to know the tempo.
        let end = min(Double(audio.length), Double(audio.framePosition) + min(length, 600) * rate)
        var listener = SongListener(rate: rate)
        while Double(audio.framePosition) < end {
            try audio.read(into: buffer, frameCount: AVAudioFrameCount(min(Double(buffer.frameCapacity), (end - Double(audio.framePosition)).rounded(.up))))
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            let count = Int(format.channelCount)
            listener.hear((0..<Int(buffer.frameLength)).map { frame in
                var sum: Float = 0
                for channel in 0..<count { sum += channels[channel][frame] }
                return sum / Float(count)
            })
        }
        self = listener.result(beats: beats, grid: grid)
    }
}
