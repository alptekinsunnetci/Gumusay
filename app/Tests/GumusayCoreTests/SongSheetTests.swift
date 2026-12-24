// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SongSheetTests: XCTestCase {
    /// An intro, a verse of two lines, a pause and a chorus.
    private func song() -> Project {
        var song = Project()
        song.addTrack(name: "Vokal", file: song.addFile("/a.wav", length: 40))
        func line(_ text: String, _ start: Double) -> [HeardLyrics.Word] {
            text.split(separator: " ").enumerated().map { .init(text: " " + $1, start: start + Double($0) / 2, end: start + Double($0) / 2 + 0.4) }
        }
        song.setLyrics(HeardLyrics(language: "tr", lines: [
            line("uzun ince bir yoldayım", 8), line("gidiyorum gündüz gece", 12), line("dünyaya geldiğim anda", 24),
        ]), in: 0..<40)
        for (name, time) in [("Am", 0), ("F", 4), ("Am", 8), ("G", 8.9), ("C", 12.6), ("E", 14), ("Am", 16), ("Dm", 20), ("Am", 23.8)] { song.setChord(Chord(name)!, at: time) }
        song.addSection("Açılış", at: 0)
        song.addSection("Kıta", at: 8)
        song.addSection("Nakarat", at: 24)
        return song
    }

    func testRows() {
        let sheet = SongSheet(song())
        XCTAssertEqual(sheet.rows, [
            .section("Açılış"), .line([.init(chord: "Am", words: []), .init(chord: "F", words: [])]),
            .section("Kıta"),
            .line([.init(chord: "Am", words: ["uzun", "ince"]), .init(chord: "G", words: ["bir", "yoldayım"])]),
            .line([.init(chord: "G", words: ["gidiyorum"]), .init(chord: "C", words: ["gündüz", "gece"])]),
            .line([.init(chord: "E", words: []), .init(chord: "Am", words: []), .init(chord: "Dm", words: [])]),
            .section("Nakarat"),
            .line([.init(chord: "Am", words: ["dünyaya", "geldiğim", "anda"])]),
        ])
    }

    func testCapo() {
        var song = Project()
        song.addTrack(name: "Gitar", file: song.addFile("/a.wav", length: 16))
        for (name, time) in [("Bb", 0.0), ("Gm", 4), ("Eb", 8), ("F", 12)] { song.setChord(Chord(name)!, at: time) }
        XCTAssertEqual(SongSheet.easiestCapo(for: song), 3)
        song.key = Key(note: 10, minor: false)
        let sheet = SongSheet(song, capo: 3)
        XCTAssertEqual(sheet.key?.symbol, "G")
        XCTAssertEqual(sheet.rows, [.line(["G", "Em", "C", "D"].map { .init(chord: $0, words: []) })])
        XCTAssertEqual(SongSheet.easiestCapo(for: self.song()), 0)
        XCTAssertEqual(SongSheet.easiestCapo(for: Project()), 0)
    }

    func testTexts() {
        let sheet = SongSheet(song())
        XCTAssertEqual(sheet.chordPro(title: "Yol"), """
        {title: Yol}

        {comment: Açılış}
        [Am] [F]

        {comment: Kıta}
        [Am]uzun ince [G]bir yoldayım
        [G]gidiyorum [C]gündüz gece
        [E] [Am] [Dm]

        {comment: Nakarat}
        [Am]dünyaya geldiğim anda

        """)
        XCTAssertEqual(sheet.plain(title: "Yol").split(separator: "\n", omittingEmptySubsequences: false).dropFirst(4).prefix(5), [
            "", "[Kıta]", "Am        G", "uzun ince bir yoldayım", "G         C",
        ])
        // Two long chords over one short word.
        var narrow = Project()
        narrow.addTrack(name: "Vokal", file: narrow.addFile("/a.wav", length: 8))
        narrow.setLyrics(HeardLyrics(language: "en", lines: [[.init(text: " a", start: 1, end: 1.4), .init(text: " b", start: 2, end: 2.4)]]), in: 0..<8)
        narrow.setChord(Chord("F#maj7")!, at: 1)
        narrow.setChord(Chord("C#m7")!, at: 2)
        XCTAssertEqual(SongSheet(narrow).plain(title: ""), "F#maj7 C#m7\na      b\n")
    }

    func testPages() {
        let sheet = SongSheet(song())
        func pages(_ height: Double, width: Double = 200) -> [[SongSheet.Placed]] {
            sheet.pages(title: "Yol", note: "", page: (width, height), margin: 20, size: 10) { text, _ in Double(text.count) * 6 }
        }
        let one = pages(1000)
        XCTAssertEqual(one.count, 1)
        // A chord is above its word.
        let word = one[0].first { $0.text == "bir" }!, chord = one[0].last { $0.text == "G" && $0.y < word.y }!
        XCTAssertEqual(word.x, chord.x)
        XCTAssertEqual(word.y - chord.y, 11.5, accuracy: 1e-9)
        for size in [90.0, 120, 200] {
            let many = pages(size)
            XCTAssertGreaterThan(many.count, 1)
            XCTAssertEqual(many.flatMap { $0 }.map(\.text), one[0].map(\.text))
            for page in many {
                XCTAssertFalse(page.isEmpty)
                XCTAssertTrue(page.allSatisfy { $0.y > 20 && $0.y <= size - 20 }, "\(size)")
                if case .section = page.last!.style { XCTFail("a name alone at the end") }
            }
        }
        // What is too long goes on in the next line.
        let narrow = pages(1000, width: 130)[0]
        XCTAssertTrue(narrow.allSatisfy { $0.x + Double($0.text.count) * 6 <= 110 })
        XCTAssertGreaterThan(narrow.first { $0.text == "yoldayım" }!.y, narrow.first { $0.text == "uzun" }!.y)
    }
}
