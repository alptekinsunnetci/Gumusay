// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class FreezingTests: XCTestCase {
    private func song() throws -> (project: Project, track: UUID, effect: UUID) {
        var project = Project()
        let track = project.addTrack(name: "P", instrument: .init(plugin: "Gumusay:bells", name: ""))
        let clip = try XCTUnwrap(project.addClip(on: track, start: 2, length: 4))
        project.updateClips([clip]) { $0.notes = [Note(start: 0, length: 1, pitch: 60, velocity: 90)] }
        let effect = Project.Effect(plugin: "Gumusay:delay", name: "D")
        project.update(track: track) {
            $0.effects = [effect]
            $0.volume = -6
            $0.set(Automation(target: .effect(effect.id, parameter: "mix"), points: [.init(time: 0, value: 0.2)]))
            $0.set(Automation(target: .volume, points: [.init(time: 0, value: 0.5)]))
        }
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 10))
        project.freeze(track, into: .init(path: "/frozen.wav", length: 9))
        return (project, track, effect.id)
    }

    func testWhatIsPlayed() throws {
        let (project, track, _) = try song()
        let played = project.withFrozen
        XCTAssertEqual(played.tracks[0].clips.map(\.file), [project.tracks[0].frozen])
        XCTAssertEqual([played.tracks[0].clips[0].start, played.tracks[0].clips[0].length], [0, 9])
        XCTAssertTrue(played.tracks[0].chain.isEmpty)
        XCTAssertEqual(played.tracks[0].automation.map(\.target), [.volume], "the fader goes on")
        XCTAssertEqual(played.tracks[0].volume, -6)
        XCTAssertEqual(played.tracks[1], project.tracks[1])
        XCTAssertEqual(project.withFrozen, played, "the same each time")
        XCTAssertEqual(project.usedFiles.count, 2)
        // It is saved with the project, and its mix alone is made anew.
        let read = try ProjectDocument.decode(ProjectDocument(project: project).encoded()).project
        XCTAssertEqual(read, project)
        XCTAssertEqual(project.soundOnly(of: track).tracks[0].chain.count, 2)
    }

    func testChangesThaw() throws {
        let (project, track, effect) = try song()
        func thaws(_ change: (inout Project) -> Void) -> Bool {
            var new = project
            change(&new)
            new.thawChanged(since: project)
            return new.tracks.first { $0.id == track }?.frozen == nil
        }
        XCTAssertFalse(thaws { $0.update(track: track) { ($0.volume, $0.pan, $0.mute, $0.name) = (0, 0.5, true, "Q") } })
        XCTAssertFalse(thaws { $0.update(track: track) { $0.set(Automation(target: .volume, points: [])) } })
        XCTAssertFalse(thaws { $0.removeClips(Set($0.tracks[1].clips.map(\.id))) })
        XCTAssertFalse(thaws { $0.moveTrack(track, by: 1) })
        XCTAssertTrue(thaws { $0.moveClips([$0.tracks[0].clips[0].id], by: 1, tracks: 0) })
        XCTAssertTrue(thaws { $0.update(track: track) { $0.effects[0].on = false } })
        XCTAssertTrue(thaws { $0.update(track: track) { $0.set(Automation(target: .effect(effect, parameter: "mix"), points: [])) } })
        XCTAssertTrue(thaws { $0.setTempo(Tempo(bpm: 90)) })
        XCTAssertTrue(thaws { $0.intonation = Intonation(Makam.all[3], tonic: 9) })
        XCTAssertTrue(thaws { $0.thaw(track) })
    }
}
