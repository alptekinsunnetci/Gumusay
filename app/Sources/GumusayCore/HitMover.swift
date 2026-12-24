// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Moves the hits of a recording to other times.
///
/// Every hit keeps its attack, sample by sample. The time between two hits
/// gets longer or shorter where it is heard least: a short piece of the sound
/// is played again or left out, where both ends are most alike, and one fades
/// into the other. All else stays as it is.
enum HitMover {
    /// All channels are cut at the same places, so that several microphones
    /// stay in phase. `hits` are pairs of seconds in the recording, both
    /// growing. The first and the last sample stay where they are.
    static func moved(_ channels: [[Float]], rate: Double, hits: [(from: Double, to: Double)], progress: (Double) throws -> Void = { _ in }) throws -> [[Float]] {
        guard let count = channels.first?.count, count > 0, hits.contains(where: { abs($0.from - $0.to) * rate >= 1 }) else { return channels }
        // A hit begins a little before it is loud.
        let early = Int(0.006 * rate)
        var places: [(from: Int, to: Int)] = [(0, 0)]
        for hit in hits {
            let place = (from: Int((hit.from * rate).rounded()) - early, to: Int((hit.to * rate).rounded()) - early)
            if place.from > places.last!.from, place.to > places.last!.to, place.from < count, place.to < count { places.append(place) }
        }
        places.append((count, count))
        var output = channels.map { _ in [Float](repeating: 0, count: count) }
        for index in 0..<places.count - 1 {
            if index % 16 == 0 { try progress(Double(index) / Double(places.count)) }
            fill(places[index], places[index + 1], channels, &output, rate)
        }
        return output
    }

    /// Writes what is between two hits.
    private static func fill(_ first: (from: Int, to: Int), _ next: (from: Int, to: Int), _ x: [[Float]], _ output: inout [[Float]], _ rate: Double) {
        let long = next.to - first.to, change = (next.from - next.to) - (first.from - first.to)
        // `shift` is how much earlier or later in the recording the sound is.
        var place = first.to, shift = first.from - first.to
        func copy(to end: Int) {
            guard end > place else { return }
            for channel in x.indices { output[channel].replaceSubrange(place..<end, with: x[channel][place + shift..<end + shift]) }
            place = end
        }
        guard change != 0 else { return copy(to: next.to) }
        // At most this much is repeated or left out at once.
        let fade = max(1, min(Int(0.012 * rate), long / 5)), piece = Int(0.03 * rate)
        var steps = max(1, Int((Double(abs(change)) / Double(piece)).rounded(.up)))
        var head = min(Int(0.045 * rate), long / 2)
        // What is repeated must not begin with the attack, and what comes
        // before the next hit must not have it yet.
        func room(_ steps: Int, _ head: Int) -> Int { long - head - steps * fade - (change < 0 ? 2 * (-change / steps + 1) : 0) }
        while room(steps, head) < 0, head > 1 { head /= 2 }
        while room(steps, head) < 0, steps < 40, (steps + 1) * fade < long - head { steps += 1 }
        for left in (1...steps).reversed() {
            let wanted = shift + (next.from - next.to - shift) / left, reach = left == 1 ? 0 : min(Int(0.004 * rate), abs(wanted - shift) / 4)
            let first = max(place, first.to + head, first.from + head - (wanted - reach))
            let last = min(next.to - fade * left, next.from - fade - max(shift, wanted + reach))
            // The cuts to come need some room as well.
            let best = first <= last ? cut(x, first...first + (last - first) / left, shift, wanted, reach, fade, rate) : (place: max(place, last), shift: wanted)
            copy(to: best.place)
            crossfade(x, &output, at: best.place, shift, best.shift, fade)
            place = min(best.place + fade, next.to)
            shift = best.shift
        }
        copy(to: next.to)
    }

    /// The place and the shift where the sound before and after a cut differ
    /// least. That is also where it is quiet.
    private static func cut(_ x: [[Float]], _ range: ClosedRange<Int>, _ old: Int, _ wanted: Int, _ reach: Int, _ fade: Int, _ rate: Double) -> (place: Int, shift: Int) {
        var best = (place: range.lowerBound, shift: wanted), least = Float.infinity
        let count = x[0].count
        for place in stride(from: range.lowerBound, through: range.upperBound, by: max(1, Int(0.003 * rate))) {
            for shift in stride(from: wanted - reach, through: wanted + reach, by: max(1, Int(rate / 11_000))) {
                guard place + min(old, shift) >= 0, place + max(old, shift) + fade <= count else { continue }
                var sum: Float = 0
                for channel in x {
                    channel.withUnsafeBufferPointer { x in
                        for index in stride(from: 0, to: fade, by: 3) {
                            let difference = x[place + old + index] - x[place + shift + index]
                            sum += difference * difference
                        }
                    }
                    if sum >= least { break }
                }
                if sum < least { (best, least) = ((place, shift), sum) }
            }
        }
        return best
    }

    private static func crossfade(_ x: [[Float]], _ output: inout [[Float]], at place: Int, _ old: Int, _ new: Int, _ fade: Int) {
        let count = x[0].count
        // Two sounds that are not alike get quieter in the middle of a fade.
        var both = 0.0, one = 1e-12, other = 1e-12
        func value(_ channel: Int, _ index: Int) -> Float { index >= 0 && index < count ? x[channel][index] : 0 }
        for channel in x.indices {
            for index in 0..<fade {
                let (a, b) = (Double(value(channel, place + old + index)), Double(value(channel, place + new + index)))
                (both, one, other) = (both + a * b, one + a * a, other + b * b)
            }
        }
        let alike = max(0, both / (one * other).squareRoot())
        for index in 0..<fade where place + index < count {
            let share = 0.5 - 0.5 * cos(.pi * (Double(index) + 0.5) / Double(fade)), rest = 1 - share
            let level = 1 / (share * share + rest * rest + 2 * alike * share * rest).squareRoot()
            for channel in x.indices {
                output[channel][place + index] = Float(level * (rest * Double(value(channel, place + old + index)) + share * Double(value(channel, place + new + index))))
            }
        }
    }
}
