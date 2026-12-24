// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The pitch of one voice, or of an instrument that plays one note at a time,
/// all through a recording.
///
/// For every hundredth of a second it asks after which time the sound repeats
/// itself (YIN, de Cheveigné and Kawahara, 2002), keeps the best few answers,
/// and then takes the way through all of them that jumps the least, as pYIN
/// does: so a single moment that sounds an octave too low is no octave jump.
public struct SungPitch: Equatable, Sendable {
    /// In seconds.
    public static let step = 0.01
    /// In Hz, from a deep bass voice to a high soprano.
    static let range = 65.0...1100.0

    /// As a MIDI key with fractions; nil where nothing is sung.
    public internal(set) var keys: [Double?]

    init(keys: [Double?]) { self.keys = keys }

    public static func key(ofFrequency hz: Double) -> Double { 69 + 12 * log2(hz / 440) }
    public static func frequency(ofKey key: Double) -> Double { 440 * pow(2, (key - 69) / 12) }

    private struct Candidate { let lag, doubt: Float }

    /// Of samples of one channel.
    public init(_ samples: [Float], rate: Double, progress: (Double) throws -> Void = { _ in }) throws {
        let factor = max(1, Int(rate / 11_000)), small = Self.thinned(samples, by: factor), smallRate = rate / Double(factor)
        let frames = Int(Double(samples.count) / rate / Self.step)
        // Two times the longest period.
        let longest = Int(smallRate / Self.range.lowerBound) + 2, shortest = max(2, Int(smallRate / Self.range.upperBound)), window = longest

        // How loud each moment is, and what counts as silence.
        var loudness = [Float](repeating: 0, count: frames)
        for frame in 0..<frames {
            let middle = Int(Double(frame) * Self.step * smallRate), from = max(0, middle - window / 2), to = min(small.count, middle + window / 2)
            var sum: Float = 0
            for index in from..<max(from, to) { sum += small[index] * small[index] }
            loudness[frame] = sum / Float(window)
        }
        let loud = loudness.sorted().dropFirst(frames * 95 / 100).first ?? 0, silence = max(1e-9, loud * 1e-4)

        var candidates = [[Candidate]](repeating: [], count: frames)
        var differences = [Float](repeating: 0, count: longest + 2)
        for frame in 0..<frames {
            if frame % 512 == 0 { try progress(Double(frame) / Double(frames)) }
            let start = Int(Double(frame) * Self.step * smallRate) - (window + longest) / 2
            guard loudness[frame] > silence, start >= 0, start + window + longest + 1 < small.count else { continue }
            candidates[frame] = small.withUnsafeBufferPointer { Self.candidates($0.baseAddress! + start, window, shortest, longest, &differences) }
        }
        let lags = Self.path(candidates)
        keys = [Double?](repeating: nil, count: frames)
        for frame in 0..<frames {
            guard let lag = lags[frame] else { continue }
            let fine = Self.refined(Double(lag) * Double(factor), in: samples, at: Double(frame) * Self.step * rate, within: Double(factor))
            keys[frame] = Self.key(ofFrequency: rate / fine)
        }
        dropShort()
    }

    /// Fewer samples, without the highs that would come back as lows.
    private static func thinned(_ samples: [Float], by factor: Int) -> [Float] {
        guard factor > 1 else { return samples }
        let half = 4 * factor
        let filter = (-half...half).map { n -> Float in
            let x = Double(n) / Double(factor) * 0.8 * .pi, window = 0.5 + 0.5 * cos(.pi * Double(n) / Double(half + 1))
            return Float((n == 0 ? 1 : sin(x) / x) * window)
        }
        let sum = filter.reduce(0, +)
        return samples.withUnsafeBufferPointer { input in
            filter.withUnsafeBufferPointer { filter in
                (0..<samples.count / factor).map { index in
                    let middle = index * factor
                    guard middle >= half, middle + half < input.count else { return 0 }
                    var value: Float = 0
                    for tap in 0..<filter.count { value += filter[tap] * input[middle - half + tap] }
                    return value / sum
                }
            }
        }
    }

