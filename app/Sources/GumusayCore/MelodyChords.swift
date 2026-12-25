// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Finds chords for a melody that has none yet, one or two for each bar: those
/// that have its notes, and that follow each other as chords do in songs.
public struct MelodyChords: Sendable {
    /// A note of the melody, in quarter notes from the first bar on.
    public struct Tone: Equatable, Sendable {
        public let start, length: Double
        public let pitch: Int

        public init(start: Double, length: Double, pitch: Int) { (self.start, self.length, self.pitch) = (start, length, pitch) }
        var end: Double { start + length }
    }

    /// What the song is to sound like.
    public enum Taste: String, CaseIterable, Sendable {
        /// The chords that everybody can play, one for each bar.
        case simple
        /// More of them, and two in a bar where the melody asks for it.
        case lively
        /// The sadder ones, where both fit.
        case darker
        /// With a fourth note, as in jazz and soul.
        case jazzy

        public var name: String {
            switch self {
            case .simple: L("Sade")
            case .lively: L("Hareketli")
            case .darker: L("Daha hüzünlü")
            case .jazzy: L("Caz gibi")
            }
        }
    }

    public let key: Key
    /// How many quarter notes a bar has.
    public let bar: Double
    private let tones: [Tone]
    private let bars: Int

    /// nil without notes. Finds the key too if it is not known.
    public init?(_ tones: [Tone], bar: Double, key: Key? = nil) {
        // Only what sounds from the first bar on.
        let tones = tones.filter { $0.end > 0.01 && $0.length > 0 }.sorted { $0.start < $1.start }
        guard let last = tones.map(\.start).max(), bar > 0.4 else { return nil }
        (self.tones, self.bar) = (tones, bar)
        bars = min(ChordLine.longest, max(1, Int((last / bar + 0.02).rounded(.up))))
        self.key = key ?? Self.key(of: tones, bar: bar)
    }

    /// The same melody in another key.
    public func with(_ key: Key) -> MelodyChords { MelodyChords(tones, bar: bar, key: key) ?? self }

    /// Long notes and those on the beat say most about it, and so does the
    /// last one.
    private static func key(of tones: [Tone], bar: Double) -> Key {
        var amounts = [Double](repeating: 0, count: 12)
        for tone in tones { amounts[tone.pitch % 12] += tone.length }
        let all = amounts.reduce(0, +)
        if let last = tones.last { amounts[last.pitch % 12] += 0.15 * all }
        return Key.likely(for: amounts)
    }

    // MARK: - Which chords there are

    /// A chord of the key, with the root counted from its keynote.
    private struct Choice {
        let root: Int, kind: Chord.Kind
        /// How much it takes to choose it.
        let cost: Double
    }

    private static func choices(minor: Bool, _ taste: Taste) -> [Choice] {
        typealias Entry = (Int, Chord.Kind, Double)
        let plain: [Entry] = minor
            ? [(0, .minor, 0), (5, .minor, 0.15), (7, .major, 0.2), (7, .minor, 0.45), (8, .major, 0.3), (3, .major, 0.3), (10, .major, 0.25)]
            : [(0, .major, 0), (5, .major, 0.15), (7, .major, 0.05), (9, .minor, 0.45), (2, .minor, 0.55)]
        let more: [Entry] = minor
            ? [(5, .major, 0.8), (2, .diminished, 0.9), (0, .major, 1.3)]
            : [(4, .minor, 0.75), (2, .major, 0.8), (4, .major, 1.1), (9, .major, 1.1), (10, .major, 0.9), (5, .minor, 1.2)]
        let entries: [Entry]
        switch taste {
        case .simple: entries = plain
        case .lively: entries = plain + more
        case .darker:
            // The minor ones cost nothing and the others more.
            entries = (plain + more).map { ($0.0, $0.1, $0.1 == .minor ? $0.2 * 0.2 : $0.2 + (minor ? 0.15 : 0.35)) }
        case .jazzy:
            entries = minor
                ? [(0, .minorSeventh, 0), (5, .minorSeventh, 0.15), (7, .seventh, 0.1), (2, .halfDiminished, 0.2), (8, .majorSeventh, 0.25), (3, .majorSeventh, 0.3), (10, .seventh, 0.3)]
                : [(0, .majorSeventh, 0), (5, .majorSeventh, 0.2), (7, .seventh, 0.05), (9, .minorSeventh, 0.2), (2, .minorSeventh, 0.1), (4, .minorSeventh, 0.4), (2, .seventh, 0.8), (9, .seventh, 0.8)]
        }
        return entries.map { Choice(root: $0.0, kind: $0.1, cost: $0.2) }
    }

