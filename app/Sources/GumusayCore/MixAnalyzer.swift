// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Measures what is heard while it is heard: how loud it is, how its
/// frequencies are spread, and whether both sides go together.
public struct MixAnalyzer {
    /// Each is a sixth of an octave, from 20 Hz on.
    public static let bands = 60
    public static let lowest = 20.0
    public static func frequency(ofBand band: Double) -> Double { lowest * pow(2, band / 6) }

    private static let size = 8192
    private static let fft = FFT(size)

    public let rate: Double
    private var meter: LoudnessMeter
    /// The newest sound, first the left side and then the right one.
    private var newest = [Float](repeating: 0, count: 2 * size)
    private var place = 0
    private var left = 0.0, right = 0.0, both = 0.0
    private let fading: Double
    /// Which bins belong to a band, and how much of each.
    private let parts: [[(bin: Int, share: Double)]]

    public init(rate: Double) {
        self.rate = rate
        meter = LoudnessMeter(rate: rate)
        fading = exp(-1 / (0.4 * rate))
        let width = rate / Double(Self.size)
        parts = (0..<Self.bands).map { band in
            let from = Self.frequency(ofBand: Double(band)) / width, to = Self.frequency(ofBand: Double(band + 1)) / width
            let first = Int((from + 0.5).rounded(.down)), last = min(Self.size / 2 - 1, Int((to + 0.5).rounded(.down)))
            guard first <= last else { return [] }
            return (first...last).map { bin in (bin, max(0, min(to, Double(bin) + 0.5) - max(from, Double(bin) - 0.5))) }
        }
    }

    /// Two channels in turn.
    public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        meter.add(samples)
        for index in stride(from: 0, to: samples.count - 1, by: 2) {
            let (a, b) = (samples[index], samples[index + 1])
            newest[place] = a
            newest[place + Self.size] = b
            place = (place + 1) % Self.size
            left = fading * left + Double(a * a)
            right = fading * right + Double(b * b)
            both = fading * both + Double(a * b)
        }
    }

    // MARK: Loudness, in LUFS

    /// Of the last 0.4 seconds.
    public var momentary: Double { meter.last(tenths: 4) }
    /// Of the last three seconds.
    public var shortTerm: Double { meter.last(tenths: 30) }
    /// Of everything since the beginning.
    public var integrated: Double { meter.integrated }
    /// In dB.
    public var truePeak: Double { meter.truePeak }

    /// 1 if both sides are the same, 0 if they have nothing in common, and
    /// below 0 if they would take each other away on a loudspeaker for both.
    /// nil in silence.
    public var correlation: Double? {
        let power = (left * right).squareRoot()
        // One side alone is no danger.
        return left + right < 1e-6 * rate * 0.4 ? nil : power < 1e-9 ? 0 : min(max(-1, both / power), 1)
    }

    /// How loud each band is now, in dB: a tone of full scale has 0.
    public func spectrum() -> [Double] {
        var sound = [Float](repeating: 0, count: 2 * Self.size)
        for side in 0..<2 {
            for index in 0..<Self.size { sound[side * Self.size + index] = newest[side * Self.size + (place + index) % Self.size] }
        }
        let (a, b) = sound.withUnsafeBufferPointer { Self.fft.magnitudes($0, 0, Self.size) }
        return parts.map { bins in
            // The window spreads a tone over three bins with 1.5 times its power.
            let power = bins.reduce(0.0) { $0 + $1.share * Double(a[$1.bin] * a[$1.bin] + b[$1.bin] * b[$1.bin]) } / 3
            return 10 * log10(max(power, 1e-12))
        }
    }
}
