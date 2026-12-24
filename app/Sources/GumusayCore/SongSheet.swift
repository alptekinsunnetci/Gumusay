// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A song as a musician puts it on a music stand: the words with the chords
/// above them, and the names of the sections.
public struct SongSheet: Equatable, Sendable {
    /// A chord and the words from it to the next one.
    public struct Piece: Equatable, Sendable {
        public let chord: String?
        public internal(set) var words: [String]
    }

    public enum Row: Equatable, Sendable {
        case section(String), line([Piece]), pause
    }

    public let rows: [Row]
    /// The key and the chords are those that the hands play above it.
    public let capo: Int
    public let key: Key?

    /// How much earlier than its word a chord may begin, and how much later.
    private static let early = 0.4, late = 0.2
    private static let chordsPerRow = 8

    public init(_ project: Project, capo: Int = 0) {
        self.capo = capo
        let key = project.key.map { Key(note: ($0.note - capo + 12) % 12, minor: $0.minor) }
        self.key = key
        func name(_ span: Project.ChordSpan) -> String { span.chord.transposed(by: -capo).name(in: key) }

        // Each chord belongs to a line, or to the time between two of them.
        let lines = project.lyrics
        var sung = [[Project.ChordSpan]](repeating: [], count: lines.count), between: [Project.ChordSpan] = []
        for span in project.chordSpans {
            if let row = lines.lastIndex(where: { $0.start - Self.early <= span.start }) {
                let next = row + 1 < lines.count ? lines[row + 1].start : .infinity
                // Where nobody sings for long, the chords get rows of their own.
                if span.start < lines[row].end || next - lines[row].end < Project.versePause {
                    sung[row].append(span)
                    continue
                }
            }
            between.append(span)
        }

        var parts: [(time: Double, rank: Int, row: Row)] = project.sections.map { (time: $0.start - Self.early, rank: 0, row: Row.section($0.name)) }
        func group(_ span: Project.ChordSpan) -> [Int] {
            [lines.lastIndex { $0.start <= span.start } ?? -1, project.sections.lastIndex { $0.start - Self.early <= span.start } ?? -1]
        }
        var row: [Project.ChordSpan] = []
        func finish() {
            guard let first = row.first else { return }
            parts.append((time: first.start, rank: 1, row: .line(row.map { Piece(chord: name($0), words: []) })))
            row = []
        }
        for span in between {
            if let last = row.last, group(last) != group(span) || row.count == Self.chordsPerRow { finish() }
            row.append(span)
        }
        finish()

        var before: Double?
        for (line, chords) in zip(lines, sung) {
            var pieces = [Piece(chord: nil, words: [])], word = 0
            // One that goes on is written again, so that each line can be
            // played from its beginning.
            if chords.first.map({ $0.start > line.words[0].start + Self.late }) ?? true,
               let held = project.chordSpans.last(where: { $0.start <= line.start && $0.end > line.start + Self.early }) {
                pieces = [Piece(chord: name(held), words: [])]
            }
            for chord in chords {
                let place = max(0, (line.words.lastIndex { $0.start <= chord.start + Self.late } ?? 0))
                let end = chord.start >= line.end ? line.words.count : max(word, place)
                pieces[pieces.count - 1].words += line.words[word..<end].map(\.text)
                word = end
                pieces.append(Piece(chord: name(chord), words: []))
            }
            pieces[pieces.count - 1].words += line.words[word...].map(\.text)
            pieces.removeAll { $0.chord == nil && $0.words.isEmpty }
            if let before, line.start - before > Project.versePause { parts.append((time: line.start - Self.early, rank: -1, row: .pause)) }
            before = line.end
            parts.append((time: line.start, rank: 1, row: .line(pieces)))
        }

        let sorted = parts.enumerated().sorted { ($0.element.time, $0.element.rank, $0.offset) < ($1.element.time, $1.element.rank, $1.offset) }.map(\.element.row)
        // A section makes room itself, and nothing begins or ends with a pause.
        rows = sorted.enumerated().filter { index, row in
            guard row == .pause else { return true }
            guard index > 0, index + 1 < sorted.count else { return false }
            if case .section = sorted[index - 1] { return false }
            if case .section = sorted[index + 1] { return false }
            return sorted[index - 1] != .pause
        }.map(\.element)
    }

    // MARK: - With a capo

    /// Those that every beginner on the guitar can play.
    private static let easy: Set<String> = [
        "C", "D", "E", "G", "A", "Am", "Dm", "Em", "C7", "D7", "E7", "G7", "A7", "B7", "Am7", "Dm7", "Em7", "Cmaj7", "Fmaj7", "Gmaj7", "Dmaj7", "Amaj7",
        "Asus4", "Dsus4", "Esus4", "Gsus4", "Asus2", "Dsus2", "Csus2",
    ]

    /// Where a capo makes the chords easiest for a guitar; 0 for none.
    public static func easiestCapo(for project: Project) -> Int {
        let spans = project.chordSpans
        func effort(_ capo: Int) -> Double {
            let hard = spans.reduce(0) { sum, span in
                let name = span.chord.transposed(by: -capo).name()
                return sum + (span.end - span.start) * (easy.contains(name) ? 0 : name == "F" ? 0.6 : 1)
            }
            // High up a guitar sounds thin.
            return hard + 0.02 * Double(capo) * spans.reduce(0) { $0 + $1.end - $1.start }
        }
        return (0...7).min { effort($0) < effort($1) }!
    }

