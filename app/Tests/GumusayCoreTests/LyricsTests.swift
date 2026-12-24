// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class LyricsTests: XCTestCase {
    /// Two lines of three words, half a second each, at 2 and at 8 seconds.
    private func song() -> Project {
        var song = Project()
        song.addTrack(name: "Vokal", file: song.addFile("/a.wav", length: 16))
        song.setLyrics(HeardLyrics(language: "tr", lines: [line(" Uzun ince bir", 2), line(" yoldayım gidiyorum gündüz", 8)]), in: 0..<16)
        return song
    }

    private func line(_ text: String, _ start: Double) -> [HeardLyrics.Word] {
        text.split(separator: " ").enumerated().map { .init(text: " " + $1, start: start + Double($0) / 2, end: start + Double($0) / 2 + 0.4) }
    }

    private func times(_ song: Project) -> [[Double]] { song.lyrics.map { $0.words.map { ($0.start * 100).rounded() / 100 } } }

    func testHeard() throws {
        var song = song()
        XCTAssertEqual(song.lyrics.map(\.text), ["Uzun ince bir", "yoldayım gidiyorum gündüz"])
        XCTAssertEqual(song.lyrics[0].end, 3.4, accuracy: 1e-9)
        XCTAssertEqual(song.lyricText, "Uzun ince bir\n\nyoldayım gidiyorum gündüz", "a pause between them")
        XCTAssertEqual([song.lyricLine(at: 1.9)?.text, song.lyricLine(at: 5)?.text, song.lyricLine(at: 8)?.text], [nil, "Uzun ince bir", "yoldayım gidiyorum gündüz"])
        XCTAssertEqual([1, 2, 2.6, 5].map { song.lyrics[0].sung(at: $0) }, [0, 1, 2, 3])
        // Only in a part of the song.
        song.setLyrics(HeardLyrics(language: "tr", lines: [line("gece", 9), line("sonra", 12)]), in: 7..<10)
        XCTAssertEqual(song.lyrics.map(\.text), ["Uzun ince bir", "gece"])
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(song)), song)
        let heard = try JSONDecoder().decode(HeardLyrics.self, from: Data(#"{"language":"en","lines":[[{"text":" Hey","start":1,"end":1.5}]]}"#.utf8))
        XCTAssertEqual(heard.lines[0][0], .init(text: " Hey", start: 1, end: 1.5))
    }

    func testLongLines() {
        var song = song()
        func heard(_ text: String, _ start: Double) -> [String] {
            song.setLyrics(HeardLyrics(language: "en", lines: [line(text, start)]), in: 0..<100)
            return song.lyrics.map(\.text)
        }
        XCTAssertEqual(heard("one two three four five six seven eight nine", 0), ["one two three four five six seven eight nine"])
        XCTAssertEqual(heard("we are going home, there is nothing left to say here", 0), ["we are going home,", "there is nothing left to say here"])
        XCTAssertEqual(heard("a b c d e f g h i j k l m n o p q r s t", 0), ["a b c d e", "f g h i j", "k l m n o", "p q r s t"])
        // A long pause in it.
        song.setLyrics(HeardLyrics(language: "en", lines: [line("never", 0) + line("ever again", 5)]), in: 0..<100)
        XCTAssertEqual(song.lyrics.map(\.text), ["never", "ever again"])
        XCTAssertEqual(song.lyrics[0].end, 0.4, accuracy: 1e-9)
    }

    func testVocalTracks() {
        var song = Project()
        let file = song.addFile("/a.wav", length: 4)
        for name in ["Gitar", "Vokal", "Geri Vokal", "Vocals 2"] { song.addTrack(name: name, file: file) }
        func shown() -> [String] { song.vocalTracks.compactMap { id in song.tracks.first { $0.id == id }?.name } }
        XCTAssertEqual(shown(), ["Vokal", "Vocals 2"])
        let dry = song.dry(Set(song.vocalTracks))
        XCTAssertEqual(dry.tracks.map(\.mute), [true, false, true, false])
        song.tracks.removeAll { $0.name.contains("2") || $0.name == "Vokal" }
        XCTAssertEqual(shown(), ["Geri Vokal"])
        song.tracks.removeLast()
        XCTAssertEqual(shown(), [])
    }

    func testTyping() {
        var song = song()
        let ids = song.lyrics.map(\.id)
        // Another spelling keeps its time, and so does what stays.
        song.setLyrics(text: "Uzun, ince bir yoldayım\nGidiyorum gündüz gece\n")
        XCTAssertEqual(song.lyrics.map(\.text), ["Uzun, ince bir yoldayım", "Gidiyorum gündüz gece"])
        XCTAssertEqual(times(song), [[2, 2.5, 3, 8], [8.5, 9, 9.4]])
        XCTAssertEqual(song.lyrics[0].id, ids[0])
        XCTAssertEqual(song.lyrics[0].end, 8.5, "until the next line")
        // A word between two others.
        song.setLyrics(text: "Uzun ve ince bir yoldayım")
        XCTAssertEqual(times(song), [[2, 2.25, 2.5, 3, 8]])
        song.setLyrics(text: "Yine uzun ince")
        XCTAssertEqual(times(song), [[1.75, 2, 2.5]])
        song.setLyrics(text: " \n ")
        XCTAssertEqual(song.lyrics, [])
        // Without anything that was heard they go through the song.
        song.setLyrics(text: "bir iki\nüç dört")
        XCTAssertEqual(times(song), [[0, 4], [8, 12]])
    }

    func testTimesOnlyRise() {
        var song = song()
        song.setLyrics(text: "gündüz gidiyorum uzun ince bir yoldayım gündüz ince")
        let all = song.lyrics.flatMap(\.words).map(\.start)
        XCTAssertEqual(all, all.sorted())
        XCTAssertEqual(all.count, 8)
    }

    func testMatching() {
        XCTAssertEqual(WordMatch.pairs(["IŞIK", "söndü"], ["ışık", "sondu"]).map { [$0.0, $0.1] }, [[0, 0], [1, 1]])
        XCTAssertEqual(WordMatch.distance(WordMatch.plain("don't"), WordMatch.plain("dont")), 0)
        XCTAssertEqual(WordMatch.pairs(["a", "b"], []).count, 0)
        // Long lyrics take no time that anyone notices.
        let words = (0..<300).map { "kelime\($0 * 7919 % 601)" }
        XCTAssertEqual(WordMatch.pairs(["x"] + words + ["y"], ["z"] + words).filter { $0.0 == $0.1 }.count, 300)
    }

    func testMoving() {
        var song = song()
        song.moveLyrics(song.lyrics[0].id, to: 4)
        XCTAssertEqual(times(song)[0], [4, 4.5, 5])
        XCTAssertEqual(song.lyrics[0].end, 5.4, accuracy: 1e-9)
        song.moveLyrics(song.lyrics[0].id, to: 40)
        XCTAssertEqual(times(song)[0][0], 7.95, "not beyond the next one")
        song.removeLyrics(song.lyrics[0].id)
        XCTAssertEqual(song.lyrics.count, 1)
        song.removeLyrics()
        XCTAssertEqual(song.lyrics, [])
    }

    func testWithTheSong() {
        var song = song()
        song.addSection("A", at: 0)
        song.addSection("B", at: 6)
        song.duplicateSection(song.sections[0].id)
        XCTAssertEqual(times(song), [[2, 2.5, 3], [8, 8.5, 9], [14, 14.5, 15]])
        XCTAssertEqual(Set(song.lyrics.map(\.id)).count, 3)
        song.cutSection(song.sections[0].id)
        XCTAssertEqual(times(song), [[2, 2.5, 3], [8, 8.5, 9]])
    }

    func testFiles() {
        let song = song()
        XCTAssertEqual(LyricsFile.lrc.text(of: song, title: "Yol"), "[ti:Yol]\n[00:02.00]Uzun <00:02.50>ince <00:03.00>bir\n[00:03.40]\n[00:08.00]yoldayım <00:08.50>gidiyorum <00:09.00>gündüz\n[00:09.40]\n")
        XCTAssertEqual(LyricsFile.srt.text(of: song, title: ""), "1\n00:00:02,000 --> 00:00:03,400\nUzun ince bir\n\n2\n00:00:08,000 --> 00:00:09,400\nyoldayım gidiyorum gündüz\n")
        XCTAssertEqual(LyricsFile.txt.text(of: song, title: ""), "Uzun ince bir\n\nyoldayım gidiyorum gündüz\n")
    }

    func testWhatNobodySang() {
        let heard = HeardLyrics(language: "tr", lines: [
            line(" Müzik", 1), line(" Uzun ince bir", 20), line(" Teşekkürler.", 23.2), line(" yoldayım", 24.5), line(" ...", 26), line(" Altyazı M.K.", 27), line(" Thank you.", 60),
        ])
        let kept = heard.corrected
        // Sung right between two lines it stays.
        XCTAssertEqual(kept.lines.map { $0.map(\.text).joined() }, [" Uzun ince bir", " Teşekkürler.", " yoldayım"])
        XCTAssertEqual(kept.lines[0][0].start, 20.1, accuracy: 1e-9)
        XCTAssertEqual(kept.lines[0][0].end - kept.lines[0][0].start, heard.lines[1][0].end - heard.lines[1][0].start, accuracy: 1e-9)
        XCTAssertTrue(HeardLyrics(language: "en", lines: [line(" Thank you.", 0)]).corrected.lines.isEmpty)
    }
}
