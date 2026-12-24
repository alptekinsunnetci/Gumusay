// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SectionsTests: XCTestCase {
    /// 12 seconds of audio from 0 on, notes from 2 to 6, and three sections
    /// of 4 seconds, at 120 beats per minute.
    private func song() -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 12))
        let track = project.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano"))
        let clip = project.addClip(on: track, start: 2, length: 4)!
        project.setNotes([Note(start: 0, length: 1, pitch: 60), Note(start: 5, length: 1, pitch: 64)], of: clip)
        for (name, start) in [("Verse", 0.0), ("Chorus", 4), ("End", 8)] { project.addSection(name, at: start) }
        return project
    }

    private func row(_ project: Project, _ track: Int) -> [String] {
        project.tracks[track].clips.map { String(format: "%.4g+%.4g:%.4g", $0.start, $0.offset, $0.length) }
    }

    private func names(_ project: Project) -> [String] { project.sections.map { String(format: "%@ %.4g", $0.name, $0.start) } }

    func testMarks() throws {
        var project = song()
        XCTAssertNil(project.addSection("Again", at: 4.01), "one begins there")
        let bridge = try XCTUnwrap(project.addSection(at: 6))
        XCTAssertEqual(names(project)[2], "\(L("Bölüm %ld", 4)) 6")
        project.rename(section: bridge, to: "Bridge")
        project.moveSection(bridge, to: 20)
        XCTAssertEqual(names(project), ["Verse 0", "Chorus 4", "Bridge 7.95", "End 8"], "not beyond the next one")
        project.moveSection(bridge, to: 7)
        XCTAssertEqual(project.span(ofSection: bridge), 7..<8)
        XCTAssertEqual(project.span(ofSection: project.sections[3].id), 8..<12)
        XCTAssertEqual(project.section(at: 7.5)?.name, "Bridge")
        project.removeSection(bridge)
        XCTAssertEqual(names(project), ["Verse 0", "Chorus 4", "End 8"])
        XCTAssertEqual(row(project, 0), ["0+0:12"], "the music stays")
        XCTAssertFalse(project.isSameSong(as: song()))
        // It is written, and projects of older versions have none.
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)).sections, project.sections)
    }

    func testRepeatsASection() throws {
        var project = song()
        let new = try XCTUnwrap(project.duplicateSection(project.sections[1].id))
        XCTAssertEqual(names(project), ["Verse 0", "Chorus 4", "Chorus 8", "End 12"])
        XCTAssertEqual(project.sections[2].id, new)
        XCTAssertEqual(row(project, 0), ["0+0:8", "8+4:8"], "what still follows each other is not cut")
        XCTAssertEqual(row(project, 1), ["2+0:4", "8+2:2"])
        XCTAssertEqual(Set(project.clips.map(\.id)).count, 4, "copies are clips of their own")
        XCTAssertEqual(project.length, 16)
    }

    func testRemovesASectionWithItsMusic() {
        var project = song()
        let clip = project.tracks[0].clips[0].id
        project.cutSection(project.sections[1].id)
        XCTAssertEqual(names(project), ["Verse 0", "End 4"])
        XCTAssertEqual(row(project, 0), ["0+0:4", "4+8:4"])
        XCTAssertEqual(row(project, 1), ["2+0:2"])
        XCTAssertEqual(project.tracks[0].clips[0].id, clip)
        project.cutSection(project.sections[1].id)
        XCTAssertEqual(row(project, 0), ["0+0:4"])
        project.cutSection(project.sections[0].id)
        XCTAssertEqual(project.clips, [])
        XCTAssertEqual(project.sections, [])
    }

    func testLetsSectionsChangePlaces() {
        var project = song()
        let ids = project.sections.map(\.id)
        XCTAssertFalse(project.canMoveSection(ids[0], later: false))
        XCTAssertFalse(project.canMoveSection(ids[2], later: true))
        let before = project
        project.moveSection(ids[2], later: true)
        XCTAssertEqual(project, before)
        project.moveSection(ids[2], later: false)
        XCTAssertEqual(names(project), ["Verse 0", "End 4", "Chorus 8"])
        XCTAssertEqual(row(project, 0), ["0+0:4", "4+8:4", "8+4:4"])
        XCTAssertEqual(row(project, 1), ["2+0:2", "8+2:2"])
        project.moveSection(ids[0], later: true)
        XCTAssertEqual(names(project), ["End 0", "Verse 4", "Chorus 8"])
        XCTAssertEqual(row(project, 0), ["0+8:4", "4+0:4", "8+4:4"], "two clips stay two")
    }

    func testAutomationGoesAlong() throws {
        var project = song()
        let line = Automation(target: .volume, points: [.init(time: 0, value: 0), .init(time: 10, value: 1)])
        project.update(track: project.tracks[0].id) { $0.set(line) }
        project.duplicateSection(project.sections[0].id)
        var volume = try XCTUnwrap(project.tracks[0].automation(of: .volume))
        for (time, value) in [(0, 0), (3, 0.3), (3.9, 0.39), (4, 0), (7, 0.3), (8, 0.4), (13, 0.9), (14, 1), (20, 1)] as [(Double, Double)] {
            XCTAssertEqual(try XCTUnwrap(volume.value(at: time)), value, accuracy: 0.001, "at \(time)")
        }
        XCTAssertEqual(volume.points.count, 4, "no more than needed")
        project = song()
        project.update(track: Project.masterID) { $0.set(Automation(target: .volume, points: [.init(time: 5, value: 0.7)])) }
        project.cutSection(project.sections[0].id)
        volume = try XCTUnwrap(project.master.automation(of: .volume))
        XCTAssertEqual(volume.points, [.init(time: 1, value: 0.7)])
        project.cutSection(project.sections[0].id)
        XCTAssertEqual(project.master.automation(of: .volume)?.points.map(\.value), [0.7], "the level stays without its point")
    }

    func testFadesAndSpeed() {
        var project = song()
        project.fadeClip(project.tracks[0].clips[0].id, .leading, to: 1)
        project.fadeClip(project.tracks[0].clips[0].id, .trailing, to: 11)
        project.stretchClips([project.tracks[0].clips[0].id], speed: 0.5, pitch: 3, following: nil)
        XCTAssertEqual(project.length, 24)
        project.duplicateSection(project.sections[2].id)
        XCTAssertEqual(row(project, 0), ["0+0:24", "24+8:16"])
        XCTAssertEqual(project.tracks[0].clips.map(\.speed), [0.5, 0.5])
        XCTAssertEqual(project.tracks[0].clips.map { $0.fadeIn > 0 }, [true, false])
        XCTAssertEqual(project.tracks[0].clips.map { $0.fadeOut > 0 }, [true, true])
    }

    func testFollowTheTempo() {
        var project = song()
        project.setTempo(Tempo(bpm: 60))
        XCTAssertEqual(names(project), ["Verse 0", "Chorus 8", "End 16"], "in the bars of the notes")
        project = song()
        project.tracks.removeLast()
        project.setTempo(Tempo(bpm: 60))
        XCTAssertEqual(names(project), ["Verse 0", "Chorus 4", "End 8"], "where the audio stays")
        project.moveAudio(beats: 1)
        XCTAssertEqual(names(project), ["Verse 1", "Chorus 5", "End 9"])
    }

    func testOtherPrograms() throws {
        let project = song()
        let midi = try MidiFile(data: project.midiFile.data)
        XCTAssertEqual(midi.marks, [.init(time: 0, name: "Verse"), .init(time: 8, name: "Chorus"), .init(time: 16, name: "End")])
        var other = Project()
        other.add(midi, name: "Song") { _ in Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano") }
        XCTAssertEqual(names(other), names(project))
        other.add(midi, name: "Song") { _ in Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano") }
        XCTAssertEqual(other.sections.count, 3, "only in a new project")
    }
}
