// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Finds each beat of a song whose tempo changes on the way, as that of people
/// does who play without a click.
///
/// First it finds how long a beat is around each moment. Then it looks for the
/// chain of beats that is on the strongest changes of the sound while its
/// steps are as long as that. The chain is that of Daniel Ellis, "Beat Tracking
/// by Dynamic Programming", Journal of New Music Research 36 (2007).
enum BeatFollower {
    /// A beat is at most so much longer or shorter than the usual one.
    private static let span = 1.35
    /// How much a song would rather keep its tempo, and how exactly the steps
    /// keep to it. Both were chosen with the songs of GTZAN.
    private static let stiffness = 20.0, tightness = 300.0
    private static let reach = 400, hop = 50

    /// `changes` is how suddenly the sound changes at each moment, and `beat`
    /// about how long a beat is, in moments. Returns the moments of the beats.
    static func beats(_ changes: [Double], beat: Double) -> [Double] {
        guard changes.count > 2 * reach, beat > 4 else { return [] }
        let smooth = smoothed(changes)
        return chain(smooth, lengths(smooth, beat: beat))
    }

    /// A beat does not have to be exact to a moment.
    private static func smoothed(_ values: [Double]) -> [Double] {
        let weights = (-6...6).map { exp(-0.5 * pow(Double($0) / 2, 2)) }
        return values.indices.map { index in
            var sum = 0.0
            for (place, weight) in weights.enumerated() where values.indices.contains(index + place - 6) { sum += weight * values[index + place - 6] }
            return sum
        }
    }

    /// How long a beat is at each moment.
    private static func lengths(_ values: [Double], beat: Double) -> [Double] {
        let steps = Int((log(span) / 0.01).rounded(.down))
        let lengths = (-steps...steps).map { beat * exp(Double($0) * 0.01) }
        let shortest = Int(lengths[0]), longest = Int(4 * lengths[lengths.count - 1]) + 2
        let mean = values.reduce(0, +) / Double(values.count)
        let window = (0...2 * reach).map { Float(0.5 - 0.5 * cos(.pi * Double($0) / Double(reach))) }
        let centers = Array(stride(from: 0, to: values.count, by: hop))
        /// How well the sound around a moment repeats after one to four beats.
        func scores(_ center: Int) -> [Double] {
            let part = window.indices.map { index -> Float in
                let place = center + index - reach
                return values.indices.contains(place) ? Float(values[place] - mean) * window[index] : 0
            }
            let repeats = part.withUnsafeBufferPointer { part -> [Double] in
                let all = part.reduce(0) { $0 + $1 * $1 } + 1e-9
                return (shortest...longest).map { lag in
                    var sum: Float = 0
                    if lag < part.count { for index in 0..<part.count - lag { sum += part[index] * part[index + lag] } }
                    return Double(sum / all)
                }
            }
            return lengths.map { length in
                (1...4).reduce(0) { sum, number in
                    let lag = Double(number) * length - Double(shortest), index = Int(lag)
                    return sum + (repeats[index] + (lag - Double(index)) * (repeats[index + 1] - repeats[index])) / Double(number).squareRoot()
                }
            }
        }
        // The way through all of them that has the best sum.
        var best = scores(0), from: [[Int]] = []
        for center in centers.dropFirst() {
            let own = scores(center)
            // A step to a neighbour costs as much from everywhere, so two
            // passes find the best one.
            let cost = stiffness * 0.01
            var top = best, origin = Array(best.indices)
            for index in top.indices.dropFirst() where top[index - 1] - cost > top[index] { (top[index], origin[index]) = (top[index - 1] - cost, origin[index - 1]) }
            for index in top.indices.dropLast().reversed() where top[index + 1] - cost > top[index] {
                (top[index], origin[index]) = (top[index + 1] - cost, origin[index + 1])
            }
            best = zip(top, own).map(+)
            from.append(origin)
        }
        var way = [best.indices.max { best[$0] < best[$1] }!]
        for origin in from.reversed() { way.append(origin[way[way.count - 1]]) }
        way.reverse()
        return values.indices.map { index in
            let place = Double(index) / Double(hop), left = min(Int(place), way.count - 1), right = min(left + 1, way.count - 1)
            let (a, b) = (lengths[way[left]], lengths[way[right]])
            return a + (place - Double(left)) * (b - a)
        }
    }

