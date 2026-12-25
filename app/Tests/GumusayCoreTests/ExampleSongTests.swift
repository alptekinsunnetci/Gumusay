// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class ExampleSongTests: XCTestCase {
    func testItIsAWholeSong() throws {
        let song = ExampleSong { role, plugins in Project.Effect(plugin: plugins.last!, name: role.name) }, project = song.project
        XCTAssertEqual(song.band.count, 5)
        XCTAssertEqual(project.tracks.count, 6)
        XCTAssertEqual(project.sections.count, 8)
        XCTAssertEqual(project.tempoMap.bar(at: project.length + 0.01), 56)
        XCTAssertNil(project.loop)
        XCTAssertEqual(project.remarks.count, 6)
        XCTAssertEqual(project.remarks.compactMap(\.start), [1, 2, 5, 7].map { project.sections[$0].start })
        XCTAssertTrue(project.tracks.allSatisfy { !$0.clips.isEmpty && !$0.mute })
        XCTAssertEqual(project.buses.count, 1)
        // It can be saved like every other.
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)
    }

    func testTheTuneFitsTheChords() throws {
        let line = try XCTUnwrap(ChordProgression.all.first { $0.id == ExampleSong.chords }).line(in: Key(note: 9, minor: true))
        XCTAssertEqual(line.text(in: nil), "Am | F | C | G")
        for (note, next) in zip(ExampleSong.tune, ExampleSong.tune.dropFirst()) { XCTAssertLessThanOrEqual(note.start + note.length, next.start) }
        let scale = [0, 2, 4, 5, 7, 9, 11]
        XCTAssertTrue(ExampleSong.tune.allSatisfy { scale.contains($0.pitch % 12) })
        // Each bar begins with a note of its chord, except for one held back.
        let chords = [[9, 0, 4], [5, 9, 0], [0, 4, 7], [7, 11, 2]]
        for bar in 0..<8 {
            let first = try XCTUnwrap(ExampleSong.tune.first { $0.start == Double(4 * bar) })
            XCTAssertTrue(chords[bar % 4].contains(first.pitch % 12), "bar \(bar + 1)")
        }
    }
}
