// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class LyricVideoTests: XCTestCase {
    /// Lines of four words, half a second each.
    private func song(_ starts: [Double]) -> Project {
        var song = Project()
        song.addTrack(name: "Vokal", file: song.addFile("/a.wav", length: 100))
        song.addTrack(name: "Gitar", file: song.addFile("/b.wav", length: 100))
        song.setLyrics(HeardLyrics(language: "tr", lines: starts.map { start in
            ["bir", "iki", "üç", "dört"].enumerated().map { .init(text: " " + $1, start: start + Double($0) / 2, end: start + Double($0) / 2 + 0.5) }
        }), in: 0..<100)
        return song
    }

    func testPages() {
        // Four lines do not become three and a lonely one.
        let video = LyricVideo(song([10, 12.5, 15, 17.5, 40, 42.5]), shape: .wide)
        XCTAssertEqual(video.pages.map(\.lines.count), [2, 2, 2])
        XCTAssertEqual(LyricVideo(song([10, 12.5, 15, 17.5, 40, 42.5]), shape: .tall).pages.map(\.lines.count), [4, 2])
        // After a pause dots count, and before that the page is empty.
        XCTAssertEqual(video.pages.map(\.counts), [true, false, true])
        XCTAssertEqual(video.pages[0].from, 6.7, accuracy: 0.001)
        XCTAssertEqual(video.pages[0].to, video.pages[1].from)
        XCTAssertEqual(video.scene(at: 30), .init())
        XCTAssertEqual([37.1, 38.1, 39.1, 40.1].map { video.scene(at: $0).dots }, [3, 2, 1, 0])
        // A section begins with a page of its own.
        var parts = song([10, 12.5, 15])
        parts.addSection("Nakarat", at: 12.4)
        XCTAssertEqual(LyricVideo(parts, shape: .wide).pages.map(\.lines.count), [1, 2])
        // Pages do not overlap, whatever the singer does.
        for _ in 0..<50 {
            let video = LyricVideo(song((0..<12).map { Double($0) * 2 + .random(in: 0...0.9) }.map { $0 * .random(in: 1...1.4) }.sorted()), shape: .allCases.randomElement()!)
            for (page, next) in zip(video.pages, video.pages.dropFirst()) {
                XCTAssertLessThanOrEqual(page.to, next.from + 1e-9)
                XCTAssertLessThan(page.from, page.to)
                XCTAssertLessThanOrEqual(next.from, next.start)
            }
        }
    }

    func testScene() {
        let video = LyricVideo(song([10, 12.5]), shape: .wide)
        XCTAssertEqual(video.titleEnd, 6.7, accuracy: 0.001)
        XCTAssertEqual(video.scene(at: 3).titleAlpha, 1)
        XCTAssertEqual(video.scene(at: 6.69).titleAlpha, 0)
        let scene = video.scene(at: 10.75)
        XCTAssertEqual(scene.page, 0)
        XCTAssertEqual(scene.alpha, 1)
        XCTAssertEqual(scene.sung, [[1, 0.5, 0, 0], [0, 0, 0, 0]])
        XCTAssertEqual(video.scene(at: 12.2).sung[0], [1, 1, 1, 1])
        XCTAssertEqual(video.scene(at: 90), .init())
        XCTAssertGreaterThan(video.scene(at: video.example).sung[0][0], 0)
        // A voice that is there from the beginning leaves no time for a title.
        XCTAssertEqual(LyricVideo(song([0.5]), shape: .wide).titleEnd, 0)
        XCTAssertEqual(LyricVideo(song([0.5]), shape: .wide).scene(at: 0).alpha, 1)
        XCTAssertEqual(LyricVideo(Project(), shape: .wide).pages, [])
    }

    func testChordsAndVoice() {
        var song = song([10])
        song.setChord(Chord("Am")!, at: 0)
        song.setChord(Chord("F")!, at: 11)
        let video = LyricVideo(song, shape: .wide, withChords: true)
        XCTAssertEqual(video.scene(at: 5).chord, "Am")
        XCTAssertEqual(video.scene(at: 5).next, "F")
        XCTAssertEqual(video.scene(at: 12).chord, "F")
        XCTAssertNil(LyricVideo(song, shape: .wide).scene(at: 5).chord)
        XCTAssertEqual(LyricVideo.withoutVoice(song)?.tracks.map(\.mute), [true, false])
        song.tracks.remove(at: 1)
        XCTAssertNil(LyricVideo.withoutVoice(song)) // nothing would be left
    }
}
