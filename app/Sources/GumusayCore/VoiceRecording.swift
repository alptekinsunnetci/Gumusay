// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation

/// A part of an audio file in memory, to find its pitch and to correct it.
/// Everything here takes a moment, so not on the main thread.
public struct VoiceRecording: Sendable {
    /// In seconds; ten minutes are 230 MB.
    public static let longest = 600.0

    public private(set) var channels: [[Float]]
    public let rate: Double

    public init(_ file: URL, from start: Double, length: Double) throws {
        let audio = try AVAudioFile(forReading: file), format = audio.processingFormat
        rate = format.sampleRate
        channels = Array(repeating: [], count: Int(format.channelCount))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else { throw CocoaError(.fileReadCorruptFile) }
        audio.framePosition = min(audio.length, AVAudioFramePosition((max(0, start) * rate).rounded()))
        var left = min(audio.length - audio.framePosition, AVAudioFramePosition((min(length, Self.longest) * rate).rounded()))
        for channel in channels.indices { channels[channel].reserveCapacity(Int(left)) }
        while left > 0 {
            try audio.read(into: buffer, frameCount: AVAudioFrameCount(min(left, AVAudioFramePosition(buffer.frameCapacity))))
            guard buffer.frameLength > 0, let samples = buffer.floatChannelData else { break }
            for channel in channels.indices { channels[channel] += UnsafeBufferPointer(start: samples[channel], count: Int(buffer.frameLength)) }
            left -= AVAudioFramePosition(buffer.frameLength)
        }
    }

    public func pitch(progress: (Double) throws -> Void) throws -> SungPitch {
        let count = channels.first?.count ?? 0, all = channels
        let mono = all.count == 1 ? all[0] : (0..<count).map { index in all.reduce(0) { $0 + $1[index] } / Float(all.count) }
        return try SungPitch(mono, rate: rate, progress: progress)
    }

    public mutating func correct(_ correction: PitchCorrection, progress: (Double) throws -> Void) throws {
        channels = try VoiceShifter.shifted(channels, rate: rate, pitch: correction.pitch, shifts: correction.shifts, progress: progress)
    }

    /// As a WAV file with floating point.
    public func write(to file: URL) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels.count,
                                       AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = file.deletingLastPathComponent().appending(path: ".partial-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: partial) }
        try save(to: partial, settings)
        try FileManager.default.moveItem(at: partial, to: file)
    }

    /// The file is complete when `audio` has gone.
    private func save(to file: URL, _ settings: [String: Any]) throws {
        let audio = try AVAudioFile(forWriting: file, settings: settings), format = audio.processingFormat, count = channels.first?.count ?? 0
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else { throw CocoaError(.fileWriteUnknown) }
        for start in stride(from: 0, to: count, by: 1 << 16) {
            let frames = min(1 << 16, count - start)
            for channel in channels.indices {
                channels[channel].withUnsafeBufferPointer { buffer.floatChannelData![channel].update(from: $0.baseAddress! + start, count: frames) }
            }
            buffer.frameLength = AVAudioFrameCount(frames)
            try audio.write(from: buffer)
        }
    }
}
