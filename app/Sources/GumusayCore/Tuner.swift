// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Hears the pitch of an instrument while it is played, to tune it.
public struct Tuner {
    public struct Reading: Equatable, Sendable {
        /// The nearest key of a piano.
        public let key: Int
        /// How far above it, from -50 to 50.
        public let cents: Double

        /// `reference` is the A in the middle, in Hz. With a makam the cents
        /// are those from where it has the note.
        init(frequency: Double, reference: Double, intonation: Intonation?) {
            let exact = 69 + 12 * log2(frequency / reference)
            if let intonation {
                (key, cents) = intonation.nearest(to: exact)
                return
            }
            key = Int(exact.rounded())
            cents = (exact - exact.rounded()) * 100
        }

        /// As near as anybody hears.
        public var isInTune: Bool { abs(cents) <= 3 }
    }

    public static let references = 430.0...450.0
    public static let usualReference = 440.0

    public let rate: Double
    /// Enough for two periods of the lowest string of a bass with five.
    private var newest: [Float] = []
    private let kept: Int
    /// Of the last moments, in octaves above 1 Hz.
    private var heard: [Double] = []
    private var misses = 0

    public init(rate: Double) {
        self.rate = rate
        kept = Int(0.17 * rate)
    }

    /// Samples of one channel.
    public mutating func add(_ samples: [Float]) {
        newest += samples
        if newest.count > kept { newest.removeFirst(newest.count - kept) }
    }

    /// To be asked about 20 times a second. nil if there is no clear note.
    public mutating func read(reference: Double = usualReference, intonation: Intonation? = nil) -> Reading? {
        guard newest.count == kept, let now = SungPitch.frequency(of: newest, rate: rate).map(log2) else {
            // A string that fades is still there for a moment.
            misses += 1
            if misses > 6 { heard = [] }
            return reading(reference, intonation)
        }
        misses = 0
        // Another string, not the same one while it is turned.
        if let last = heard.last, abs(last - now) > 0.06 { heard = [] }
        heard = heard.suffix(5) + [now]
        return reading(reference, intonation)
    }

    private func reading(_ reference: Double, _ intonation: Intonation?) -> Reading? {
        // One moment alone can be the noise of a finger.
        guard heard.count > 1 else { return nil }
        let sorted = heard.sorted(), middle = sorted[(sorted.count / 4)..<(sorted.count - sorted.count / 4)]
        return Reading(frequency: pow(2, middle.reduce(0, +) / Double(middle.count)), reference: reference, intonation: intonation)
    }
}

extension SungPitch {
    /// The pitch of a short sound in Hz, from the lowest string of a bass to
    /// the highest fret of a guitar and beyond; nil if it has none.
    static func frequency(of samples: [Float], rate: Double) -> Double? {
        guard samples.reduce(0, { max($0, abs($1)) }) > 0.002 else { return nil } // -54 dB
        let factor = max(1, Int(rate / 22_000)), small = thinned(samples, by: factor), smallRate = rate / Double(factor), edge = 4
        let shortest = max(2, Int(smallRate / 1800)), longest = min(Int(smallRate / 29), (small.count - 2 * edge - 2) / 2), window = longest
        guard longest > shortest else { return nil }
        var differences = [Float](repeating: 0, count: longest + 2)
        let best = small.withUnsafeBufferPointer { candidates($0.baseAddress! + (small.count - window - longest - 1) / 2, window, shortest, longest, &differences) }.first
        guard let best, best.doubt < 0.2 else { return nil }
        // The shortest period that is about as good as the best one: two and
        // three times as long fit as well.
        var lag = Double(best.lag)
        for place in shortest...longest where differences[place] <= differences[place - 1] && differences[place] < differences[place + 1] {
            // Between two samples it goes deeper.
            let (a, b, c) = (differences[place - 1], differences[place], differences[place + 1]), bend = a - 2 * b + c
            if bend > 0, b - (a - c) * (a - c) / (8 * bend) < best.doubt + 0.07 {
                lag = Double(place) + 0.5 * Double((a - c) / bend)
                break
            }
        }
        return rate / refined(lag * Double(factor), in: samples, at: Double(samples.count) / 2, within: Double(factor))
    }
}