    // MARK: - As text

    /// The format that apps for musicians read.
    public func chordPro(title: String) -> String {
        var text = title.isEmpty ? "" : "{title: \(title)}\n"
        if let key { text += "{key: \(key.symbol)}\n" }
        if capo > 0 { text += "{capo: \(capo)}\n" }
        for row in rows {
            switch row {
            case .section(let name): text += "\n{comment: \(name)}\n"
            case .pause: text += "\n"
            case .line(let pieces):
                text += pieces.map { piece in
                    let chord = piece.chord.map { "[\($0)]" } ?? ""
                    return chord + (piece.words.isEmpty ? "" : piece.words.joined(separator: " "))
                }.joined(separator: " ") + "\n"
            }
        }
        return text
    }

    /// The chords in a line above the words, for letters of one width.
    public func plain(title: String) -> String {
        var text = title.isEmpty ? "" : title + "\n"
        if capo > 0 { text += L("Kapo: %ld. perde", capo) + "\n" }
        for row in rows {
            switch row {
            case .section(let name): text += "\n[\(name)]\n"
            case .pause: text += "\n"
            case .line(let pieces):
                var (above, below) = ("", "")
                for piece in pieces {
                    if let chord = piece.chord {
                        // Never into the one before.
                        let place = max(below.count, above.isEmpty ? 0 : above.count + 1)
                        below += String(repeating: " ", count: place - below.count)
                        above += String(repeating: " ", count: place - above.count) + chord
                    }
                    if !piece.words.isEmpty { below += piece.words.joined(separator: " ") + " " }
                }
                for line in [above, below] where !line.allSatisfy(\.isWhitespace) {
                    text += line.replacingOccurrences(of: " +$", with: "", options: .regularExpression) + "\n"
                }
            }
        }
        return text
    }

    // MARK: - On paper

    public enum Style: Sendable { case title, note, section, chord, word }

    /// A text on a page; the y of its base line grows downwards.
    public struct Placed: Equatable, Sendable {
        public let text: String
        public let style: Style
        public let x, y: Double
    }

    /// The pages, each as wide and high as `page`. `size` is that of the
    /// words, and `width` says how wide a text is.
    public func pages(title: String, note: String, page: (width: Double, height: Double), margin: Double, size: Double, width: (String, Style) -> Double) -> [[Placed]] {
        var pages: [[Placed]] = [[]], y = margin
        let right = page.width - margin, bottom = page.height - margin
        func put(_ text: String, _ style: Style, _ x: Double, _ y: Double) { pages[pages.count - 1].append(Placed(text: text, style: style, x: x, y: y)) }
        func room(_ height: Double) {
            if y + height > bottom, !pages[pages.count - 1].isEmpty {
                pages.append([])
                y = margin
            }
        }
        if !title.isEmpty {
            y += 1.7 * size
            put(title, .title, margin, y)
        }
        if !note.isEmpty {
            y += 1.4 * size
            put(note, .note, margin, y)
        }
        if y > margin { y += 0.8 * size }
        let space = width("n", .word) / 2, apart = width("n", .chord)

        for row in rows {
            switch row {
            case .pause: y += 0.9 * size
            case .section(let name):
                y += 0.9 * size
                // Not alone at the end of a page.
                room(5 * size)
                y += 1.3 * size
                put(name, .section, margin, y)
                y += 0.2 * size
            case .line(let pieces):
                // One word after the other, each with the chord above it.
                var cells: [(chord: String?, word: String)] = []
                for piece in pieces {
                    if piece.words.isEmpty { cells.append((piece.chord, "")) }
                    for (index, word) in piece.words.enumerated() { cells.append((index == 0 ? piece.chord : nil, word)) }
                }
                let hasChords = cells.contains { $0.chord != nil }, hasWords = cells.contains { !$0.word.isEmpty }
                let height = (hasChords ? 1.2 * size : 0) + (hasWords ? 1.35 * size : 0.2 * size)
                room(height)
                var x = margin, free = margin
                for cell in cells {
                    // A chord does not touch the one before it.
                    if cell.chord != nil { x = max(x, free) }
                    let needed = max(width(cell.word, .word), cell.chord.map { width($0, .chord) } ?? 0)
                    if x + needed > right, x > margin {
                        y += height
                        room(height)
                        (x, free) = (margin + 1.5 * size, 0)
                    }
                    if let chord = cell.chord {
                        put(chord, .chord, x, y + 1.05 * size)
                        free = x + width(chord, .chord) + apart
                    }
                    if !cell.word.isEmpty {
                        put(cell.word, .word, x, y + (hasChords ? 1.2 * size : 0) + size)
                        x += width(cell.word, .word) + 2 * space
                    } else {
                        x = free + (hasWords ? 0 : 1.5 * size)
                    }
                }
                y += height
            }
        }
        return pages
    }
}
