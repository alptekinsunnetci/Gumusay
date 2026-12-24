// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ComparisonTests: XCTestCase {
    private func project() -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 10))
        project.addTrack(name: "B", file: project.addFile("/b.wav", length: 10))
        project.update(track: project.tracks[0].id) { $0.solo = true }
        project.update(track: Project.masterID) {
            $0.volume = -3
            $0.effects = [.init(plugin: "Gumusay:limiter", name: "L")]
        }
        _ = project.addBus(name: "R")
        return project
    }

    func testOnlyOneIsHeard() throws {
        let project = project()
        var other = Comparison(path: "/song.mp3", length: 200)
        let mix = project.compared(with: other)
        XCTAssertEqual(mix.tracks.dropLast(), project.tracks[...])
        XCTAssertEqual(mix.master, project.master)
        XCTAssertEqual(mix.buses, project.buses)
        XCTAssertEqual(mix.tracks.last?.mute, true)
        XCTAssertEqual(mix.usedFiles.count, 3)

        other.isHeard = true
        let song = project.compared(with: other)
        XCTAssertEqual(song.tracks.map(\.mute), [true, true, false])
        XCTAssertFalse(song.tracks.contains(where: \.solo))
        XCTAssertEqual(song.buses.map(\.mute), [true])
        XCTAssertEqual(song.master.volume, 0)
        XCTAssertEqual(song.master.effects.map(\.on), [false])
        XCTAssertEqual(song.clips, mix.clips, "the clips stay, so that the sound goes on")
        XCTAssertEqual(song.effects.map(\.id), mix.effects.map(\.id))
    }

    func testPlace() throws {
        var other = Comparison(path: "/song.mp3", length: 200)
        other.setPlace(45, at: 30)
        XCTAssertEqual(other.place(at: 30), 45)
        XCTAssertEqual(other.place(at: 0), 15)
        var clip = try XCTUnwrap(Project().compared(with: other).clips.first)
        XCTAssertEqual([clip.start, clip.offset, clip.length], [0, 15, 185])
        other.setPlace(5, at: 30) // it begins later than the project
        clip = try XCTUnwrap(Project().compared(with: other).clips.first)
        XCTAssertEqual([clip.start, clip.offset, clip.length], [25, 0, 200])
        XCTAssertEqual(other.place(at: 0), 0)
        other.setPlace(500, at: 0)
        XCTAssertEqual(other.place(at: 0), 199)
    }

    func testLevel() {
        var other = Comparison(path: "/song.mp3", length: 200)
        XCTAssertEqual(other.gain, 0)
        (other.loudness, other.mixLoudness) = (-8, -17.5)
        XCTAssertEqual(other.gain, -9.5)
        XCTAssertEqual(Project().compared(with: other).tracks.last?.volume, -9.5)
        other.isLevelled = false
        XCTAssertEqual(other.gain, 0)
        (other.loudness, other.mixLoudness, other.isLevelled) = (-30, -10, true)
        XCTAssertEqual(other.gain, Project.loudest)
        other.mixLoudness = LoudnessMeter.silence
        XCTAssertEqual(other.gain, 0, "an empty project")
    }
}
