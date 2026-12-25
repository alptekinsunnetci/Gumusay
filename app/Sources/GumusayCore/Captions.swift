// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The words of a talk as subtitles: a few at a time, so that they can be read
/// at a glance.
public struct Captions: Equatable, Sendable {
    public struct Caption: Equatable, Sendable {
        public let words: [String]
        /// When each of them begins.
        public let starts: [Double]
        /// When it can be seen.
        public let from: Double
        public internal(set) var to: Double

        public var text: String { words.joined(separator: " ") }
    }

    /// In order, and never two at once.
    public private(set) var all: [Caption] = []

    /// So long a caption stays after its last word, if no other one comes.
    private static let rest = 0.8

    /// `letters`: about how many there may be in one.
    public init(_ project: Project, letters: Int) {
        for line in project.lyrics {
            let parts = Self.parts(line.words, letters: max(1, letters))
            for (index, words) in parts.enumerated() {
                let end = index + 1 < parts.count ? parts[index + 1][0].start : line.end + Self.rest
                if let last = all.last, last.to > words[0].start { all[all.count - 1].to = words[0].start }
                all.append(Caption(words: words.map(\.text), starts: words.map(\.start), from: words[0].start, to: max(end, words[0].start + 0.1)))
            }
        }
    }

    /// As equal as possible, and rather after a mark or a pause.
    private static func parts(_ words: [Project.LyricLine.Word], letters: Int) -> [[Project.LyricLine.Word]] {
        let whole = words.reduce(-1) { $0 + $1.text.count + 1 }
        guard whole > letters, words.count > 1 else { return [words] }
        var before = 0
        var best = (cost: Double.infinity, place: 1)
        for place in 1..<words.count {
            before += words[place - 1].text.count + 1
            let last = words[place - 1].text.last ?? " ", pause = words[place].start - words[place - 1].start
            var cost = abs(Double(before) / Double(whole) - 0.5) * 2
            if ".!?…".contains(last) { cost -= 0.5 } else if ",;:".contains(last) { cost -= 0.35 }
            cost -= min(0.4, max(0, pause - 0.6) * 0.4)
            if cost < best.cost { best = (cost, place) }
        }
        return parts(Array(words[..<best.place]), letters: letters) + parts(Array(words[best.place...]), letters: letters)
    }

    /// The caption at a time, and which of its words is spoken.
    public func shown(at time: Double) -> (caption: Int, word: Int)? {
        guard let index = all.lastIndex(where: { $0.from <= time }), time < all[index].to else { return nil }
        return (index, max(0, (all[index].starts.lastIndex { $0 <= time + 0.02 }) ?? 0))
    }
}
