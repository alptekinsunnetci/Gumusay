// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class OtherProjectTests: XCTestCase {
    /// A song of 120 to the minute: a voice that goes to a room, and a piano
    /// that makes way for it.
    private func song() -> Project {
        var project = Project()
        project.addTrack(name: "Voice", file: project.addFile("/a/Voice.wav", length: 8))
        let piano = project.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano"))
        _ = project.addClip(on: piano, start: 2, length: 4)
        let voice = project.tracks[0].id
        project.update(track: piano) { track in
            track.clips[0].notes = [Note(start: 0, length: 1, pitch: 60, velocity: 90)]
            var ducker = Project.Effect(plugin: "Gumusay:ducker", name: "Ducker")
            ducker.key = voice
            track.effects = [ducker]
            track.set(Automation(target: .effect(ducker.id, parameter: "depth"), points: [.init(time: 2, value: 0.5), .init(time: 4, value: 1)]))
        }
        let room = project.addBus(name: "Room")
        project.setSend(from: project.tracks[0].id, to: room, -10)
        project.addFolder(named: "All", of: [piano])
        return project
    }

    func testTellsWhatHasChanged() {
        let mine = song()
        var theirs = mine
        XCTAssertEqual(OtherProject(theirs, for: mine).items.map(\.differences), [[], []])
        XCTAssertTrue(OtherProject(theirs, for: mine).isCopy)
        theirs.tracks[0].volume = -3
        theirs.tracks[0].clips[0].gain = 2
        theirs.tracks[1].name = "Keys"
        theirs.tracks[1].effects[0].state = "depth=9"
        theirs.addTrack(name: "Bass", file: theirs.addFile("/b/Bass.wav", length: 8))
        // Only how it looks and what is being heard.
        theirs.tracks[1].solo = true
        theirs.update(folder: theirs.folders[0].id) { $0.isClosed = true }
        let other = OtherProject(theirs, for: mine)
        XCTAssertEqual(other.items.map(\.differences), [[.clips, .level], [.name, .sound], nil])
        XCTAssertEqual(other.items.map(\.name), ["Voice", "Keys", "Bass"])
        XCTAssertEqual(other.extras, [])
        XCTAssertFalse(OtherProject(song(), for: mine).isCopy)
    }

    func testOnlyTheTempoIsAnother() {
        let mine = song()
        var theirs = mine
        theirs.setTempo(Tempo(bpm: 97.3))
        // The piano went along with the tempo, the voice stayed.
        XCTAssertEqual(OtherProject(theirs, for: mine).items[1].differences, [])
    }

    func testReplaces() {
        let mine = song()
        var theirs = mine
        theirs.tracks[1].volume = -7
        theirs.tracks[1].solo = true
        theirs.tracks[0].volume = -20
        theirs.addTrack(name: "Bass", file: theirs.addFile("/b/Bass.wav", length: 8))
        let bass = theirs.tracks[2].id, other = OtherProject(theirs, for: mine)
        var project = mine
        XCTAssertEqual(project.add([mine.tracks[1].id, bass], of: other, replacing: true), [mine.tracks[1].id, bass])
        XCTAssertEqual(project.tracks.map(\.name), ["Voice", "Piano", "Bass"])
        XCTAssertEqual(project.tracks.map(\.volume), [0, -7, 0])
        XCTAssertFalse(project.tracks[1].solo)
        XCTAssertEqual(project.tracks[0], mine.tracks[0])
        XCTAssertEqual(project.tracks[1].effects, mine.tracks[1].effects)
        XCTAssertEqual(project.folder(ofTrack: project.tracks[1].id)?.name, "All")
        XCTAssertNil(project.tracks[2].folder)
        XCTAssertEqual(project.usedFiles.map(\.path), ["/a/Voice.wav", "/b/Bass.wav"])
        // Now both have the same.
        XCTAssertEqual(OtherProject(theirs, for: project).items.map(\.differences), [[.level], [], []])
    }

    func testBesideMine() throws {
        let mine = song(), other = OtherProject(mine, for: mine)
        var project = mine
        let new = project.add([mine.tracks[1].id], of: other, replacing: false)
        XCTAssertEqual(project.tracks.map(\.name), ["Voice", "Piano", "Piano 2"])
        let copy = project.tracks[2]
        XCTAssertEqual(new, [copy.id])
        XCTAssertNotEqual(copy.id, mine.tracks[1].id)
        XCTAssertNotEqual(copy.clips[0].id, mine.tracks[1].clips[0].id)
        XCTAssertNotEqual(copy.instrument?.id, mine.tracks[1].instrument?.id)
        XCTAssertEqual(copy.effects[0].key, mine.tracks[0].id)
        XCTAssertEqual(copy.automation.map(\.target), [.effect(copy.effects[0].id, parameter: "depth")])
        XCTAssertEqual(copy.folder, mine.tracks[1].folder)
        XCTAssertEqual(Array(project.tracks.prefix(2)), mine.tracks)
    }

    func testFromAnotherSong() throws {
        var mine = Project()
        mine.setTempo(Tempo(bpm: 60))
        mine.addTrack(name: "Guitar", file: mine.addFile("/m/Guitar.wav", length: 60))
        var theirs = song()
        _ = theirs.addSection("Chorus", at: 4)
        let other = OtherProject(theirs, for: mine)
        XCTAssertFalse(other.isCopy)
        XCTAssertEqual(other.extras, [.sections])
        var project = mine
        project.add([theirs.tracks[0].id, theirs.tracks[1].id], of: other, replacing: true, extras: [.sections])
        XCTAssertEqual(project.tempo.bpm, 60)
        XCTAssertEqual(project.tracks.map(\.name), ["Guitar", "Voice", "Piano"])
        // In the same bars; the recording is as fast as it was.
        XCTAssertEqual(project.tracks[1].clips[0].length, 8)
        XCTAssertEqual(project.tracks[2].clips[0].start, 4, accuracy: 1e-6)
        XCTAssertEqual(project.tracks[2].clips[0].length, 8, accuracy: 1e-6)
        XCTAssertEqual(project.tracks[2].automation[0].points.map(\.time), [4, 8])
        XCTAssertEqual(project.sections.last?.start ?? 0, 8, accuracy: 1e-6)
        XCTAssertEqual(project.buses.map(\.name), ["Room"])
        XCTAssertEqual(project.tracks[1].send(to: project.buses[0].id), -10)
        XCTAssertEqual(project.folders.map(\.name), ["All"])
        // The voice does not come along, so there is nothing to make way for.
        project = mine
        project.add([theirs.tracks[1].id], of: other, replacing: true)
        XCTAssertNil(project.tracks[1].effects[0].key)
        XCTAssertEqual(project.buses, [])
        // The first tracks of an empty project bring their tempo along.
        var empty = Project()
        empty.setTempo(Tempo(bpm: 60))
        empty.add([theirs.tracks[1].id], of: OtherProject(theirs, for: empty), replacing: true)
        XCTAssertEqual(empty.tempo.bpm, 120)
        XCTAssertEqual(empty.tracks[0].clips[0].start, 2)
    }

    func testClipsThatWentToAnotherTrack() {
        let mine = song()
        var theirs = mine
        // They put the voice on a new track.
        var track = Project.Track(name: "Lead", clips: theirs.tracks[0].clips)
        track.volume = 1
        theirs.tracks.insert(track, at: 1)
        theirs.tracks[0].clips = []
        var project = mine
        project.add([track.id], of: OtherProject(theirs, for: mine), replacing: true)
        XCTAssertEqual(project.tracks.map(\.name), ["Voice", "Lead", "Piano"])
        XCTAssertEqual(Set(project.clips.map(\.id)).count, 3)
        XCTAssertEqual(project.tracks[1].clips[0].file, mine.tracks[0].clips[0].file)
    }

    func testRecordingsAreAsLongAsBefore() {
        var theirs = Project() // of 120 to the minute
        let file = theirs.addFile("/a/Voice.wav", length: 60)
        theirs.addTrack(name: "Voice", file: file)
        theirs.splitClips([theirs.clips[0].id], at: 10)
        theirs.splitClips([theirs.clips[1].id], at: 14)
        theirs.tracks[0].clips.remove(at: 0)
        for (bpm, lengths) in [(100, [4, 46]), (150, [3.2, 46])] as [(Double, [Double])] {
            var mine = Project()
            mine.setTempo(Tempo(bpm: bpm))
            mine.addTrack(name: "Guitar", file: mine.addFile("/m/Guitar.wav", length: 60))
            let other = OtherProject(theirs, for: mine)
            XCTAssertTrue(other.keepsSpeed)
            mine.add([theirs.tracks[0].id], of: other, replacing: false)
            for (clip, (start, length)) in zip(mine.tracks[1].clips, zip([10.0, 14], lengths)) {
                XCTAssertEqual(clip.start, start * 120 / bpm, accuracy: 1e-6)
                XCTAssertEqual(clip.length, length, accuracy: 1e-6)
            }
        }
    }

    func testTwoSongsOfOneTemplate() {
        let template = song().asTemplate
        var mine = template, theirs = template
        for (row, song) in [mine, theirs].enumerated() {
            var song = song
            _ = song.addClip(on: song.tracks[1].id, start: 0, length: Double(2 + row))
            if row == 0 { mine = song } else { theirs = song }
        }
        theirs.update(track: theirs.buses[0].id) { $0.solo = true }
        let other = OtherProject(theirs, for: mine)
        XCTAssertFalse(other.isCopy)
        XCTAssertEqual(other.items.map(\.differences), [nil, nil])
        mine.removeBus(mine.buses[0].id)
        let new = mine.add(Set(theirs.tracks.map(\.id)), of: other, replacing: false)
        XCTAssertEqual(new.count, 2)
        XCTAssertEqual(mine.tracks.count, 4)
        XCTAssertEqual(mine.buses.map(\.solo), [false], "or everything else would be silent")
    }

    func testNewOnesComeBelowTheCopies() {
        let mine = song()
        var theirs = mine
        theirs.insert([Project.Track(name: "Choir")], below: 0)
        var project = mine
        project.add([mine.tracks[0].id, theirs.tracks[1].id], of: OtherProject(theirs, for: mine), replacing: false)
        XCTAssertEqual(project.tracks.map(\.name), ["Voice", "Voice 2", "Choir", "Piano"])
    }

    func testPlugInWithOtherSettings() {
        var mine = song()
        mine.tracks[0].effects = [Project.Effect(plugin: "AudioUnit:x", name: "X")]
        var theirs = mine
        theirs.tracks[0].effects[0].state = "other"
        var project = mine
        project.add([mine.tracks[0].id], of: OtherProject(theirs, for: mine), replacing: true)
        XCTAssertEqual(project.tracks[0].effects[0].state, "other")
        // So that it is loaded with them.
        XCTAssertNotEqual(project.tracks[0].effects[0].id, mine.tracks[0].effects[0].id)
    }
}
