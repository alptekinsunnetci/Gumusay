// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The words that the AI service heard in a recording, in lines.
public struct HeardLyrics: Decodable, Equatable, Sendable {
    public struct Word: Decodable, Equatable, Sendable {
        public let text: String
        public let start, end: Double

        public init(text: String, start: Double, end: Double) { (self.text, self.start, self.end) = (text, start, end) }
    }

    /// A code such as "tr".
    public let language: String
    public let lines: [[Word]]

    public init(language: String, lines: [[Word]]) { (self.language, self.lines) = (language, lines) }

    /// Without what the model writes where nobody sings: it learned from films
    /// and videos, which thank for watching there and say who wrote the
    /// subtitles. And its words begin about a tenth of a second too early.
    public var corrected: HeardLyrics {
        let kept = lines.indices.filter { index in
            guard let first = lines[index].first, let last = lines[index].last else { return false }
            let text = Self.plain(lines[index].map(\.text).joined())
            if text.isEmpty || Self.credits.contains(where: text.contains) { return false }
            guard Self.thanks.contains(text) else { return true }
            // Somebody may sing it, but not far away from everything else.
            let before = first.start - (index > 0 ? lines[index - 1].last?.end ?? 0 : 0)
            let after = index + 1 < lines.count ? (lines[index + 1].first?.start ?? .infinity) - last.end : .infinity
            return max(before, after) < Self.alone
        }
        return HeardLyrics(language: language, lines: kept.map { lines[$0].map { Word(text: $0.text, start: $0.start + Self.early, end: $0.end + Self.early) } })
    }

    static let early = 0.1
    private static let alone = 3.0
    private static let credits = [
        "altyazı", "untertitel", "sous titr", "subtitles by", "subtítulos", "sottotitoli", "legendas", "amara org", "thanks for watching", "thank you for watching",
        "izlediğiniz için teşekkür", "abone ol", "suscríbete al canal", "please subscribe", "merci d avoir regardé",
    ]
    private static let thanks: Set<String> = [
        "thank you", "thank you very much", "thanks", "you", "bye", "music", "teşekkürler", "teşekkür ederim", "müzik", "gracias", "música", "merci", "musique", "danke",
        "vielen dank", "musik", "grazie", "musica", "obrigado", "obrigada",
    ]

    private static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter }.joined(separator: " ")
    }
}

extension Project {
    /// A line of what is sung, with the time of every word.
    public struct LyricLine: Codable, Equatable, Identifiable, Sendable {
        public struct Word: Codable, Equatable, Sendable {
            public let text: String
            /// In seconds of the song.
            public internal(set) var start: Double

            public init(text: String, start: Double) { (self.text, self.start) = (text, start) }
        }

        public let id: UUID
        /// At least one, in the order in which they are sung.
        public internal(set) var words: [Word]
        /// When the last word is over.
        public internal(set) var end: Double

        init(id: UUID = UUID(), words: [Word], end: Double) { (self.id, self.words, self.end) = (id, words, end) }

        public var start: Double { words[0].start }
        public var text: String { words.map(\.text).joined(separator: " ") }

        /// How many of its words have begun.
        public func sung(at time: Double) -> Int { words.count { $0.start <= time + 0.000_1 } }
    }

    /// The line that is sung at a time, or the last one before it.
    public func lyricLine(at time: Double) -> LyricLine? { lyrics.last { $0.start <= time + 0.000_1 } }

    /// All of it, a line below the other; an empty line where the singer
    /// pauses for longer.
    public var lyricText: String {
        var text = "", before: Double?
        for line in lyrics {
            if let before { text += line.start - before > Self.versePause ? "\n\n" : "\n" }
            text += line.text
            before = line.end
        }
        return text
    }

    static let versePause = 4.0

    /// The tracks that have only a voice, as their names say; no backing
    /// vocals, unless there is nothing else.
    public var vocalTracks: [UUID] {
        let sung = tracks.filter { $0.clips.contains { !$0.hasNotes } }.map { ($0.id, MixBalance.namedRole(of: $0)) }
        let first = sung.filter { $0.1 == .vocals }
        return (first.isEmpty ? sung.filter { $0.1 == .backing } : first).map(\.0)
    }

    // MARK: - Changing them