    // MARK: - What fits

    /// Chosen with half of the tunes that MelodyChordsTests knows.
    struct Weights {
        /// How much the melody counts beside what the chords like.
        var melody = 3.6
        /// For another chord than before at a bar, and in the middle of one.
        var change = 0.5, changeInside = 0.9
        /// The way of the roots: a fifth down, a fifth up, by a step, by a third.
        var fifthDown = 0.55, fifthUp = 0.1, step = 0.1, third = 0.0
        /// The same chord again.
        var stay = 0.15
        /// Beginning and ending at home, and before the end the fifth.
        var first = 0.5, last = 1.2, closing = 0.4
    }

    /// How well a note sounds over a chord, from -1 to 1.
    private static func fit(_ pitch: Int, _ chord: Choice, keynote: Int, long: Bool) -> Double {
        let over = ((pitch - keynote - chord.root) % 12 + 12) % 12, notes = chord.kind.notes
        if let place = notes.firstIndex(of: over) { return place == 3 ? 0.6 : over == 7 ? 0.9 : 1 }
        // A half step above a note of the chord rubs, and more so if it lasts.
        let rubs = notes.contains((over + 11) % 12)
        return rubs ? (long ? -1 : -0.6) : (long ? -0.4 : -0.2)
    }

    /// The chords of each bar.
    public func line(_ taste: Taste) -> ChordLine { line(taste, Weights()) }

    func line(_ taste: Taste, _ weights: Weights) -> ChordLine {
        let choices = Self.choices(minor: key.minor, taste)
        // Two for a bar only if it has an even half.
        let halves = taste != .simple && bar >= 3.99 ? 2 : 1, slot = bar / Double(halves), count = bars * halves
        /// How well the melody fits each chord in a part of a bar.
        func fits(_ number: Int) -> [Double] {
            let from = Double(number) * slot, to = from + slot
            var sum = [Double](repeating: 0, count: choices.count), all = 0.0
            for tone in tones where tone.start < to - 0.01 && tone.end > from + 0.01 {
                let begin = max(tone.start, from), length = min(tone.end, to) - begin, place = begin - from
                // The first note of a bar and those on a beat are heard more.
                let isOnBeat = abs(place - place.rounded()) < 0.05
                let weight = min(length, 2) * (place < 0.05 ? 1.7 : isOnBeat ? 1.1 : 0.7)
                all += weight
                for index in choices.indices { sum[index] += weight * Self.fit(tone.pitch, choices[index], keynote: key.note, long: length >= 0.9 && isOnBeat) }
            }
            // A bar with little in it says little.
            return all > 0 ? sum.map { $0 / max(all, slot * 0.5) } : sum
        }
        /// How well one chord comes after another.
        func way(_ a: Choice, _ b: Choice, isInside: Bool) -> Double {
            if a.root == b.root { return a.kind == b.kind ? (isInside ? weights.stay : 0) : -0.4 }
            let up = ((b.root - a.root) % 12 + 12) % 12
            let step: Double = switch up {
            case 5: weights.fifthDown
            case 7: weights.fifthUp
            case 1, 2, 10, 11: weights.step
            case 3, 4, 8, 9: weights.third
            default: -0.5
            }
            return step - (isInside ? weights.changeInside : weights.change)
        }

        // The best way to each chord, part by part (Viterbi).
        var scores: [Double] = [], ways: [[Int]] = []
        for number in 0..<count {
            let isLast = number / halves == bars - 1, isBeforeLast = number / halves == bars - 2
            let own = zip(fits(number), choices).map { fit, choice -> Double in
                var score = weights.melody * fit - choice.cost
                if number == 0, choice.root == 0 { score += weights.first }
                if isLast, choice.root == 0 { score += weights.last / Double(halves) }
                if isBeforeLast, choice.root == 7, bars > 2 { score += weights.closing / Double(halves) }
                return score
            }
            guard number > 0 else {
                scores = own
                continue
            }
            var next: [Double] = [], from: [Int] = []
            for index in choices.indices {
                var best = -Double.infinity, place = 0
                for before in choices.indices {
                    let score = scores[before] + way(choices[before], choices[index], isInside: number % halves != 0)
                    if score > best { (best, place) = (score, before) }
                }
                next.append(best + own[index])
                from.append(place)
            }
            scores = next
            ways.append(from)
        }
        var state = scores.indices.max { scores[$0] < scores[$1] } ?? 0, found = [state]
        for way in ways.reversed() {
            state = way[state]
            found.append(state)
        }
        let chords = found.reversed().map { Chord(root: key.note + choices[$0].root, kind: choices[$0].kind) }
        return ChordLine(bars: (0..<bars).map { bar in
            let own = Array(chords[bar * halves..<(bar + 1) * halves])
            return own.allSatisfy { $0 == own[0] } ? [own[0]] : own
        })
    }

