// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How loud recordings are over the time of the song, to find the best place
/// for a cut between two words, and the pauses.
public struct VoiceLevels: Equatable, Sendable {
    public static let step = SoundFinder.step
    /// In dB, one for each hundredth of a second.
    public private(set) var levels: [Float]

    public init(length: Double) { levels = Array(repeating: Self.silence, count: Int((max(0, length) / Self.step).rounded(.up))) }

    private static let silence: Float = -120

    /// Where a clip plays, with the levels of its whole file.
    public mutating func add(_ file: [Float], of clip: Project.Clip) {
        guard !clip.mute else { return }
        for place in places(from: clip.start, to: clip.end) {
            let time = (Double(place) + 0.5) * Self.step - clip.start, index = Int((clip.offset + time) * clip.speed / Self.step)
            if file.indices.contains(index) { levels[place] = max(levels[place], file[index]) }
        }
    }

    /// Something that is no recording, such as the notes of an instrument.
    public mutating func add(_ part: Range<Double>) {
        for place in places(from: part.lowerBound, to: part.upperBound) { levels[place] = max(levels[place], -20) }
    }

    private func places(from start: Double, to end: Double) -> Range<Int> {
        let first = min(levels.count, max(0, Int(start / Self.step)))
        return first..<min(levels.count, max(first, Int(end / Self.step)))
    }

    /// The most quiet moment around a time, and rather a near one.
    public func quietest(near time: Double, within reach: Double = 0.12) -> Double {
        let middle = Int((time / Self.step).rounded()), far = Int((reach / Self.step).rounded())
        var best = (cost: Double.infinity, place: middle)
        for place in max(1, middle - far)...max(1, middle + far) where place < levels.count {
            let around = levels[max(0, place - 1)...min(levels.count - 1, place + 1)]
            let level = Double(around.reduce(0, +)) / Double(around.count)
            let cost = max(-80, level) + 60 * Double(abs(place - middle)) * Self.step
            if cost < best.cost { best = (cost, place) }
        }
        return best.cost == .infinity ? time : Double(best.place) * Self.step
    }

    /// What to take out so that no pause is longer than `rest`. Only those that
    /// are longer than `limit`; the beginning and the end stay.
    public func pauses(longerThan limit: Double, leaving rest: Double) -> [Range<Double>] {
        let finder = SoundFinder(levels: levels)
        guard let threshold = finder.guess else { return [] }
        let sounds = finder.sounds(above: threshold, pause: max(0.1, limit))
        return zip(sounds, sounds.dropFirst()).compactMap { one, next in
            let from = one.upperBound + rest / 2, to = next.lowerBound - rest / 2
            return to - from > 0.05 ? from..<to : nil
        }
    }

    /// The levels of a file with two channels that is read in blocks.
    public struct Listener {
        private let rate: Double
        /// A hundredth of a second is no whole number of samples at 22050 Hz,
        /// so the blocks are not all as long: or they would drift away.
        private var begins = 0, ends: Int
        private var left: Float = 0, right: Float = 0, heard = 0
        public private(set) var levels: [Float] = []

        public init(rate: Double) {
            self.rate = max(1000, rate)
            ends = Int((self.rate * VoiceLevels.step).rounded())
        }

        public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
            var index = 0
            while index + 1 < samples.count {
                left += samples[index] * samples[index]
                right += samples[index + 1] * samples[index + 1]
                heard += 1
                index += 2
                if heard == ends {
                    levels.append(10 * log10(max(max(left, right) / Float(ends - begins), 1e-12)))
                    (left, right) = (0, 0)
                    begins = ends
                    ends = Int((Double(levels.count + 1) * rate * VoiceLevels.step).rounded())
                }
            }
        }
    }
}

/// A word of the lyrics by where it stands.
public struct WordPlace: Hashable, Comparable, Sendable {
    public let line, word: Int

    public init(_ line: Int, _ word: Int) { (self.line, self.word) = (line, word) }

    public static func < (a: Self, b: Self) -> Bool { (a.line, a.word) < (b.line, b.word) }
}

/// Something in a talk that nobody would miss.
public struct SpeechFlaw: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable {
        /// "um", "ııı".
        case filler
        /// The same word twice, which may be meant so.
        case repeated
    }

    public let kind: Kind
    public let place: WordPlace
    public let time: Double
    /// The words before it, it, and those after it.
    public let before, text, after: String

    public var id: WordPlace { place }
}

extension Project {
    /// The recordings that are cut where the words are: those with a voice, or
    /// all if none is known as such.
    public var spokenTracks: Set<UUID> {
        let voices = vocalTracks
        return Set(voices.isEmpty ? tracks.filter { $0.clips.contains { !$0.hasNotes } }.map(\.id) : voices)
    }

    private func word(_ place: WordPlace) -> LyricLine.Word? {
        guard lyrics.indices.contains(place.line), lyrics[place.line].words.indices.contains(place.word) else { return nil }
        return lyrics[place.line].words[place.word]
    }

    // MARK: - What can go

