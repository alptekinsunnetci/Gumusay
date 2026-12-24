// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SpeechTests: XCTestCase {
    /// A word every half second, 0.4 seconds long, from 1 and from 6 on, on a
    /// track of its own above one with music.
    private func talk(_ lines: [String] = ["Bugün ııı size bir şey", "bir şey anlatacağım"]) -> Project {
        var talk = Project()
        talk.addTrack(name: "Vokal", file: talk.addFile("/a.wav", length: 20))
        talk.addTrack(name: "Müzik", file: talk.addFile("/b.wav", length: 20))
        talk.setLyrics(HeardLyrics(language: "tr", lines: lines.enumerated().map { row, text in
            text.split(separator: " ").enumerated().map { place, word in
                let start = 1 + 5 * Double(row) + Double(place) / 2
                return .init(text: " " + word, start: start, end: start + 0.4)
            }
        }), in: 0..<20)
        return talk
    }

    private func levels(_ talk: Project) -> VoiceLevels {
        var file = [Float](repeating: -70, count: 2000)
        for word in talk.lyrics.flatMap(\.words) { for place in 0..<40 { file[Int((word.start * 100).rounded()) + place] = -20 } }
        var levels = VoiceLevels(length: 20)
        levels.add(file, of: talk.tracks[0].clips[0])
        return levels
    }

    private func times(_ talk: Project) -> [[Double]] { talk.lyrics.map { $0.words.map { ($0.start * 100).rounded() / 100 } } }

    func testCutAWord() {
        var talk = talk()
        let old = talk, lines = talk.lyrics.map(\.id)
        XCTAssertEqual(talk.part(of: WordPlace(0, 1)...WordPlace(0, 1)), 1.5..<2)
        talk.cut([WordPlace(0, 1)...WordPlace(0, 1)])
        XCTAssertEqual(talk.lyrics.map(\.text), ["Bugün size bir şey", "bir şey anlatacağım"])
        XCTAssertEqual(times(talk), [[1, 1.5, 2, 2.5], [5.5, 6, 6.5]])
        XCTAssertEqual(talk.lyrics.map(\.id), lines, "one line stays one line")
        for track in talk.tracks {
            XCTAssertEqual(track.clips.map(\.start), [0, 1.5])
            XCTAssertEqual(track.clips.map(\.offset), [0, 2])
            XCTAssertEqual(track.clips.last?.end ?? 0, 19.5, accuracy: 1e-9)
        }
        // Only the voice.
        talk = old
        talk.cut([WordPlace(0, 1)...WordPlace(0, 1)], of: talk.spokenTracks)
        XCTAssertEqual(talk.tracks.map(\.clips.count), [2, 1])
        XCTAssertEqual(talk.tracks[1], old.tracks[1])
        XCTAssertEqual(times(talk)[1], [5.5, 6, 6.5])
    }

    func testWhoSpeaks() throws {
        var project = try XCTUnwrap(ProjectTemplate.all.first { $0.id == "podcast" }).project
        let file = project.addFile("/a.wav", length: 4)
        XCTAssertEqual(project.spokenTracks, [], "nobody has spoken yet")
        for row in project.tracks.indices { project.tracks[row].clips = [.init(file: file.id, start: 0, length: 4)] }
        XCTAssertEqual(project.spokenTracks, Set(project.tracks.prefix(2).map(\.id)))
    }

    func testCutsGoWhereItIsQuiet() throws {
        var talk = talk()
        let levels = levels(talk)
        XCTAssertEqual(levels.quietest(near: 1.5), 1.48, accuracy: 0.011)
        XCTAssertEqual(levels.quietest(near: 4), 4, accuracy: 0.011)
        talk.cut([WordPlace(0, 1)...WordPlace(0, 2)], levels: levels)
        XCTAssertEqual(talk.lyrics[0].text, "Bugün bir şey")
        let cut = try XCTUnwrap(talk.tracks[0].clips.last)
        XCTAssertEqual(cut.start, 1.48, accuracy: 0.011)
        XCTAssertEqual(cut.offset, 2.48, accuracy: 0.011)
        // The next word is still there, although the cut is near it.
        XCTAssertEqual(talk.lyrics[0].words[1].start, 1.5, accuracy: 0.03)
    }

    func testAcrossLines() {
        var talk = talk()
        talk.cut([WordPlace(0, 3)...WordPlace(1, 1)])
        XCTAssertEqual(talk.lyrics.map(\.text), ["Bugün ııı size", "anlatacağım"])
        XCTAssertEqual(times(talk), [[1, 1.5, 2], [2.5]])
        talk.cut([WordPlace(1, 0)...WordPlace(1, 0)])
        XCTAssertEqual(talk.lyrics.map(\.text), ["Bugün ııı size"])
        let same = talk
        talk.cut([])
        talk.cut([WordPlace(7, 0)...WordPlace(7, 1)])
        XCTAssertEqual(talk, same)
    }

    func testPauses() {
        var talk = talk()
        talk.addSection("İki", at: 5)
        let pauses = levels(talk).pauses(longerThan: 1, leaving: 0.4)
        XCTAssertEqual(pauses.count, 1)
        XCTAssertEqual(pauses[0].lowerBound, 3.7, accuracy: 0.03)
        XCTAssertEqual(pauses[0].upperBound, 5.75, accuracy: 0.03)
        XCTAssertEqual(levels(talk).pauses(longerThan: 3, leaving: 0.4), [])
        XCTAssertEqual(VoiceLevels(length: 10).pauses(longerThan: 1, leaving: 0.4), [])
        talk.cut([], pauses: pauses)
        XCTAssertEqual(talk.lyrics.map(\.text), ["Bugün ııı size bir şey", "bir şey anlatacağım"])
        XCTAssertEqual(talk.lyrics[1].start, 3.95, accuracy: 0.03)
        XCTAssertEqual(talk.sections.last?.start ?? 0, 3.7, accuracy: 0.03)
    }

    func testFlaws() {
        var talk = talk(["Bugün Eee, size bir bir şey", "5 mm uzun umm the the uh-huh", "e a evet Hmm..."])
        XCTAssertEqual(talk.speechFlaws.map(\.text), ["Eee,", "bir", "umm", "the", "Hmm..."])
        XCTAssertEqual(talk.speechFlaws.map(\.kind), [.filler, .repeated, .filler, .repeated, .filler])
        XCTAssertEqual(talk.speechFlaws[1].before, "Bugün Eee, size")
        XCTAssertEqual(talk.speechFlaws[1].after, "bir şey")
        talk.cut(talk.speechFlaws.map { $0.place...$0.place })
        XCTAssertEqual(talk.lyrics.map(\.text), ["Bugün size bir şey", "5 mm uzun the uh-huh", "e a evet"])
        XCTAssertEqual(times(talk)[0], [1, 1.5, 2, 2.5])
        for word in ["er", "em", "ah", "hem", "ama", "II", "anne"] { XCTAssertFalse(Project.isFiller(word), word) }
    }

    func testFilesAreHeardInBlocks() {
        var listener = VoiceLevels.Listener(rate: 1000)
        let loud = [Float](repeating: 0.5, count: 30), quiet = [Float](repeating: 0, count: 20)
        loud.withUnsafeBufferPointer { listener.add($0) }
        quiet.withUnsafeBufferPointer { listener.add($0) }
        XCTAssertEqual(listener.levels.count, 2)
        XCTAssertEqual(listener.levels[0], -6.02, accuracy: 0.01)
        XCTAssertEqual(listener.levels[1], -9.03, accuracy: 0.01)
        // Ten minutes at 22050 Hz are ten minutes.
        var long = VoiceLevels.Listener(rate: 22050)
        let second = [Float](repeating: 0.5, count: 2 * 22050)
        for _ in 0..<600 { second.withUnsafeBufferPointer { long.add($0) } }
        XCTAssertEqual(long.levels.count, 60_000)
        XCTAssertEqual(long.levels.last ?? 0, -6.02, accuracy: 0.01)
    }
}
