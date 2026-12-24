// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Moves the pitch of a voice from moment to moment and leaves its color and
/// its length as they are.
///
/// A voice is a row of pulses that the mouth colors. So the recording is cut
/// at its pulses, and the pieces, two pulses long and faded in and out, are
/// put closer together or further apart; some are used twice or left out
/// (PSOLA, Moulines and Charpentier, 1990). Where nothing is moved, the
/// pieces fall on their own places and add up to what was there.
enum VoiceShifter {
    private struct Mark { var place: Double, sung: Bool }

    /// `channels` are as long as each other. `shifts` are in semitones, one
    /// for each place in `pitch.keys`.
    static func shifted(_ channels: [[Float]], rate: Double, pitch: SungPitch, shifts: [Double], progress: (Double) throws -> Void = { _ in }) throws -> [[Float]] {
        guard let count = channels.first?.count, count > 0 else { return channels }
        let mono = channels.count == 1 ? channels[0] : (0..<count).map { index in channels.reduce(0) { $0 + $1[index] } / Float(channels.count) }
        let step = SungPitch.step * rate
        func shift(at place: Double) -> Double {
            let index = place / step, low = min(max(0, Int(index)), shifts.count - 1), high = min(low + 1, shifts.count - 1)
            return shifts.isEmpty ? 0 : shifts[low] + (shifts[high] - shifts[low]) * min(1, max(0, index - Double(low)))
        }

        var output = channels
        // Only where something moves is anything made anew.
        for stretch in pitch.stretches where stretch.contains(where: { abs(shifts[$0]) > 0.005 }) {
            try progress(Double(stretch.lowerBound) / Double(pitch.keys.count))
            let marks = pulses(in: mono, stretch, pitch, step: step, rate: rate)
            guard marks.count > 3 else { continue }
            // The new places, and the piece for each.
            var places: [(place: Double, mark: Int)] = [], place = marks[0], mark = 0
            while place <= marks.last! + 0.5 {
                while mark < marks.count - 1, abs(marks[mark + 1] - place) < abs(marks[mark] - place) { mark += 1 }
                places.append((place, mark))
                let period = mark < marks.count - 1 ? marks[mark + 1] - marks[mark] : marks[mark] - marks[mark - 1]
                place += period / pow(2, shift(at: place) / 12)
            }
            for channel in channels.indices { join(channels[channel], marks, places, into: &output[channel]) }
        }
        return output
    }

    /// Where the pulses are: each is as far from the one before as makes the
    /// sound around both most alike.
    private static func pulses(in x: [Float], _ stretch: Range<Int>, _ pitch: SungPitch, step: Double, rate: Double) -> [Double] {
        func period(at place: Double) -> Double {
            let index = min(max(stretch.lowerBound, Int((place / step).rounded())), stretch.upperBound - 1)
            return rate / SungPitch.frequency(ofKey: pitch.keys[index] ?? 60)
        }
        let begin = max(0, Double(stretch.lowerBound) * step), end = min(Double(x.count - 1), Double(stretch.upperBound - 1) * step)
        // The first one is where the sound is strongest.
        let first = Int(begin), reach = Int(period(at: begin))
        guard first + reach < x.count, let top = (first...first + reach).max(by: { abs(x[$0]) < abs(x[$1]) }) else { return [] }
        var marks = [Double(top)]
        return x.withUnsafeBufferPointer { x in
            while true {
                let last = marks.last!, long = period(at: last), old = Int(last.rounded()), window = Int(long * 0.75)
                let near = Int(long * 0.88)...Int((long * 1.12).rounded(.up))
                guard last + long < end, old - window >= 0, old + near.upperBound + window + 1 < x.count else { return marks }
                var likeness: [Double] = []
                for lag in near {
                    var product: Float = 0, square: Float = 0
                    for offset in -window...window {
                        let a = x[old + offset], b = x[old + lag + offset]
                        product += a * b
                        square += b * b
                    }
                    likeness.append(Double(product / max(square, 1e-12).squareRoot()))
                }
                let best = likeness.indices.max { likeness[$0] < likeness[$1] }!
                var lag = Double(near.lowerBound + best)
                if best > 0, best < likeness.count - 1 {
                    let (a, b, c) = (likeness[best - 1], likeness[best], likeness[best + 1]), bend = a - 2 * b + c
                    if bend < 0 { lag += 0.5 * (a - c) / bend }
                } else {
                    lag = long // nothing like it there
                }
                marks.append(Double(old) + lag)
            }
        }
    }

    /// Puts the pieces at their new places. At both ends they turn into the
    /// recording as it is.
    private static func join(_ x: [Float], _ marks: [Double], _ places: [(place: Double, mark: Int)], into output: inout [Float]) {
        let from = Int(places.first!.place.rounded(.up)), to = Int(places.last!.place)
        guard from < to else { return }
        var sum = [Float](repeating: 0, count: to - from + 1), weights = sum
        for index in places.indices {
            let (place, mark) = places[index]
            func gap(_ all: [Double], _ a: Int, _ b: Int) -> Double { all.indices.contains(a) && all.indices.contains(b) ? all[b] - all[a] : 0 }
            // At least up to the next piece, so that there is no hole.
            var before = gap(marks, mark - 1, mark), after = gap(marks, mark, mark + 1)
            if before == 0 { before = after }
            if after == 0 { after = before }
            if index > 0 { before = max(before, place - places[index - 1].place) }
            if index < places.count - 1 { after = max(after, places[index + 1].place - place) }
            let first = max(from, Int((place - before).rounded(.up))), last = min(to, Int(place + after))
            guard first <= last else { continue }
            // In the recording it is this much earlier, mostly by a fraction.
            let moved = marks[mark] - place, whole = moved.rounded(.down), part = moved - whole, taps = part < 1e-4 || part > 1 - 1e-4 ? nil : filter(part)
            let shift = Int(part > 1 - 1e-4 ? whole + 1 : whole)
            for out in first...last {
                let distance = Double(out) - place
                let weight = Float(0.5 + 0.5 * cos(.pi * distance / (distance < 0 ? before : after)))
                var value: Float = 0
                if let taps {
                    let base = out + shift - taps.count / 2 + 1
                    if base >= 0, base + taps.count <= x.count { for tap in taps.indices { value += taps[tap] * x[base + tap] } }
                } else if x.indices.contains(out + shift) {
                    value = x[out + shift]
                }
                sum[out - from] += weight * value
                weights[out - from] += weight
            }
        }
        for index in sum.indices where weights[index] > 0.01 { output[from + index] = sum[index] / weights[index] }
        // The last piece may not end where the recording goes on.
        let soft = min(256, sum.count / 4)
        for index in 0..<soft {
            let share = Float(index + 1) / Float(soft + 1)
            output[from + index] = share * output[from + index] + (1 - share) * x[from + index]
            output[to - index] = share * output[to - index] + (1 - share) * x[to - index]
        }
    }

    /// The value between two samples, `part` of the way to the second.
    private static func filter(_ part: Double) -> [Float] {
        let taps = (0..<16).map { tap -> Double in
            let x = Double(tap - 7) - part, window = 0.5 + 0.5 * cos(.pi * x / 8.5)
            return (abs(x) < 1e-9 ? 1 : sin(.pi * x) / (.pi * x)) * window
        }
        let sum = taps.reduce(0, +)
        return taps.map { Float($0 / sum) }
    }
}