    /// One for each taste, without those that came out the same.
    public var suggestions: [(taste: Taste, line: ChordLine)] {
        Taste.allCases.reduce(into: []) { all, taste in
            let line = line(taste)
            if !all.contains(where: { $0.line == line }) { all.append((taste, line)) }
        }
    }
}

extension Project {
    /// The melody of a clip with notes, or what was heard in a recording that
    /// begins `start` seconds into its file; and the bar in which its first
    /// chord begins. nil without a melody.
    public func melody(of clip: Clip, heard: (melody: PitchCorrection, start: Double)? = nil) -> (start: Double, chords: MelodyChords)? {
        let map = tempoMap
        var tones: [(start: Double, end: Double, pitch: Int)] = []
        if let heard {
            for note in heard.melody.notes where note.span.count >= 8 {
                func quarter(_ place: Int) -> Double {
                    map.quarters(at: max(0, clip.start - clip.offset + (heard.start + Double(place) * SungPitch.step) / clip.speed))
                }
                // Nobody sings the beat exactly.
                let begin = (quarter(note.span.lowerBound) * 4).rounded() / 4
                tones.append((begin, max(begin + 0.25, quarter(note.span.upperBound)), Int((note.key + clip.pitch).rounded())))
            }
        } else {
            let origin = origin(of: clip)
            tones = clip.notes.map { (origin + $0.start, origin + $0.end, $0.pitch) }
        }
        let (from, to) = (map.quarters(at: clip.start), map.quarters(at: clip.end))
        tones = tones.filter { $0.end > from + 0.05 && $0.start < to - 0.05 }.map { (max(from, $0.start), min(to, $0.end), $0.pitch) }
        guard let first = tones.map(\.start).min(), let last = tones.map(\.start).max() else { return nil }
        let time = map.seconds(at: first + 0.05)
        var start = map.barStart(at: time)
        let next = map.barEnd(at: time), bar = map.quarters(at: next) - map.quarters(at: start)
        // Notes before the first full bar only lead to it.
        if first - map.quarters(at: start) > bar * 0.45, last > map.quarters(at: next) - 0.05 { start = next }
        let zero = map.quarters(at: start)
        return MelodyChords(tones.map { .init(start: $0.start - zero, length: $0.end - $0.start, pitch: min(max(0, $0.pitch), 127)) }, bar: bar, key: key).map { (start, $0) }
    }
}