    /// What was heard in a part of the song takes the place of what was there.
    /// The times of `heard` are those of the song.
    public mutating func setLyrics(_ heard: HeardLyrics, in part: Range<Double>) {
        let new = heard.lines.flatMap(Self.short).compactMap { line -> LyricLine? in
            let words = line.map { LyricLine.Word(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), start: $0.start) }
                .filter { !$0.text.isEmpty && part.contains($0.start) }
            guard let last = line.last, !words.isEmpty else { return nil }
            return LyricLine(words: words, end: max(last.end, words.last!.start + 0.1))
        }
        lyrics = (lyrics.filter { !part.contains($0.start) } + new).sorted { $0.start < $1.start }
    }

    /// Cuts a line that is too long to sing in one breath, where there is a
    /// pause, a mark or a capital letter, and best in the middle.
    private static func short(_ line: [HeardLyrics.Word]) -> [[HeardLyrics.Word]] {
        let pauses = line.indices.dropFirst().map { line[$0].start - line[$0 - 1].end }
        guard line.count > 9 || (pauses.max() ?? 0) > versePause / 2, line.count > 1 else { return [line] }
        func worth(_ place: Int) -> Double {
            let before = line[place - 1].text.trimmingCharacters(in: .whitespaces), after = line[place].text.trimmingCharacters(in: .whitespaces)
            let mark = before.last.map { ".!?…".contains($0) ? 1.5 : ",;:".contains($0) ? 1 : 0 } ?? 0
            let capital = after.first?.isUppercase == true && after.count > 2 ? 0.5 : 0
            let side = Double(min(place, line.count - place)) / Double(line.count)
            // One word alone is no line, unless there is a real pause.
            return 2 * pauses[place - 1] + mark + capital + 2 * side - (min(place, line.count - place) == 1 ? 1 : 0)
        }
        let best = line.indices.dropFirst().max { worth($0) < worth($1) }!
        return short(Array(line[..<best])) + short(Array(line[best...]))
    }

    /// Another text for the whole song, as someone typed it. Words that stay
    /// keep their times, and so do those that only look a little different;
    /// what is new is sung between its neighbours.
    public mutating func setLyrics(text: String) {
        let typed = text.split(whereSeparator: \.isNewline).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }
        let old = lyrics.flatMap(\.words), ends = lyrics.map { ($0.words.count, $0.end) }
        let all = typed.flatMap { $0 }
        guard !all.isEmpty else { return lyrics = [] }
        var times = [Double?](repeating: nil, count: all.count)
        for (new, known) in WordMatch.pairs(all, old.map(\.text)) { times[new] = old[known].start }
        // The ends of the old words, for the lines that they close now.
        var over: [Double: Double] = [:], index = 0
        for (count, end) in ends {
            index += count
            over[old[index - 1].start] = end
        }
        let starts = Self.filled(times, end: max(length, old.last.map { $0.start + 1 } ?? 0))
        var lines: [LyricLine] = [], first = 0
        for words in typed {
            let own = zip(words, starts[first...]).map { LyricLine.Word(text: $0, start: $1) }, last = own.last!.start
            first += words.count
            let next = first < starts.count ? starts[first] : .infinity
            // The same line keeps its id, so that nothing jumps in a list.
            let same = lyrics.first { line in line.start == own[0].start && !lines.contains { $0.id == line.id } }
            lines.append(LyricLine(id: same?.id ?? UUID(), words: own, end: min(next, over[last] ?? last + 1)))
        }
        lyrics = lines
    }

    /// Lets a line begin at another time, with all its words, but not beyond
    /// its neighbours.
    public mutating func moveLyrics(_ id: UUID, to time: Double) {
        guard let index = lyrics.firstIndex(where: { $0.id == id }) else { return }
        let line = lyrics[index]
        let first = index > 0 ? lyrics[index - 1].start + 0.05 : 0
        let last = index + 1 < lyrics.count ? lyrics[index + 1].start - 0.05 : .infinity
        let shift = max(first, min(time, last)) - line.start
        for word in line.words.indices { lyrics[index].words[word].start += shift }
        lyrics[index].end += shift
    }

    public mutating func removeLyrics(_ id: UUID? = nil) { lyrics.removeAll { id == nil || $0.id == id } }

    /// Numbers for the gaps, evenly between those that there are.
    private static func filled(_ times: [Double?], end: Double) -> [Double] {
        var result: [Double] = [], index = 0
        while index < times.count {
            if let time = times[index] {
                result.append(max(time, result.last ?? 0))
                index += 1
                continue
            }
            let next = times[index...].firstIndex { $0 != nil } ?? times.count, count = next - index
            let before = result.last, after = next < times.count ? times[next]! : nil
            switch (before, after) {
            case (let before?, let after?):
                let step = max(0, after - before) / Double(count + 1)
                result += (1...count).map { before + Double($0) * min(step, 0.6) }
            case (let before?, nil): result += (1...count).map { before + 0.4 * Double($0) }
            // A quarter of a second for each word before the first one.
            case (nil, let after?): result += (0..<count).map { max(0, after - 0.25 * Double(count - $0)) }
            // Nothing is known: a few words a second through the song.
            case (nil, nil): result += (0..<count).map { max(Double(count), end) * Double($0) / Double(count) }
            }
            index = next
        }
        return result
    }

    // MARK: - When the song changes

    mutating func mapLyrics(_ moved: (Double) -> Double) {
        for line in lyrics.indices {
            for word in lyrics[line].words.indices { lyrics[line].words[word].start = moved(lyrics[line].words[word].start) }
            lyrics[line].end = moved(lyrics[line].end)
        }
    }

    /// In the pieces that a song is put together from.
    mutating func arrangeLyrics(_ places: [(part: Range<Double>, shift: Double)]) {
        var known: Set<UUID> = []
        lyrics = places.flatMap { part, shift in
            lyrics.compactMap { line -> LyricLine? in
                let words = line.words.filter { part.contains($0.start) }
                guard !words.isEmpty else { return nil }
                return LyricLine(id: known.insert(line.id).inserted ? line.id : UUID(), words: words.map { .init(text: $0.text, start: $0.start + shift) },
                                 end: min(line.end, part.upperBound) + shift)
            }
        }
    }
}