    /// Without them the talk says the same.
    public var speechFlaws: [SpeechFlaw] {
        lyrics.enumerated().flatMap { row, line -> [SpeechFlaw] in
            line.words.indices.compactMap { index -> SpeechFlaw? in
                let word = line.words[index].text, next = index + 1 < line.words.count ? line.words[index + 1] : nil
                let kind: SpeechFlaw.Kind
                if Self.isFiller(word), index == 0 || Double(line.words[index - 1].text) == nil {
                    kind = .filler
                } else if let next, next.start - line.words[index].start < 1.5, !WordMatch.plain(word).isEmpty, WordMatch.plain(word) == WordMatch.plain(next.text), Double(word) == nil {
                    kind = .repeated
                } else {
                    return nil
                }
                func text(_ part: Range<Int>) -> String { line.words[part].map(\.text).joined(separator: " ") }
                return SpeechFlaw(kind: kind, place: WordPlace(row, index), time: line.words[index].start, before: text(max(0, index - 4)..<index),
                                  text: word, after: text(index + 1..<min(line.words.count, index + 5)))
            }
        }
    }

    /// In the languages in which such a sound is no other word.
    static func isFiller(_ word: String) -> Bool {
        let letters = word.lowercased(with: Locale(identifier: "tr")).filter(\.isLetter)
        guard letters.count > 1, !word.filter(\.isLetter).allSatisfy({ $0 == "I" }) else { return false } // no Roman numbers
        // However long it was: "ııııı" is "ı".
        let short = letters.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
        return ["ı", "e", "a", "ö", "ıh", "ım", "hm", "hım", "m", "um", "uh", "uhm", "erm", "äh", "ähm", "öh", "öhm", "euh", "ehm"].contains(short)
    }

    // MARK: - Cutting

    /// When these words are spoken: until the next one begins, or until the
    /// line is over.
    public func part(of words: ClosedRange<WordPlace>) -> Range<Double>? {
        guard let first = word(words.lowerBound), let last = word(words.upperBound) else { return nil }
        let line = lyrics[words.upperBound.line], next = words.upperBound.line + 1 < lyrics.count ? lyrics[words.upperBound.line + 1].start : .infinity
        let end = word(WordPlace(words.upperBound.line, words.upperBound.word + 1))?.start ?? min(next, line.end)
        return first.start < max(end, last.start) ? first.start..<max(end, last.start + 0.05) : nil
    }

    /// What is taken out for these words and pauses, in order. `levels` says
    /// where between two words it is quiet.
    public func cuts(_ words: [ClosedRange<WordPlace>], pauses: [Range<Double>] = [], levels: VoiceLevels? = nil) -> [Range<Double>] {
        let spoken = words.compactMap { part(of: $0) }.map { part -> Range<Double> in
            guard let levels else { return part }
            let from = levels.quietest(near: part.lowerBound), to = levels.quietest(near: part.upperBound)
            return to - from > 0.03 ? from..<to : part
        }
        var parts: [Range<Double>] = []
        for part in (spoken + pauses).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            // What would stay between two cuts is no more than a click.
            if let last = parts.last, part.lowerBound - last.upperBound < 0.05 {
                parts[parts.count - 1] = last.lowerBound..<max(last.upperBound, part.upperBound)
            } else {
                parts.append(part)
            }
        }
        return parts
    }

    /// Takes words out, with what is heard while they are spoken, and pauses.
    /// What comes after them moves up. `tracks`: only these are cut, and the
    /// others, such as the music under a talk, go on as they were; nil for the
    /// whole song.
    public mutating func cut(_ words: [ClosedRange<WordPlace>], pauses: [Range<Double>] = [], of only: Set<UUID>? = nil, levels: VoiceLevels? = nil) {
        let parts = cuts(words, pauses: pauses, levels: levels)
        guard let first = parts.first else { return }

        var text = lyrics
        for row in text.indices {
            text[row].words = text[row].words.enumerated().filter { index, _ in !words.contains { $0.contains(WordPlace(row, index)) } }.map(\.element)
        }
        text.removeAll { $0.words.isEmpty }
        // How much earlier something is; inside of a cut, it is where the two
        // ends meet.
        func moved(_ time: Double) -> Double {
            time - parts.reduce(0) { $0 + max(0, min(time, $1.upperBound) - $1.lowerBound) }
        }
        for row in text.indices {
            for index in text[row].words.indices { text[row].words[index].start = moved(text[row].words[index].start) }
            text[row].end = max(moved(text[row].end), text[row].words.last!.start + 0.05)
        }

        var pieces = [0..<first.lowerBound]
        for (index, part) in parts.enumerated() { pieces.append(part.upperBound..<(index + 1 < parts.count ? parts[index + 1].lowerBound : .infinity)) }
        if let only {
            var voices = self
            voices.tracks = tracks.filter { only.contains($0.id) }
            voices.arrange(pieces)
            for track in voices.tracks { update(track: track.id) { $0 = track } }
            video = voices.video // who speaks is seen in it
        } else {
            // A section that begins in a pause begins after it.
            for index in sections.indices {
                if let part = parts.first(where: { $0.contains(sections[index].start) }) { sections[index].start = part.upperBound }
            }
            arrange(pieces)
        }
        lyrics = text
    }
}
