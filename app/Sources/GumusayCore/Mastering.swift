// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Makes a mix as loud as the place it is for wants it. It cuts the rumble that
/// nobody hears, turns the mix up or down, and catches the peaks that would be
/// too high then.
public struct Mastering: Sendable {
    public enum Target: String, CaseIterable, Identifiable, Sendable {
        /// What Spotify, YouTube and others play songs at.
        case streaming
        case loud
        /// EBU R 128.
        case broadcast

        public var id: String { rawValue }
        /// In LUFS.
        public var loudness: Double {
            switch self {
            case .streaming: -14
            case .loud: -9
            case .broadcast: -23
            }
        }
    }

    public struct Result: Equatable, Sendable {
        /// In LUFS and dB, of what was written.
        public var loudness, truePeak: Double
        /// By how many dB the highest peak was made lower.
        public var limited = 0.0
    }

    /// In dB. Encoders for streaming make peaks a little higher.
    public static let ceiling = -1.0
    /// More would be heard as distortion; then the song stays quieter.
    public static let mostLimiting = 12.0

    /// Calls back with the sound in blocks, from the beginning. Two channels
    /// in turn.
    public typealias Sound = (_ block: (UnsafeBufferPointer<Float>) throws -> Void) throws -> Void

    /// Without a target the sound is only measured, and written as it is. `sound`
    /// is read several times.
    public static func master(_ sound: @escaping Sound, rate: Double, target: Target?, progress: (Double) throws -> Void = { _ in },
                              write: (UnsafeBufferPointer<Float>) throws -> Void) throws -> Result {
        guard let target else {
            var meter = LoudnessMeter(rate: rate)
            try sound {
                meter.add($0)
                try write($0)
            }
            try progress(1)
            return Result(loudness: meter.integrated, truePeak: meter.truePeak)
        }

        // Limiting makes the song a little quieter, so it takes a few tries.
        let passes = 5.0
        var before = LoudnessMeter(rate: rate)
        var cut = LowCut(rate: rate)
        try sound { try cut.process($0) { before.add($0) } }
        try progress(1 / passes)
        guard before.integrated > LoudnessMeter.silence else {
            try sound(write)
            return Result(loudness: before.integrated, truePeak: before.truePeak)
        }
        let highest = ceiling + mostLimiting - before.truePeak
        var gain = min(target.loudness - before.integrated, highest)
        var last: (gain: Double, loudness: Double)?
        for pass in 2...4 where before.truePeak + gain > ceiling {
            var after = LoudnessMeter(rate: rate)
            _ = try run(sound, rate: rate, gain: gain) { after.add($0) }
            try progress(Double(pass) / passes)
            // How much louder a dB more makes it: the less, the more is limited.
            let now = (gain: gain, loudness: after.integrated)
            let effect = last.map { min(1, max(0.25, (now.loudness - $0.loudness) / (now.gain - $0.gain))) } ?? 1
            last = now
            gain = min(gain + (target.loudness - now.loudness) / effect, highest)
            if abs(gain - now.gain) < 0.03 { break }
        }
        var after = LoudnessMeter(rate: rate)
        let limited = try run(sound, rate: rate, gain: gain) {
            after.add($0)
            try write($0)
        }
        try progress(1)
        return Result(loudness: after.integrated, truePeak: after.truePeak, limited: limited)
    }

    private static func run(_ sound: @escaping Sound, rate: Double, gain: Double, _ next: (UnsafeBufferPointer<Float>) throws -> Void) throws -> Double {
        var cut = LowCut(rate: rate), limiter = Limiter(rate: rate, gain: gain, ceiling: ceiling)
        try sound { try cut.process($0) { try limiter.process($0, next) } }
        try limiter.finish(next)
        return limiter.most
    }
}

private struct LowCut {
    private var left, right: Biquad
    private var output: [Float] = []

    init(rate: Double) {
        left = .lowCut(frequency: 20, rate: rate)
        right = left
    }

