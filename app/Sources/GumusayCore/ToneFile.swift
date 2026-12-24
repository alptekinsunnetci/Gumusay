// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation

extension ToneCurve {
    /// The tone of an audio file; nil if nothing is heard in it. Takes a
    /// moment, so not on the main thread.
    public static func of(_ file: URL, progress: (Double) throws -> Void = { _ in }) throws -> ToneCurve? {
        let audio = try AVAudioFile(forReading: file), format = audio.processingFormat
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else { throw CocoaError(.fileReadCorruptFile) }
        // Ten minutes say enough.
        let end = min(audio.length, AVAudioFramePosition(600 * format.sampleRate))
        var listener = Listener(rate: format.sampleRate)
        while audio.framePosition < end {
            try audio.read(into: buffer, frameCount: AVAudioFrameCount(min(end - audio.framePosition, AVAudioFramePosition(buffer.frameCapacity))))
            let count = Int(buffer.frameLength)
            guard count > 0, let samples = buffer.floatChannelData else { break }
            let left = Array(UnsafeBufferPointer(start: samples[0], count: count))
            listener.add(left, format.channelCount > 1 ? Array(UnsafeBufferPointer(start: samples[1], count: count)) : left)
            try progress(Double(audio.framePosition) / Double(max(1, end)))
        }
        return listener.curve
    }
}
