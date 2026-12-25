// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation

/// A part of an audio file in memory, to find out how it was sung or played
/// and to correct that.
/// Everything here takes a moment, so not on the main thread.
public struct LoadedSound: Sendable {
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

    /// What is before the beginning and behind the end of the file is silent.
    public init(_ file: URL, padded span: Range<Double>) throws {
        let sound = try LoadedSound(file, from: max(0, span.lowerBound), length: span.upperBound - max(0, span.lowerBound))
        rate = sound.rate
        let before = Int((max(0, -span.lowerBound) * rate).rounded()), count = Int(((span.upperBound - span.lowerBound) * rate).rounded())
        channels = sound.channels.map { samples in
            let known = [Float](repeating: 0, count: min(before, count)) + samples.prefix(count - min(before, count))
            return known + [Float](repeating: 0, count: count - known.count)
        }
    }

    private var mono: [Float] {
        let count = channels.first?.count ?? 0, all = channels
        return all.count == 1 ? all[0] : (0..<count).map { index in all.reduce(0) { $0 + $1[index] } / Float(all.count) }
    }

    public func hits(progress: (Double) throws -> Void) throws -> [PlayedHit] { try PlayedHit.all(in: mono, rate: rate, progress: progress) }

    public func beat(progress: (Double) throws -> Void) throws -> HeardBeat { try HeardBeat(mono, rate: rate, progress: progress) }

    /// Moves the hits of recordings that belong together, all of them alike.
    /// They have to be as long and of the same rate.
    public static func move(_ sounds: inout [LoadedSound], hits: [(from: Double, to: Double)], progress: (Double) throws -> Void) throws {
        guard let rate = sounds.first?.rate else { return }
        var moved = try HitMover.moved(sounds.flatMap(\.channels), rate: rate, hits: hits, progress: progress)[...]
        for index in sounds.indices {
            let count = sounds[index].channels.count
            sounds[index].channels = Array(moved.prefix(count))
            moved = moved.dropFirst(count)
        }
    }

    /// The loudest sample of every piece of the sound, to draw it.
    public func peaks(_ pieces: Int) -> [Float] {
        guard let all = channels.first, !all.isEmpty, pieces > 0 else { return [] }
        return (0..<pieces).map { piece in
            let from = piece * all.count / pieces, to = max(from + 1, (piece + 1) * all.count / pieces)
            return all[from..<min(to, all.count)].reduce(0) { max($0, abs($1)) }
        }
    }

    public func pitch(progress: (Double) throws -> Void) throws -> SungPitch {
        try SungPitch(mono, rate: rate, progress: progress)
    }

    public mutating func correct(_ correction: PitchCorrection, progress: (Double) throws -> Void) throws {
        channels = try VoiceShifter.shifted(channels, rate: rate, pitch: correction.pitch, shifts: correction.shifts, progress: progress)
    }

    /// Turns the melody into another voice; every `number` sings a little
    /// differently.
    public mutating func sing(_ part: PitchCorrection, number: Int, progress: (Double) throws -> Void) throws {
        channels = try VoiceShifter.voice(channels, rate: rate, part, number: number, progress: progress)
    }

    public var sounds: SoundFinder { SoundFinder(channels, rate: rate) }
    public var ride: LevelRide { LevelRide(channels, rate: rate) }

    public mutating func reverse() { for channel in channels.indices { channels[channel].reverse() } }

    public func noise(progress: (Double) throws -> Void) throws -> NoiseReduction { try NoiseReduction(channels, rate: rate, progress: progress) }

    public mutating func reduce(_ noise: NoiseReduction, progress: (Double) throws -> Void) throws { channels = try noise.reduced(channels, progress: progress) }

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