    mutating func process(_ samples: UnsafeBufferPointer<Float>, _ next: (UnsafeBufferPointer<Float>) throws -> Void) throws {
        output.removeAll(keepingCapacity: true)
        for index in stride(from: 0, to: samples.count - 1, by: 2) {
            output.append(Float(left.next(Double(samples[index]))))
            output.append(Float(right.next(Double(samples[index + 1]))))
        }
        try output.withUnsafeBufferPointer(next)
    }
}

/// Turns the sound down before a peak comes, and up again after it. Both
/// channels together, so that nothing moves to one side.
struct Limiter {
    /// In seconds: how early it begins, and how fast it lets go.
    private static let ahead = 0.004, release = 0.12

    private let gain, ceiling, back: Float
    private let window: Int
    private var peaks = (TruePeak(), TruePeak())
    /// The sound that is not out yet.
    private var waiting: [Float]
    private var place = 0
    /// The smallest gains of the last `window` frames that can still matter:
    /// each is smaller than the ones after it.
    private var smallest: [(frame: Int, gain: Float)] = []
    private var first = 0
    private var held: [Float], sum: Double, now: Float = 1
    private var frame = 0
    private var output: [Float] = []
    /// In dB, how much it turned down at most.
    private(set) var most = 0.0

    init(rate: Double, gain: Double, ceiling: Double) {
        self.gain = Float(pow(10, gain / 20))
        self.ceiling = Float(pow(10, ceiling / 20))
        window = max(1, Int(rate * Self.ahead))
        back = Float(1 - exp(-1 / (rate * Self.release)))
        held = [Float](repeating: 1, count: window)
        sum = Double(window)
        waiting = [Float](repeating: 0, count: 2 * (window + TruePeak.delay))
    }

    /// What comes out is `window - 1 + TruePeak.delay` frames later; the
    /// first of them are left out, and `finish` adds the last.
    private var late: Int { window - 1 + TruePeak.delay }

    mutating func process(_ samples: UnsafeBufferPointer<Float>, _ next: (UnsafeBufferPointer<Float>) throws -> Void) throws {
        output.removeAll(keepingCapacity: true)
        for index in stride(from: 0, to: samples.count - 1, by: 2) { step(samples[index] * gain, samples[index + 1] * gain) }
        if !output.isEmpty { try output.withUnsafeBufferPointer(next) }
    }

    mutating func finish(_ next: (UnsafeBufferPointer<Float>) throws -> Void) throws {
        output.removeAll(keepingCapacity: true)
        for _ in 0..<min(late, frame) { step(0, 0) }
        if !output.isEmpty { try output.withUnsafeBufferPointer(next) }
    }

    private mutating func step(_ left: Float, _ right: Float) {
        let peak = max(peaks.0.next(left), peaks.1.next(right))
        let wanted = peak > ceiling ? ceiling / peak : 1

        // The smallest gain that any peak of the window needs ...
        while smallest.count > first, smallest[smallest.count - 1].gain >= wanted { smallest.removeLast() }
        smallest.append((frame, wanted))
        if smallest[first].frame <= frame - window { first += 1 }
        if first > 4096 {
            smallest.removeFirst(first)
            first = 0
        }
        let hold = smallest[first].gain
        // ... let go slowly, and its mean over the window: that is smooth, and
        // at the peak itself it is small enough.
        now = min(hold, now + (1 - now) * back)
        sum += Double(now) - Double(held[frame % window])
        held[frame % window] = now
        let turn = Float(sum / Double(window))

        waiting[place] = left
        waiting[place + 1] = right
        place = (place + 2) % waiting.count
        frame += 1
        guard frame > late else { return }
        // The oldest frame that is waiting is where the next one will be.
        output.append(waiting[place] * turn)
        output.append(waiting[place + 1] * turn)
        if turn < 1 { most = max(most, -20 * Double(log10(turn))) }
    }
}
