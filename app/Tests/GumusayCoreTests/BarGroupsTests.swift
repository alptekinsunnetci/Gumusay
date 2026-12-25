// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class BarGroupsTests: XCTestCase {
    private let nine = Tempo(bpm: 120, beats: 9, unit: 8)

    func testWaysToCount() {
        XCTAssertEqual(BarGroups.ways(nine), [[3, 3, 3], [2, 2, 2, 3], [2, 2, 3, 2], [2, 3, 2, 2], [3, 2, 2, 2]])
        XCTAssertEqual(BarGroups.ways(Tempo(beats: 5, unit: 8)), [[2, 3], [3, 2]])
        XCTAssertEqual(BarGroups.ways(Tempo(beats: 7, unit: 4)).count, 3)
        XCTAssertEqual(BarGroups.ways(Tempo(beats: 6, unit: 8)), [[3, 3], [2, 2, 2]])
        for tempo in [Tempo(), Tempo(beats: 3, unit: 4), Tempo(beats: 6, unit: 4), Tempo(beats: 3, unit: 8), Tempo(beats: 20, unit: 16)] { XCTAssertTrue(BarGroups.ways(tempo).isEmpty) }
        for beats in 5...16 {
            for way in BarGroups.ways(Tempo(beats: beats, unit: 8)) { XCTAssertEqual(way.reduce(0, +), beats) }
        }
        XCTAssertEqual(BarGroups([2, 2, 2, 3], unit: 8).starts, 0b1010101)
        XCTAssertEqual(BarGroups([3, 3], unit: 8).starts, 0b1001)
        XCTAssertEqual(BarGroups.text([2, 2, 2, 3]), "2 + 2 + 2 + 3")
    }

    func testGroupsOfAProject() throws {
        var project = Project()
        project.setGroups([2, 2, 2, 3], of: nine)
        project.setGroups([3, 3], of: Tempo(beats: 6, unit: 8))
        // Whatever the tempo is.
        XCTAssertEqual(project.groups(of: Tempo(bpm: 90, beats: 9, unit: 8))?.groups, [2, 2, 2, 3])
        XCTAssertNil(project.groups(of: Tempo()))
        project.setGroups([3, 3, 3], of: nine)
        XCTAssertEqual(project.barGroups.count, 2)
        // What does not add up is not taken.
        project.setGroups([2, 2], of: nine)
        XCTAssertNil(project.groups(of: nine))
        project.setGroups([3, 2, 2, 2], of: nine)
        XCTAssertFalse(project.isSameSong(as: Project()))
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)
        // Projects from before have none, and what cannot be is left out.
        var text = String(decoding: try JSONEncoder().encode(project), as: UTF8.self)
        text = text.replacingOccurrences(of: "[3,2,2,2]", with: "[3,99]")
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: Data(text.utf8)).barGroups.count, 1)
    }

    func testARhythmSaysHowToCount() throws {
        for rhythm in Rhythm.all {
            guard let groups = rhythm.groups else { continue }
            XCTAssertTrue(groups.fits(Tempo(beats: rhythm.beats, unit: rhythm.unit)), rhythm.id)
            XCTAssertTrue(BarGroups.ways(Tempo(beats: rhythm.beats, unit: rhythm.unit)).contains(groups.groups), rhythm.id)
        }
        // Every rhythm in eighths has them.
        XCTAssertTrue(Rhythm.all.allSatisfy { ($0.unit == 8) == ($0.groups != nil) })
        let aksak = try XCTUnwrap(BandStyle.all.first { $0.id == "aksak" })
        var project = Project()
        project.addBand(.init(style: aksak, line: ChordLine("Am"))) { role, plugins in Project.Effect(plugin: plugins[0], name: role.name) }
        XCTAssertEqual(project.groups(of: nine)?.groups, [2, 2, 2, 3])
        project = Project()
        project.setTempo(nine)
        project.setGroups([3, 3, 3], of: nine)
        let track = project.addTrack(name: "D", instrument: Project.Effect(plugin: "Gumusay:hand-drums", name: "D"))
        let clip = try XCTUnwrap(project.addClip(on: track, start: 0, length: 9))
        project.fill(clip, with: aksak.rhythm)
        XCTAssertEqual(project.groups(of: nine)?.groups, [3, 3, 3])
    }

    func testALoopThatGetsFaster() {
        let trainer = LoopTrainer(first: 0.7, goal: 1, step: 0.05, rounds: 2)
        XCTAssertEqual(trainer.speeds, [0.7, 0.75, 0.8, 0.85, 0.9, 0.95, 1])
        XCTAssertEqual((0...5).map(trainer.speed), [0.7, 0.7, 0.75, 0.75, 0.8, 0.8])
        XCTAssertEqual(trainer.speed(after: 100), 1)
        XCTAssertEqual(LoopTrainer(first: 0.5, goal: 1.1, step: 0.2, rounds: 1).speeds, [0.5, 0.7, 0.9, 1.1])
        XCTAssertEqual(LoopTrainer(first: 1, goal: 0.8).speeds, [0.8])
        XCTAssertEqual(LoopTrainer(step: 0).speeds, [1])
    }
}
