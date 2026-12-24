// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class DuckingTests: XCTestCase {
    private func song(_ names: String...) -> Project {
        var project = Project()
        for name in names { project.tracks.append(Project.Track(name: name)) }
        return project
    }

    private func follow(_ project: Project, _ row: Int) -> UUID? {
        project.tracks[row].effects.last.flatMap { project.key(of: $0, on: project.tracks[row].id) }
    }

    func testMakesRoom() throws {
        var project = song("Piyano", "Vokal", "Kick")
        let ids = project.tracks.map(\.id)
        project.duck([ids[0], ids[1]], under: ids[1])
        XCTAssertEqual(project.tracks.map(\.effects.count), [1, 0, 0], "not under itself")
        XCTAssertEqual(follow(project, 0), ids[1])
        let voice = project.tracks[0].effects[0]
        XCTAssertEqual(voice.plugin, Plugin.ducker)
        // Another one to follow is no second effect.
        project.duck([ids[0]], under: ids[2])
        XCTAssertEqual(project.tracks[0].effects.count, 1)
        XCTAssertEqual(follow(project, 0), ids[2])
        project.duck([ids[1]], under: ids[2])
        XCTAssertNotEqual(project.tracks[1].effects[0].state, voice.state, "a kick makes room for a shorter time")

        // It is in the file, and older files have none.
        let read = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(read, project)
        XCTAssertNil(try JSONDecoder().decode(Project.Effect.self, from: Data(#"{"id":"\#(UUID())","plugin":"Gumusay:eq","name":"e","state":""}"#.utf8)).key)

        // Without the track nothing is followed, and with it again it is.
        var without = project
        without.tracks.remove(at: 2)
        XCTAssertNil(follow(without, 0))
        project.setKey(nil, ofEffect: project.tracks[0].effects[0].id)
        XCTAssertNil(follow(project, 0))
    }

    func testNobodyWaitsForTheOther() {
        var project = song("A", "B", "C")
        let ids = project.tracks.map(\.id), bus = project.addBus(name: "Bus")
        XCTAssertFalse(project.canFollow(ids[0], from: ids[0]))
        XCTAssertFalse(project.canFollow(bus, from: ids[0]))
        XCTAssertTrue(project.canFollow(ids[0], from: bus))
        project.duck([ids[0]], under: ids[1])
        project.duck([ids[1]], under: ids[2])
        XCTAssertFalse(project.canFollow(ids[0], from: ids[2]), "also not by way of B")
        XCTAssertFalse(project.canFollow(ids[0], from: ids[1]))
        XCTAssertTrue(project.canFollow(ids[2], from: ids[0]))
        project.duck([ids[2]], under: ids[0])
        XCTAssertEqual(project.tracks[2].effects, [])
        // A file could say it nevertheless.
        var effect = Project.Effect(plugin: Plugin.ducker, name: "")
        effect.key = ids[0]
        project.tracks[2].effects = [effect]
        XCTAssertEqual((0..<3).map { follow(project, $0) }, [nil, nil, nil])
    }

    func testWhatIsLikely() {
        let project = song("Lead Vocal", "Sub Bas", "Kick Drum", "Drum Loop", "Gitar"), ids = project.tracks.map(\.id)
        XCTAssertNil(project.likelyKey(for: ids[0]))
        XCTAssertEqual(project.likelyKey(for: ids[1]), ids[2])
        XCTAssertEqual(project.likelyKey(for: ids[4]), ids[0])
        XCTAssertEqual(project.likelyKey(for: Project.masterID), ids[0])
        XCTAssertNil(song("Piyano", "Gitar").likelyKey(for: ids[0]))
    }

    /// The files of all tracks still are the song when they are added up.
    func testAlone() {
        var project = song("Gitar", "Vokal")
        let ids = project.tracks.map(\.id)
        project.duck([ids[0]], under: ids[1])
        let alone = project.alone(ids[0])
        XCTAssertEqual(alone.tracks.map(\.mute), [false, true])
        XCTAssertEqual(follow(alone, 0), ids[1])
    }
}
