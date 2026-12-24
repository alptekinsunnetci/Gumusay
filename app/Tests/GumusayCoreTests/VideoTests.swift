// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class VideoTests: XCTestCase {
    private func film() -> Project {
        var film = Project()
        film.setVideo(path: "/film.mov", length: 20)
        film.addTrack(name: "Film", file: film.addFile("/film.wav", length: 20))
        return film
    }

    private func pieces(_ project: Project) -> [[Double]] { project.video?.pieces.map { [$0.start, $0.offset, $0.length] } ?? [] }

    func testMoments() throws {
        var video = try XCTUnwrap(film().video)
        XCTAssertEqual(video.moment(at: 3), 3)
        XCTAssertNil(video.moment(at: 20))
        video.move(to: 4)
        XCTAssertEqual([1, 4, 10].map { video.moment(at: $0) }, [nil, 0, 6])
        video.move(to: -3)
        XCTAssertEqual(video.start, 0)
        video.pieces = [.init(start: 0, offset: 2, length: 3), .init(start: 3, offset: 10, length: 1)]
        XCTAssertEqual([0, 2.5, 3, 4].map { video.moment(at: $0) }, [2, 4.5, 10, nil])
    }

    func testCutsWithTheSong() throws {
        var film = film()
        film.addSection("A", at: 0)
        let section = try XCTUnwrap(film.addSection("B", at: 5))
        film.addSection("C", at: 8)
        film.cutSection(section)
        XCTAssertEqual(pieces(film), [[0, 0, 5], [5, 8, 12]])
        XCTAssertEqual(film.tracks[0].clips.map { [$0.start, $0.offset, $0.length] }, pieces(film), "in step with its sound")
        film.duplicateSection(film.sections[0].id)
        XCTAssertEqual(pieces(film), [[0, 0, 5], [5, 0, 5], [10, 8, 12]])
        film.cutSection(film.sections[1].id)
        XCTAssertEqual(pieces(film), [[0, 0, 5], [5, 8, 12]])
    }

    func testFollowsTheVoice() {
        var film = film()
        film.tracks[0].name = "Vokal"
        film.addTrack(name: "Müzik", file: film.addFile("/b.wav", length: 20))
        film.setLyrics(HeardLyrics(language: "tr", lines: [[.init(text: "bir", start: 1, end: 2), .init(text: "iki", start: 2, end: 3), .init(text: "üç", start: 3, end: 4)]]), in: 0..<20)
        film.cut([WordPlace(0, 1)...WordPlace(0, 1)], of: film.spokenTracks)
        XCTAssertEqual(pieces(film), [[0, 0, 2], [2, 3, 17]])
        XCTAssertEqual(film.tracks[1].clips.count, 1)
    }

    func testMovesWithTheSound() {
        var film = film()
        XCTAssertEqual(film.end, 20)
        film.moveAudio(beats: 1)
        XCTAssertEqual(pieces(film), [[0.5, 0, 20]])
        XCTAssertEqual(film.tracks[0].clips.map(\.start), [0.5])
        film.moveAudio(beats: -1)
        XCTAssertEqual(pieces(film), [[0, 0, 20]])
        // The sound begins later than the pictures: what would be before the
        // song goes, and both stay together.
        film.tracks[0].clips[0].start = 3
        film.tracks[0].clips[0].length = 10
        XCTAssertEqual(film.end, 20)
        film.moveAudio(beats: -1)
        XCTAssertEqual(pieces(film), [[0, 0.5, 19.5]])
        XCTAssertEqual(film.tracks[0].clips.map(\.start), [2.5])
    }

    func testSaving() throws {
        let film = film()
        XCTAssertEqual(film.usedFiles.map(\.path), ["/film.mov", "/film.wav"])
        XCTAssertEqual(film.usedSounds.map(\.path), ["/film.wav"])
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(film)), film)
        var without = film
        without.removeVideo()
        XCTAssertFalse(without.isSameSong(as: film))
        XCTAssertEqual(without.usedFiles.count, 1)
    }
}
