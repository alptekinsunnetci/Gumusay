// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation

/// The peaks of an audio file, for drawing it.
public struct Waveform: Sendable, Equatable {
    /// The highest absolute value of each stretch of the file, 0 to 1.
    public let peaks: [Float]
    public let peaksPerSecond: Double

    public init(peaks: [Float], peaksPerSecond: Double) {
        self.peaks = peaks
        self.peaksPerSecond = peaksPerSecond
    }

    /// Reads a whole file; takes a moment, so not on the main thread.
    public init(file: URL, peaksPerSecond: Double = 200) throws {
        let audio = try AVAudioFile(forReading: file)
        let format = audio.processingFormat
        let step = max(1, Int(format.sampleRate / peaksPerSecond))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var peaks: [Float] = []
        peaks.reserveCapacity(Int(audio.length) / step + 1)
        var peak: Float = 0
        var count = 0
        while audio.framePosition < audio.length {
            try audio.read(into: buffer)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            for frame in 0..<Int(buffer.frameLength) {
                for channel in 0..<Int(format.channelCount) {
                    peak = max(peak, abs(channels[channel][frame]))
                }
                count += 1
                if count == step {
                    peaks.append(min(peak, 1))
                    peak = 0
                    count = 0
                }
            }
        }
        if count > 0 { peaks.append(min(peak, 1)) }
        self.init(peaks: peaks, peaksPerSecond: format.sampleRate / Double(step))
    }

    /// The highest peak between two times.
    public func peak(from: Double, to: Double) -> Float {
        let first = max(0, Int(from * peaksPerSecond))
        let last = min(peaks.count, max(first + 1, Int((to * peaksPerSecond).rounded(.up))))
        return first < last ? peaks[first..<last].max() ?? 0 : 0
    }
}