/// Which words of two texts are the same.
enum WordMatch {
    /// Without accents, capitals and what is no letter.
    static func plain(_ word: String) -> [Character] {
        Array(word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).replacingOccurrences(of: "ı", with: "i").filter { $0.isLetter || $0.isNumber })
    }

    /// From 0 for the same word to 1 for quite another one.
    static func distance(_ a: [Character], _ b: [Character]) -> Double {
        if a == b { return 0 }
        guard !a.isEmpty, !b.isEmpty else { return 1 }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count {
                let new = min(row[j] + 1, row[j - 1] + 1, corner + (a[i - 1] == b[j - 1] ? 0 : 1))
                (corner, row[j]) = (row[j], new)
            }
        }
        return Double(row[b.count]) / Double(max(a.count, b.count))
    }

    /// The places of words that belong together, both in rising order.
    static func pairs(_ new: [String], _ old: [String]) -> [(Int, Int)] {
        let a = new.map(plain), b = old.map(plain)
        // What is the same at the beginning and the end needs no table.
        let head = zip(a, b).prefix { $0 == $1 }.count
        let tail = zip(a[head...].reversed(), b[head...].reversed()).prefix { $0 == $1 }.count
        let (rows, columns) = (a.count - head - tail, b.count - head - tail)
        var pairs = (0..<head).map { ($0, $0) }
        if rows > 0, columns > 0 {
            // Leaving out a word costs less than taking a wrong one for it.
            let skip = 0.45
            var cost = [[Double]](repeating: [Double](repeating: 0, count: columns + 1), count: rows + 1)
            for i in 0...rows { cost[i][0] = Double(i) * skip }
            for j in 0...columns { cost[0][j] = Double(j) * skip }
            for i in 1...rows {
                for j in 1...columns {
                    cost[i][j] = min(cost[i - 1][j] + skip, cost[i][j - 1] + skip, cost[i - 1][j - 1] + distance(a[head + i - 1], b[head + j - 1]))
                }
            }
            var middle: [(Int, Int)] = [], (i, j) = (rows, columns)
            while i > 0, j > 0 {
                if cost[i][j] == cost[i - 1][j] + skip { i -= 1 } else if cost[i][j] == cost[i][j - 1] + skip { j -= 1 } else {
                    (i, j) = (i - 1, j - 1)
                    middle.append((head + i, head + j))
                }
            }
            pairs += middle.reversed()
        }
        return pairs + (0..<tail).map { (a.count - tail + $0, b.count - tail + $0) }
    }
}

/// The files that lyrics are exchanged in.
public enum LyricsFile: String, CaseIterable, Sendable {
    /// With times for each line, for music players, and for each word, for
    /// those that can show them.
    case lrc
    /// Subtitles for a video.
    case srt
    case txt

    public func text(of project: Project, title: String) -> String {
        switch self {
        case .txt: return project.lyricText + "\n"
        case .lrc:
            var lines = title.isEmpty ? [] : ["[ti:\(title)]"]
            for (index, line) in project.lyrics.enumerated() {
                lines.append("[\(Self.minutes(line.start))]" + line.words.enumerated().map { ($0 == 0 ? "" : " <\(Self.minutes($1.start))>") + $1.text }.joined())
                // An empty line ends one that would stand through a pause.
                let next = index + 1 < project.lyrics.count ? project.lyrics[index + 1].start : .infinity
                if next - line.end > Project.versePause { lines.append("[\(Self.minutes(line.end))]") }
            }
            return lines.joined(separator: "\n") + "\n"
        case .srt:
            return project.lyrics.enumerated().map { "\($0 + 1)\n\(Self.hours($1.start)) --> \(Self.hours(max($1.end, $1.start + 0.5)))\n\($1.text)\n" }.joined(separator: "\n")
        }
    }

    private static func minutes(_ time: Double) -> String {
        let hundredths = Int((max(0, time) * 100).rounded())
        return String(format: "%02ld:%02ld.%02ld", hundredths / 6000, hundredths / 100 % 60, hundredths % 100)
    }

    private static func hours(_ time: Double) -> String {
        let all = Int((max(0, time) * 1000).rounded())
        return String(format: "%02ld:%02ld:%02ld,%03ld", all / 3_600_000, all / 60000 % 60, all / 1000 % 60, all % 1000)
    }
}
