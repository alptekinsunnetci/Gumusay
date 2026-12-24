// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only
//
// How Whisper's tokens become words with times, after decoding.py, timing.py
// and transcribe.py of OpenAI's Whisper (Copyright (c) 2022 OpenAI) and
// mlx-whisper (Copyright (c) 2023 Apple Inc.), both MIT; see
// LICENSES/whisper.txt.

import Foundation

/// A word that was heard, in seconds.
public struct HeardWord: Codable, Equatable, Sendable {
    public var text: String
    public var start, end: Double
    /// From 0 to 1.
    public var sure: Double

    public init(text: String, start: Double, end: Double, sure: Double) {
        (self.text, self.start, self.end, self.sure) = (text, start, end, sure)
    }
}

/// What the tokens of Whisper mean, from its generation_config.json.
struct WhisperTokens {
    private struct File: Decodable {
        let alignment_heads: [[Int]]
        let suppress_tokens: [Int]
        let begin_suppress_tokens: [Int]
        let lang_to_id, task_to_id: [String: Int]
        let decoder_start_token_id, eos_token_id, no_timestamps_token_id, prev_sot_token_id: Int
    }

    /// The layer and the head of those that follow the words.
    let followers: [(layer: Int, head: Int)]
    let start, end, transcribe, noTimes, noSpeech: Int
    /// The one for 0 seconds; each after it is 0.02 seconds more.
    let times: Int
    let languages: [String: Int]
    let never, neverFirst: [Int]

    init(_ file: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: file)
        guard let transcribe = file.task_to_id["transcribe"], let translate = file.task_to_id["translate"], file.alignment_heads.allSatisfy({ $0.count == 2 }) else {
            throw MusicError("the model is a different one")
        }
        followers = file.alignment_heads.map { ($0[0], $0[1]) }
        (start, end, self.transcribe, noTimes) = (file.decoder_start_token_id, file.eos_token_id, transcribe, file.no_timestamps_token_id)
        (noSpeech, times) = (noTimes - 1, noTimes + 1)
        languages = Dictionary(uniqueKeysWithValues: file.lang_to_id.map { (String($0.key.dropFirst(2).dropLast(2)), $0.value) })
        // Also what is before the text and between two passages.
        never = Array(Set(file.suppress_tokens + [transcribe, translate, start, file.prev_sot_token_id, file.prev_sot_token_id - 1, noSpeech, noTimes]))
        neverFirst = file.begin_suppress_tokens
    }

    // MARK: - Writing

    /// Takes away what may not come next: times come in pairs around a line
    /// and never go back.
    func restrict(_ scores: inout [Float], after written: [Int]) {
        for token in never { scores[token] = -.infinity }
        let isTime = written.last.map { $0 >= times } ?? false
        let twoTimes = written.count < 2 || written[written.count - 2] >= times
        if isTime {
            for token in twoTimes ? times..<scores.count : 0..<end { scores[token] = -.infinity }
        }
        if let last = written.last(where: { $0 >= times }) {
            // A line is never without a length, or it would go on for ever.
            for token in times..<min(scores.count, isTime && !twoTimes ? last : last + 1) { scores[token] = -.infinity }
        }
        if written.isEmpty {
            for token in neverFirst { scores[token] = -.infinity }
            // The first line begins within a second, so that none is left out.
            for token in 0..<times { scores[token] = -.infinity }
            for token in times + 51..<scores.count { scores[token] = -.infinity }
        }
        // If a time is likelier than any one word, it is a time.
        let top = scores.max() ?? 0, best = scores[..<times].max() ?? -.infinity
        let sum = scores[times...].reduce(0) { $0 + exp($1 - top) }
        if best > -.infinity, log(sum) + top > best {
            for token in 0..<times { scores[token] = -.infinity }
        }
    }

    // MARK: - Reading

    /// A passage of what was written: the tokens of a line, and when it is.
    struct Line: Equatable {
        var start, end: Double
        var tokens: [Int]
    }

    /// The lines in what was written for a window of so many seconds, and how
    /// far one can go on after them. `closed` says that nobody sings after the
    /// last one.
    func lines(_ written: [Int], length: Double) -> (lines: [Line], next: Double, closed: Bool) {
        let isTime = written.map { $0 >= times }
        func time(_ token: Int) -> Double { Double(token - times) * 0.02 }
        let closed = isTime.count >= 2 && isTime.suffix(2) == [false, true]
        var cuts = written.indices.dropFirst().filter { isTime[$0] && isTime[$0 - 1] }
        guard !cuts.isEmpty else {
            let last = written.last { $0 >= times }
            let end = last.map(time) ?? 0
            return ([Line(start: 0, end: end > 0 ? min(end, length) : length, tokens: written.filter { $0 < self.end })], length, closed)
        }
        if closed { cuts.append(written.count) }
        var lines: [Line] = [], first = 0
        for cut in cuts {
            let piece = written[first..<cut]
            lines.append(Line(start: time(piece.first!), end: time(piece.last!), tokens: piece.filter { $0 < self.end }))
            first = cut
        }
        return (lines, closed ? length : time(written[first - 1]), closed)
    }
}

