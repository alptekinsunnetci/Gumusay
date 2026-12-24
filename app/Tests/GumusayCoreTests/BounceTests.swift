// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class BounceTests: XCTestCase {
    private var project = Project()
    private var keys: UUID { project.tracks[0].id }

    override func setUp() {
        project = Project()
        let piano = project.addTrack(name: "Keys", instrument: Project.Effect(plugin: "Gumusay:piano", name: "Piano"))
        project.addTrack(name: "Bass", file: project.addFile("/bass.wav", length: 20))
        let effect = Project.Effect(plugin: "Gumusay:reverb", name: "Hall")
        project.update(track: piano) { track in
            track.clips = [Project.Clip(notes: [Note(start: 0, length: 1, pitch: 60, velocity: 100)], start: 4, length: 2), Project.Clip(notes: [], start: 2, length: 1)]
            track.clips[1].mute = true
            (track.volume, track.pan, track.solo, track.effects) = (-6, 0.3, true, [effect])
            track.set(Automation(target: .volume, points: [.init(time: 0, value: 0.5), .init(time: 8, value: 0.7)]))
            track.set(Automation(target: .effect(effect.id, parameter: "mix"), points: [.init(time: 0, value: 0.2)]))
        }
    }

    func testWhatIsMixed() throws {
        project.update(track: keys) { $0.mute = true }
        let alone = project.soundOnly(of: keys)
        let track = alone.tracks[0]
        XCTAssertFalse(track.mute)
        XCTAssertEqual([track.volume, track.pan], [0, 0])
        XCTAssertNil(track.automation(of: .volume))
        XCTAssertNotNil(track.automation(of: .effect(track.effects[0].id, parameter: "mix")), "the effects sound as in the song")
        XCTAssertTrue(track.effects[0].on)
        XCTAssertTrue(alone.tracks[1].mute)
    }

    func testNewTrack() throws {
        let before = project
        let file = Project.AudioFile(path: "/keys.wav", length: 20)
        let clip = try XCTUnwrap(project.bounce(keys, into: file, end: 7.5, name: "Keys (audio)"))
        XCTAssertEqual(project.tracks.map(\.name), ["Keys", "Keys (audio)", "Bass"])
        let new = project.tracks[1]
        XCTAssertEqual(new.clips.map(\.id), [clip])
        // From the first clip that is heard until the reverb has faded.
        XCTAssertEqual([new.clips[0].start, new.clips[0].offset], [4, 4])
        XCTAssertEqual(new.clips[0].length, 3.55, accuracy: 1e-9)
        XCTAssertNil(new.instrument)
        XCTAssertEqual(new.effects, [])
        XCTAssertEqual([new.volume, new.pan], [-6, 0.3])
        XCTAssertEqual(new.automation, [try XCTUnwrap(before.tracks[0].automation(of: .volume))])
        XCTAssertTrue(new.solo)
        XCTAssertEqual(project.heardTracks.map(\.name), ["Keys (audio)"])
        // The first one is there as it was, but not heard.
        var old = project.tracks[0]
        XCTAssertTrue(old.mute)
        (old.mute, old.solo) = (false, true)
        XCTAssertEqual(old, before.tracks[0])
    }

    func testNothingToHear() {
        let before = project, file = Project.AudioFile(path: "/keys.wav", length: 20)
        XCTAssertNil(project.bounce(UUID(), into: file, end: 7, name: "X"))
        XCTAssertNil(project.bounce(keys, into: file, end: 1, name: "X"))
        XCTAssertEqual(project, before)
        XCTAssertEqual(project.bounce(keys, into: file, end: 20, name: "X").flatMap { project.clip($0)?.end }, 20, "not longer than the file")
    }
}
