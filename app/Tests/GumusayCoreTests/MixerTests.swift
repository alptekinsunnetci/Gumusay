// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class MixerTests: XCTestCase {
    private func project() -> Project {
        var project = Project()
        project.tracks = [Project.Track(name: "A"), Project.Track(name: "B")]
        return project
    }

    func testSends() {
        var project = project()
        let bus = project.addBus(name: "Reverb"), track = project.tracks[0].id
        project.setSend(from: track, to: bus, -12)
        XCTAssertEqual(project.tracks[0].send(to: bus), -12)
        XCTAssertNil(project.tracks[1].send(to: bus))
        project.setSend(from: track, to: bus, 20)
        XCTAssertEqual(project.tracks[0].sends, [Project.Send(bus: bus, level: 6)])
        project.setSend(from: track, to: bus, Project.silence)
        XCTAssertEqual(project.tracks[0].sends, [])
        project.setSend(from: track, to: UUID(), 0)
        XCTAssertEqual(project.tracks[0].sends, [], "there is no such bus")

        project.setSend(from: track, to: bus, 0)
        project.removeBus(bus)
        XCTAssertEqual(project, { var copy = project; copy.tracks[0].sends = []; return copy }())
        XCTAssertTrue(project.buses.isEmpty)
    }

    func testEveryStripCanBeChanged() {
        var project = project()
        let bus = project.addBus(name: "Bus")
        for id in [project.tracks[1].id, bus, Project.masterID] { project.update(track: id) { $0.volume = -3 } }
        XCTAssertEqual(project.strips.map(\.volume), [0, -3, -3, -3])
        XCTAssertEqual(project.strips.map(\.name), ["A", "B", "Bus", "Master"])
    }

    func testEffectOrder() {
        var project = project()
        let effects = ["EQ", "Comp", "Delay"].map { Project.Effect(plugin: $0, name: $0) }
        project.update(track: Project.masterID) { $0.effects = effects }
        project.moveEffect(effects[2].id, by: -1)
        XCTAssertEqual(project.master.effects.map(\.name), ["EQ", "Delay", "Comp"])
        project.moveEffect(effects[0].id, by: 9)
        XCTAssertEqual(project.master.effects.map(\.name), ["Delay", "Comp", "EQ"])
    }

    func testSaves() throws {
        var project = project()
        project.setSend(from: project.tracks[0].id, to: project.addBus(name: "Bus"), -6)
        project.update(track: Project.masterID) {
            $0.effects = [Project.Effect(plugin: "p", name: "Limiter")]
            $0.effects[0].on = false
        }
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)
    }

    func testProjectsFromBeforeTheMixer() throws {
        let id = "9F0C6E1C-3B0A-4C39-9E0B-5B4D5B0E0001"
        let old = try JSONDecoder().decode(Project.self, from: Data(#"""
            {"files": [], "tracks": [{"id": "\#(id)", "name": "Song", "volume": -3, "pan": 0.5, "mute": false, "solo": true, "clips": [],
              "effects": [{"id": "\#(id)", "plugin": "p", "name": "EQ", "state": "abc"}]}]}
            """#.utf8))
        XCTAssertEqual(old.tracks[0].volume, -3)
        XCTAssertEqual(old.tracks[0].effects[0].on, true)
        XCTAssertEqual(old.master, Project().master)
        XCTAssertEqual(old.buses, [])
    }

    func testWhatCountsAsAChange() {
        let saved = project()
        var project = saved
        project.loop = Loop(start: 0, end: 4)
        project.addFile("/tmp/a.wav", length: 1)
        XCTAssertTrue(project.isSameSong(as: saved))
        project.update(track: Project.masterID) { $0.pan = 0.1 }
        XCTAssertFalse(project.isSameSong(as: saved))
    }

    private func song() -> (Project, UUID) {
        var project = Project()
        project.addTrack(name: "Song", file: project.addFile("/tmp/a.wav", length: 10))
        return (project, project.clips[0].id)
    }

    func testFades() {
        var (project, id) = song()
        project.fadeClip(id, .leading, to: 3)
        project.fadeClip(id, .trailing, to: 1)
        XCTAssertEqual([project.clips[0].fadeIn, project.clips[0].fadeOut], [3, 7], "they do not overlap")
        project.fadeClip(id, .leading, to: -1)
        XCTAssertEqual(project.clips[0].fadeIn, 0)
        project.fadeClip(id, .leading, to: 3)
        project.trimClip(id, .trailing, to: 4)
        XCTAssertEqual([project.clips[0].fadeIn, project.clips[0].fadeOut], [3, 1])
        project.splitClips([], at: 2)
        XCTAssertEqual(project.clips.map(\.fadeIn), [2, 0], "not where it was cut")
        XCTAssertEqual(project.clips.map(\.fadeOut), [0, 1])
    }

    func testGain() {
        var (project, id) = song()
        project.setGain({ $0.gain + 3 }, clips: [id])
        project.setGain({ $0.gain + 3 }, clips: [id])
        XCTAssertEqual(project.clips[0].gain, 6)
        project.setGain({ _ in 99 }, clips: [id])
        XCTAssertEqual(project.clips[0].gain, 24)
        project.splitClips([], at: 5)
        XCTAssertEqual(project.clips.map(\.gain), [24, 24])
        XCTAssertEqual(project.duplicateClips([id]).count, 1)
        XCTAssertEqual(project.clips.map(\.gain), [24, 24], "the copy replaced the second half")
        let file = project.files[0]
        project.addStems([(name: "Drums", file: project.addFile("/tmp/drums.wav", length: 10))], of: file.id, below: project.tracks[0].id)
        XCTAssertEqual(project.tracks[1].clips.map(\.gain), [24, 24])
    }

    func testClipsFromBeforeFades() throws {
        let id = "9F0C6E1C-3B0A-4C39-9E0B-5B4D5B0E0001"
        let clip = try JSONDecoder().decode(Project.Clip.self, from: Data(#"""
            {"id": "\#(id)", "file": "\#(id)", "start": 1, "offset": 2, "length": 3, "mute": true}
            """#.utf8))
        XCTAssertEqual(clip, Project.Clip(id: clip.id, file: clip.file!, start: 1, offset: 2, length: 3, mute: true))
    }

    func testFader() {
        XCTAssertEqual(FaderScale.position(of: 0), 0.82)
        XCTAssertEqual(FaderScale.position(of: 6), 1)
        XCTAssertEqual(FaderScale.position(of: -99), 0)
        XCTAssertEqual(FaderScale.level(at: 0), Project.silence)
        XCTAssertEqual(FaderScale.level(at: 2), 6)
        for level in stride(from: -60.0, through: 6, by: 0.5) {
            XCTAssertEqual(FaderScale.level(at: FaderScale.position(of: level)), level, accuracy: 1e-9)
        }
        XCTAssertEqual(FaderScale.text(-60), "-∞")
        XCTAssertEqual(FaderScale.text(1.5), "+1.5")
    }
}