/// Finds the words in the tokens, and when each is sung.
struct WhisperWords {
    /// The bytes of each token.
    let bytes: [[UInt8]?]
    /// Languages that have no spaces between words.
    static let withoutSpaces: Set<String> = ["zh", "ja", "th", "lo", "my", "yue"]

    func text(_ tokens: [Int]) -> String { String(decoding: tokens.flatMap { bytes.indices.contains($0) ? bytes[$0] ?? [] : [] }, as: UTF8.self) }

    struct Word: Equatable {
        var text: String
        var tokens: Int
        var start = 0.0, end = 0.0, sure = 0.0
    }

    func words(_ tokens: [Int], language: String) -> [Word] {
        // Whole letters first: one can be in two tokens.
        var pieces: [Word] = [], open: [UInt8] = [], count = 0
        for token in tokens {
            open += bytes.indices.contains(token) ? bytes[token] ?? [] : []
            count += 1
            guard let text = String(validatingUTF8: open.map { CChar(bitPattern: $0) } + [0]) else { continue }
            pieces.append(Word(text: text, tokens: count))
            (open, count) = ([], 0)
        }
        if count > 0 { pieces.append(Word(text: String(decoding: open, as: UTF8.self), tokens: count)) }
        if Self.withoutSpaces.contains(language) { return pieces }
        return pieces.reduce(into: []) { words, piece in
            let bare = piece.text.trimmingCharacters(in: .whitespaces)
            if words.isEmpty || piece.text.hasPrefix(" ") || (!bare.isEmpty && bare.allSatisfy { $0.isASCII && ($0.isPunctuation || $0.isSymbol) }) {
                words.append(piece)
            } else {
                words[words.count - 1].text += piece.text
                words[words.count - 1].tokens += piece.tokens
            }
        }
    }

    /// The cheapest way through a table of rows and columns, both from the
    /// first to the last: for each row the column where it begins.
    static func path(_ cost: [Float], columns: Int) -> [Int] {
        let rows = columns > 0 ? cost.count / columns : 0
        guard rows > 0 else { return [] }
        var before = [Float](repeating: .infinity, count: columns + 1), from = [UInt8](repeating: 2, count: (rows + 1) * (columns + 1))
        before[0] = 0
        for row in 1...rows {
            var here = [Float](repeating: .infinity, count: columns + 1)
            for column in 1...columns {
                let (both, down, right) = (before[column - 1], before[column], here[column - 1])
                let (best, way): (Float, UInt8) = both < down && both < right ? (both, 0) : down < both && down < right ? (down, 1) : (right, 2)
                here[column] = cost[(row - 1) * columns + column - 1] + best
                from[row * (columns + 1) + column] = way
            }
            before = here
        }
        var begins = [Int](repeating: 0, count: rows), (row, column) = (rows, columns)
        while row > 0 {
            begins[row - 1] = max(0, column - 1)
            // In the first column there is only the way up.
            switch column == 0 ? 1 : from[row * (columns + 1) + column] {
            case 0: (row, column) = (row - 1, column - 1)
            case 1: row -= 1
            default: column -= 1
            }
        }
        return begins
    }

