// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How loud a song is to the ear, as ITU-R BS.1770-4 and EBU R 128 define it,
/// for sound with two channels in turn that comes in blocks of any length.
public struct LoudnessMeter {
    /// Below this nothing counts, and it is what silence measures.
    public static let silence = -70.0

    private var weights: (Biquad, Biquad), weightsRight: (Biquad, Biquad)
    private var peaks: (TruePeak, TruePeak)
    private let step: Int
    private var sum = 0.0, count = 0
    /// The mean squares of every tenth of a second.
    private var tenths: [Double] = []
    private var highest: Float = 0

    public init(rate: Double) {
        // The head as a sphere, then the lows that the ear hears less.
        let shelf = Biquad.highShelf(frequency: 1681.974450955533, gain: 3.999843853973347, q: 0.7071752369554196, rate: rate)
        let cut = Biquad.weightingCut(frequency: 38.13547087602444, q: 0.5003270373238773, rate: rate)
        (weights, weightsRight) = ((shelf, cut), (shelf, cut))
        peaks = (TruePeak(), TruePeak())
        step = Int((rate / 10).rounded())
    }

    public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        var index = 0
        while index + 1 < samples.count {
            let left = samples[index], right = samples[index + 1]
            index += 2
            let a = weights.1.next(weights.0.next(Double(left))), b = weightsRight.1.next(weightsRight.0.next(Double(right)))
            sum += a * a + b * b
            highest = max(highest, peaks.0.next(left), peaks.1.next(right))
            count += 1
            if count == step {
                tenths.append(sum / Double(step))
                (sum, count) = (0, 0)
            }
        }
    }

    /// In LUFS: the mean of all windows of 0.4 seconds, without the quiet ones.
    public var integrated: Double {
        guard tenths.count >= 4 else { return Self.silence }
        let windows = (0...tenths.count - 4).map { tenths[$0..<$0 + 4].reduce(0, +) / 4 }
        let audible = windows.filter { Self.loudness($0) > Self.silence }
        guard !audible.isEmpty else { return Self.silence }
        let gate = Self.loudness(audible.reduce(0, +) / Double(audible.count)) - 10
        let loud = audible.filter { Self.loudness($0) > gate }
        return Self.loudness(loud.reduce(0, +) / Double(loud.count))
    }

    /// Of the newest tenths of a second; of all there is, if that is less.
    func last(tenths wanted: Int) -> Double {
        let newest = tenths.suffix(wanted)
        return newest.isEmpty ? Self.silence : max(Self.silence, Self.loudness(newest.reduce(0, +) / Double(newest.count)))
    }

    /// In dB: the highest level between the samples too, which a converter or
    /// an encoder can reach.
    public var truePeak: Double { 20 * log10(max(Double(highest), 1e-6)) }

    private static func loudness(_ power: Double) -> Double { -0.691 + 10 * log10(max(power, 1e-12)) }
}

/// A filter with two poles and two zeros.
struct Biquad {
    private let b0, b1, b2, a1, a2: Double
    private var z1 = 0.0, z2 = 0.0

    private init(_ b0: Double, _ b1: Double, _ b2: Double, _ a1: Double, _ a2: Double) { (self.b0, self.b1, self.b2, self.a1, self.a2) = (b0, b1, b2, a1, a2) }

    mutating func next(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }

    /// The two filters of BS.1770 for any sample rate, as libebur128 has them.
    static func highShelf(frequency: Double, gain: Double, q: Double, rate: Double) -> Biquad {
        let k = tan(.pi * frequency / rate), high = pow(10, gain / 20), middle = pow(high, 0.4996667741545416), a0 = 1 + k / q + k * k
        return Biquad((high + middle * k / q + k * k) / a0, 2 * (k * k - high) / a0, (high - middle * k / q + k * k) / a0,
                      2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    }

    static func weightingCut(frequency: Double, q: Double, rate: Double) -> Biquad {
        let k = tan(.pi * frequency / rate), a0 = 1 + k / q + k * k
        return Biquad(1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    }

    /// Lets everything above the frequency through as it is.
    static func lowCut(frequency: Double, rate: Double) -> Biquad {
        let k = tan(.pi * frequency / rate), q = 0.5.squareRoot(), a0 = 1 + k / q + k * k
        return Biquad(1 / a0, -2 / a0, 1 / a0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    }
}

/// The level of a signal between its samples: it is computed at three more
/// moments between two of them.
struct TruePeak {
    static let taps = 24
    /// How many samples after a peak it is known.
    static let delay = taps / 2
    private static let filters: [Float] = (1...3).flatMap { phase -> [Float] in
        let taps = (0..<taps).map { tap -> Double in
            let x = Double(tap - delay) + Double(phase) / 4 // from the wanted moment, in samples
            let window = 0.5 + 0.5 * cos(.pi * x / Double(delay + 1))
            return sin(.pi * x) / (.pi * x) * window
        }
        let sum = taps.reduce(0, +)
        return taps.map { Float($0 / sum) }
    }

    /// Twice in a row, so that the newest samples are always in one piece.
    private var history = [Float](repeating: 0, count: 2 * taps)
    private var place = 0

    /// The highest level around the sample `delay` before this one.
    mutating func next(_ sample: Float) -> Float {
        place = place == 0 ? Self.taps - 1 : place - 1
        history[place] = sample
        history[place + Self.taps] = sample
        return history.withUnsafeBufferPointer { history in
            Self.filters.withUnsafeBufferPointer { filters in
                var highest = abs(history[place + Self.delay])
                for phase in 0..<3 {
                    var sum: Float = 0
                    for tap in 0..<Self.taps { sum += filters[phase * Self.taps + tap] * history[place + tap] }
                    highest = max(highest, abs(sum))
                }
                return highest
            }
        }
    }
}