    private static func chain(_ values: [Double], _ lengths: [Double]) -> [Double] {
        let mean = values.reduce(0, +) / Double(values.count)
        let deviation = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot() + 1e-9
        var sums = values.map { $0 / deviation }, from = [Int](repeating: -1, count: values.count)
        for moment in values.indices {
            let length = lengths[moment]
            let first = max(0, Int((Double(moment) - 1.6 * length).rounded())), last = Int((Double(moment) - 0.6 * length).rounded())
            guard first <= last else { continue }
            var top = 0.0
            for before in first...last {
                let off = log(Double(moment - before) / length), sum = sums[before] - tightness * off * off
                if sum > top { (top, from[moment]) = (sum, before) }
            }
            sums[moment] += top
        }
        let end = max(0, values.count - Int(lengths[lengths.count - 1]))
        var beats = [(end..<values.count).max { sums[$0] < sums[$1] }!]
        while from[beats[beats.count - 1]] >= 0 { beats.append(from[beats[beats.count - 1]]) }
        return beats.reversed().map { place in
            // Between two moments.
            guard place > 0, place + 1 < values.count else { return Double(place) }
            let bend = values[place - 1] - 2 * values[place] + values[place + 1]
            return Double(place) + (bend < 0 ? min(max(-0.5, 0.5 * (values[place - 1] - values[place + 1]) / bend), 0.5) : 0)
        }
    }
}

extension HeardTempo {
    /// Where a beat is, counted from the first bar on. Before and after the
    /// bars that were heard it goes on as fast as there.
    func place(ofBeat number: Int, perBar: Int) -> Double {
        guard bars.count > 1 else { return firstBar + Double(number) * 60 / bpm }
        let bar = min(max(0, Int((Double(number) / Double(perBar)).rounded(.down))), bars.count - 2)
        return bars[bar] + Double(number - bar * perBar) * (bars[bar + 1] - bars[bar]) / Double(perBar)
    }

    /// Where the bars begin if the song has so many beats per minute: as heard,
    /// or with half or double as many. nil if it is something else.
    public func bars(at bpm: Double) -> [Double]? {
        guard bars.count > 2, bpm > 0 else { return nil }
        func fits(_ ratio: Double) -> Bool { abs(bpm / self.bpm / ratio - 1) < 0.02 }
        if fits(1) { return bars }
        if fits(0.5) { return stride(from: 0, to: bars.count, by: 2).map { bars[$0] } }
        if fits(2) { return zip(bars, bars.dropFirst()).flatMap { [$0, ($0 + $1) / 2] } + [bars[bars.count - 1]] }
        return nil
    }
}

extension Project {
    /// The grid takes over where the bars of a song without a steady tempo
    /// begin. `bars` are in seconds from the beginning of its clip. The audio
    /// only moves until its first bar begins with one.
    public mutating func follow(_ bars: [Double], ofClip id: UUID, bpm: Double) {
        guard bars.count > 1, let start = clip(id)?.start else { return }
        var tempo = tempo(at: start)
        tempo.bpm = bpm
        let quarters = tempo.bar / tempo.quarter
        // As few changes as possible: a part goes on for as long as all bars
        // in it are where they should be, or nearly.
        var parts: [(bar: Int, bpm: Double)] = [], first = 0
        while first < bars.count - 1 {
            var last = first + 1
            while last + 1 < bars.count {
                let length = (bars[last + 1] - bars[first]) / Double(last + 1 - first)
                guard (first + 1...last).allSatisfy({ abs(bars[first] + Double($0 - first) * length - bars[$0]) < Self.nearlyThere }) else { break }
                last += 1
            }
            parts.append((first, quarters * 60 * Double(last - first) / (bars[last] - bars[first])))
            first = last
        }
        guard parts.allSatisfy({ Tempo.range.contains($0.bpm) }) else { return }
        tempo.bpm = parts[0].bpm
        setTempo(tempo, at: start)
        alignAudio(barAt: start + bars[0])
        guard let start = clip(id)?.start else { return }
        let map = tempoMap, begin = map.bar(at: map.nearestBar(to: start + bars[0]))
        keepingBars { project in
            project.tempoChanges.removeAll { $0.bar >= begin && $0.bar > 0 }
            for part in parts {
                let new = Tempo(bpm: part.bpm, beats: tempo.beats, unit: tempo.unit), bar = begin + part.bar
                if bar == 0 { project.tempo = new } else if project.tempoMap.parts.last?.tempo != new { project.tempoChanges.append(TempoChange(bar: bar, tempo: new)) }
            }
        }
    }

    /// Where the grid follows a song its bars begin so many beats earlier in
    /// the music. Returns whether it does.
    mutating func shiftBars(by beats: Int) -> Bool {
        let map = tempoMap
        guard !map.isConstant, map.parts.allSatisfy({ ($0.tempo.beats, $0.tempo.unit) == (tempo.beats, tempo.unit) }),
              let clip = clips.filter({ !$0.hasNotes }).max(by: { $0.length < $1.length }) else { return false }
        let beat = tempo.beat / tempo.quarter, last = map.bar(at: clip.end)
        let bars = (0...last + 1).map { map.seconds(at: map.quarters(at: map.start(ofBar: $0)) - Double(beats) * beat) - clip.start }
            .filter { $0 > -0.001 && $0 <= clip.length + 0.001 }
        guard bars.count > 1 else { return false }
        follow(bars, ofClip: clip.id, bpm: map.tempo(at: clip.start).bpm)
        return true
    }

    /// In seconds; what nobody hears.
    private static let nearlyThere = 0.025
}