    /// The middle one of seven values around each, in rows that are mirrored
    /// at their ends.
    static func calmed(_ table: [Float], columns: Int) -> [Float] {
        guard columns > 3 else { return table }
        var result = table, around = [Float](repeating: 0, count: 7)
        for row in 0..<table.count / columns {
            for column in 0..<columns {
                for step in -3...3 {
                    let place = abs(column + step)
                    around[step + 3] = table[row * columns + (place < columns ? place : 2 * (columns - 1) - place)]
                }
                around.sort()
                result[row * columns + column] = around[3]
            }
        }
        return result
    }

    /// The words of some lines with their times. `begins` is for each token,
    /// and for the end after them, the frame of 0.02 seconds where it begins;
    /// `sure` is how likely each was. `spoken` is when the last word before
    /// them was over. All in seconds of the window.
    func timed(_ lines: [WhisperTokens.Line], begins: [Int], sure: [Float], language: String, spoken: Double) -> [[HeardWord]] {
        var words = words(lines.flatMap(\.tokens), language: language), token = 0
        guard !words.isEmpty, begins.count > sure.count else { return lines.map { _ in [] } }
        for index in words.indices {
            let last = token + words[index].tokens
            words[index].start = Double(begins[token]) * 0.02
            words[index].end = Double(begins[last]) * 0.02
            words[index].sure = Double(sure[token..<last].reduce(0, +)) / Double(last - token)
            token = last
        }
        let lengths = words.map { $0.end - $0.start }.filter { $0 > 0 }.sorted()
        let usual = lengths.isEmpty ? 0 : min(0.7, lengths.count % 2 == 1 ? lengths[lengths.count / 2] : (lengths[lengths.count / 2] + lengths[lengths.count / 2 - 1]) / 2)
        let longest = 2 * usual
        if !lengths.isEmpty {
            let ends: Set<String> = [".", "。", "!", "！", "?", "？"]
            for index in words.indices.dropFirst() where words[index].end - words[index].start > longest {
                if ends.contains(words[index].text) { words[index].end = words[index].start + longest } else if ends.contains(words[index - 1].text) { words[index].start = words[index].end - longest }
            }
        }
        Self.joinMarks(&words)

        var spoken = spoken, index = 0
        return lines.map { line in
            var own: [HeardWord] = [], count = 0
            while index < words.count, count < line.tokens.count {
                let word = words[index]
                if !word.text.isEmpty { own.append(HeardWord(text: word.text, start: word.start, end: word.end, sure: word.sure)) }
                count += word.tokens
                index += 1
            }
            guard !own.isEmpty else { return [] }
            // The first word after a pause must not fill it.
            if own[0].end - spoken > 4 * usual, own[0].end - own[0].start > longest || (own.count > 1 && own[1].end - own[0].start > 2 * longest) {
                if own.count > 1, own[1].end - own[1].start > longest {
                    let border = max(own[1].end / 2, own[1].end - longest)
                    (own[0].end, own[1].start) = (border, border)
                }
                own[0].start = max(0, own[0].end - longest)
            }
            if line.start < own[0].end, line.start - 0.5 > own[0].start { own[0].start = max(0, min(own[0].end - usual, line.start)) }
            let last = own.count - 1
            if line.end > own[last].start, line.end + 0.5 < own[last].end { own[last].end = max(own[last].start + usual, line.end) }
            spoken = own[last].end
            return own
        }
    }

    /// Marks belong to the word before or after them.
    private static func joinMarks(_ words: inout [Word]) {
        let opening = "\"'“¿([{-", closing = "\"'.。,，!！?？:：”)]}、"
        if words.count > 1 {
            var following = words.count - 1
            for index in (0..<words.count - 1).reversed() {
                let bare = words[index].text.trimmingCharacters(in: .whitespaces)
                if words[index].text.hasPrefix(" "), !bare.isEmpty, opening.contains(bare) {
                    words[following].text = words[index].text + words[following].text
                    words[following].tokens += words[index].tokens
                    (words[index].text, words[index].tokens) = ("", 0)
                } else {
                    following = index
                }
            }
            var before = 0
            for index in 1..<words.count {
                if !words[before].text.isEmpty, !words[before].text.hasSuffix(" "), !words[index].text.isEmpty, closing.contains(words[index].text) {
                    words[before].text += words[index].text
                    words[before].tokens += words[index].tokens
                    (words[index].text, words[index].tokens) = ("", 0)
                } else if !words[index].text.isEmpty {
                    before = index
                }
            }
        }
    }
}