    /// The periods after which the sound is most like itself, with how unlike
    /// it still is: 0 is the same, 1 is noise.
    private static func candidates(_ x: UnsafePointer<Float>, _ window: Int, _ shortest: Int, _ longest: Int, _ d: inout [Float]) -> [Candidate] {
        var sum: Float = 0
        d[0] = 1
        for lag in 1...(longest + 1) {
            // Around the same middle for all.
            let first = (longest - lag) / 2
            var value: Float = 0
            for index in 0..<window {
                let difference = x[first + index] - x[first + index + lag]
                value += difference * difference
            }
            sum += value
            d[lag] = sum > 0 ? value * Float(lag) / sum : 1
        }
        var found: [Candidate] = []
        for lag in shortest...longest where d[lag] < 0.5 && d[lag] <= d[lag - 1] && d[lag] < d[lag + 1] {
            let (a, b, c) = (d[lag - 1], d[lag], d[lag + 1]), bend = a - 2 * b + c
            found.append(Candidate(lag: Float(lag) + (bend > 0 ? 0.5 * (a - c) / bend : 0), doubt: max(0, b)))
        }
        return Array(found.sorted { $0.doubt < $1.doubt }.prefix(6))
    }

    /// The way through the candidates that costs least. Without a pitch costs
    /// something too, and so does every change between with and without.
    private static func path(_ candidates: [[Candidate]]) -> [Float?] {
        let silent: Float = 0.34, change: Float = 0.25, jump: Float = 1.6
        // The last state is the one without a pitch.
        var costs: [Float] = [0], from: [[Int8]] = []
        from.reserveCapacity(candidates.count)
        for (frame, now) in candidates.enumerated() {
            let before = frame > 0 ? candidates[frame - 1] : []
            var new = [Float](repeating: 0, count: now.count + 1), origin = [Int8](repeating: 0, count: now.count + 1)
            for state in 0...now.count {
                var best = Float.infinity, place = 0
                for old in 0...before.count {
                    var cost = costs[old]
                    if state < now.count, old < before.count {
                        let distance = abs(log2(now[state].lag / before[old].lag))
                        // A voice glides; more than a third at once is a jump.
                        cost += jump * min(distance, 1) + (distance > 0.3 ? 0.35 : 0)
                    } else if (state < now.count) != (old < before.count) {
                        cost += change
                    }
                    if cost < best { (best, place) = (cost, old) }
                }
                // A period twice as long is as good in theory, so a short one
                // gets a little help.
                new[state] = best + (state < now.count ? now[state].doubt + 0.0016 * now[state].lag : silent)
                origin[state] = Int8(place)
            }
            let least = new.min() ?? 0
            costs = new.map { $0 - least }
            from.append(origin)
        }
        var result = [Float?](repeating: nil, count: candidates.count)
        var state = costs.indices.min { costs[$0] < costs[$1] } ?? 0
        for frame in candidates.indices.reversed() {
            if state < candidates[frame].count { result[frame] = candidates[frame][state].lag }
            state = Int(from[frame][state])
        }
        return result
    }

    /// A period to a fraction of a sample, from all samples.
    private static func refined(_ lag: Double, in x: [Float], at middle: Double, within: Double) -> Double {
        let near = Int(lag.rounded()), reach = Int(within.rounded(.up)) + 1, window = max(2 * near, 256)
        let lags = max(2, near - reach)...(near + reach)
        guard Int(middle) - (window + lags.upperBound) / 2 - 1 >= 0, Int(middle) + (window + lags.upperBound) / 2 + 1 < x.count else { return lag }
        let values = x.withUnsafeBufferPointer { x in
            lags.map { lag -> Double in
                let first = Int(middle) - (window + lag) / 2
                var value: Float = 0
                for index in first..<(first + window) {
                    let difference = x[index] - x[index + lag]
                    value += difference * difference
                }
                return Double(value)
            }
        }
        guard let best = values.indices.min(by: { values[$0] < values[$1] }), best > 0, best < values.count - 1 else { return lag }
        let (a, b, c) = (values[best - 1], values[best], values[best + 1]), bend = a - 2 * b + c
        return Double(lags.lowerBound + best) + (bend > 0 ? 0.5 * (a - c) / bend : 0)
    }

    /// The stretches with a pitch, as places in `keys`.
    var stretches: [Range<Int>] {
        var all: [Range<Int>] = [], start: Int?
        for index in 0...keys.count {
            let sings = index < keys.count && keys[index] != nil
            if sings, start == nil { start = index }
            if !sings, let first = start { all.append(first..<index); start = nil }
        }
        return all
    }

    /// Less than five hundredths of a second is no singing.
    private mutating func dropShort() { for stretch in stretches where stretch.count < 5 { for index in stretch { keys[index] = nil } } }
}
