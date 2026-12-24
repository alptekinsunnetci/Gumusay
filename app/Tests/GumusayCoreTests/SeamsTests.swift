// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SeamsTests: XCTestCase {
    private func project(_ clips: [Project.Clip], files: [Project.AudioFile]) -> Project {
        var project = Project()
        for file in files { project.addFile(file) }
        project.tracks = [Project.Track(name: "A", clips: clips)]
        return project
    }

    func testTakesTurnIntoEachOther() {
        let file = Project.AudioFile(path: "/a.wav", length: 20)
        // Two takes, and then the same one goes on.
        let song = project([.init(file: file.id, start: 0, offset: 0, length: 2), .init(file: file.id, start: 2, offset: 6, length: 2),
                            .init(file: file.id, start: 4, offset: 8, length: 2)], files: [file])
        let clips = song.withSoftSeams().tracks[0].clips
        XCTAssertEqual(clips.map(\.start), [0, 1.99, 4])
        XCTAssertEqual(clips.map(\.offset), [0, 5.99, 8])
        XCTAssertEqual(clips.map(\.end), [2, 4, 6])
        XCTAssertEqual(clips.map(\.fadeIn), [0, 0.01, 0])
        XCTAssertEqual(clips.map(\.fadeOut), [0.01, 0, 0])
        XCTAssertEqual(song.length, song.withSoftSeams().length)
    }

    func testBeginningsStayAsTheyAre() {
        let loop = Project.AudioFile(path: "/loop.wav", length: 2), long = Project.AudioFile(path: "/long.wav", length: 9)
        // A loop that is repeated begins with a drum.
        let loops = project([.init(file: loop.id, start: 0, length: 2), .init(file: loop.id, start: 2, length: 2)], files: [loop])
        XCTAssertEqual(loops.withSoftSeams(), loops)
        // What was cut before it ends softly, but the loop begins as it is.
        let cut = project([.init(file: long.id, start: 0, length: 2), .init(file: loop.id, start: 2, length: 2)], files: [loop, long])
        XCTAssertEqual(cut.withSoftSeams().tracks[0].clips.map(\.fadeOut), [0.01, 0])
        XCTAssertEqual(cut.withSoftSeams().tracks[0].clips.map(\.start), [0, 2])
    }

    func testOnlyWhereClipsMeet() {
        let file = Project.AudioFile(path: "/a.wav", length: 20)
        let clip = { (start: Double, offset: Double) in Project.Clip(file: file.id, start: start, offset: offset, length: 2) }
        for change in [
            { (clips: inout [Project.Clip]) in clips[1].start = 2.5 },
            { $0[0].fadeOut = 0.5 },
            { $0[1].fadeIn = 0.5 },
            { $0[0].mute = true },
            { $0[1].mute = true },
            { $0[1].length = 0.02 },
        ] {
            var clips = [clip(0, 0), clip(2, 9)]
            change(&clips)
            let song = project(clips, files: [file])
            XCTAssertEqual(song.withSoftSeams(), song)
        }
    }
}
