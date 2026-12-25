// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ClipStepsTests: XCTestCase {
    /// Each track with the times at which its clips begin; all are 2 s long.
    private func project(_ rows: [[Double]]) -> Project {
        var project = Project()
        let file = project.addFile("/a.wav", length: 2).id
        for (index, starts) in rows.enumerated() {
            var track = Project.Track(name: "\(index)")
            track.clips = starts.map { Project.Clip(file: file, start: $0, length: 2) }
            project.tracks.append(track)
        }
        return project
    }

    func testSteps() {
        var song = project([[4, 0, 8], [], [2, 6], [20]])
        func id(_ row: Int, _ start: Double) -> UUID { song.tracks[row].clips.first { $0.start == start }!.id }
        func step(_ step: ClipStep, _ chosen: UUID...) -> UUID? { song.clip(step, from: Set(chosen), at: 0) }
        XCTAssertEqual(step(.later, id(0, 0)), id(0, 4), "by time, not by their order")
        XCTAssertEqual(step(.earlier, id(0, 8)), id(0, 4))
        XCTAssertNil(step(.earlier, id(0, 0)))
        XCTAssertNil(step(.later, id(0, 8)))
        // Over the empty track; the clip that begins there and not the one that ends.
        XCTAssertEqual(step(.below, id(0, 4)), id(2, 2))
        XCTAssertEqual(step(.below, id(0, 8)), id(2, 6))
        XCTAssertEqual(step(.above, id(2, 6)), id(0, 4))
        XCTAssertEqual(step(.above, id(3, 20)), id(2, 6))
        XCTAssertNil(step(.below, id(3, 20)))
        // From several: beyond their edge.
        XCTAssertEqual(step(.later, id(0, 0), id(0, 4)), id(0, 8))
        XCTAssertEqual(step(.below, id(0, 0), id(2, 6)), id(3, 20))
        // From nothing: what is heard at the playhead, or comes next.
        XCTAssertEqual(song.clip(.later, from: [], at: 5), id(0, 4))
        XCTAssertEqual(song.clip(.above, from: [], at: 11), id(3, 20))
        XCTAssertEqual(song.clip(.above, from: [], at: 99), id(3, 20))
        XCTAssertNil(Project().clip(.later, from: [], at: 0))

        let folder = song.addFolder(named: "x", of: [song.tracks[2].id])!
        XCTAssertEqual(step(.above, id(3, 20)), id(2, 6))
        song.update(folder: folder) { $0.isClosed = true }
        XCTAssertEqual(step(.above, id(3, 20)), id(0, 8))
    }
}
