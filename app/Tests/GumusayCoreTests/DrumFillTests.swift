// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class DrumFillTests: XCTestCase {
    /// Four bars of kick and hi-hat, of 120 to the minute.
    private func drums(_ plugin: String = "Gumusay:drums", tempo: Tempo = Tempo()) -> Project {
        var project = Project()
        project.setTempo(tempo)
        let track = project.addTrack(name: "Beat", instrument: Project.Effect(plugin: plugin, name: "Kit"))
        let clip = project.addClip(on: track, start: 0, length: project.tempoMap.start(ofBar: 4))!
        let quarters = Int(4 * tempo.bar / tempo.quarter)
        var notes: [Note] = []
        for step in 0..<2 * quarters {
            let start = Double(step) / 2
            notes.append(Note(start: start, length: 0.25, pitch: 42))
            if step % 2 == 0 { notes.append(Note(start: start, length: 0.25, pitch: 36)) }
        }
        project.setNotes(notes, of: clip)
        return project
    }

    func testTheyAreWritten() {
        XCTAssertEqual(Set(DrumFill.all.map(\.id)).count, DrumFill.all.count)
        for fill in DrumFill.all {
            XCTAssertEqual(Set(fill.lines.values.map(\.count)), [fill.steps], fill.id)
            XCTAssertTrue(fill.steps <= 16 && fill.lines.values.allSatisfy { $0.allSatisfy { "Xxo.".contains($0) } }, fill.id)
        }
    }

    func testTakesThePlaceOfTheRhythm() throws {
        var project = drums()
        let clip = project.clips[0].id, before = project.clips[0].notes
        let bar = try XCTUnwrap(project.barForFill(in: clip, near: 2.3))
        XCTAssertEqual(bar, 2..<4)
        XCTAssertEqual(project.barForFill(in: clip, near: 90), 6..<8)
        XCTAssertTrue(project.add(DrumFill.all.first { $0.id == "snare" }!, to: clip, bar: bar))
        let notes = project.clips[0].notes
        // The second half of the second bar: from quarter 6 to 8.
        XCTAssertEqual(Set(notes.filter { $0.start < 6 }.map(\.id)), Set(before.filter { $0.start < 6 }.map(\.id)))
        XCTAssertEqual(notes.filter { $0.start >= 6 && $0.start < 8 && $0.pitch == 38 }.map(\.start), [6, 6.5, 6.75, 7, 7.25, 7.5, 7.75])
        XCTAssertEqual(notes.filter { $0.start >= 6 && $0.start < 8 && $0.pitch == 42 }, [])
        XCTAssertEqual(Set(notes.filter { $0.start == 8 }.map(\.pitch)), [36, 49], "a cymbal instead of the hi-hat")
        XCTAssertEqual(notes.filter { $0.start > 8 }.count, before.filter { $0.start > 8 }.count)
        // Once more changes nothing.
        let once = project
        project.add(DrumFill.all.first { $0.id == "snare" }!, to: clip, bar: bar)
        XCTAssertEqual(project.clips[0].notes.map(\.start).sorted(), once.clips[0].notes.map(\.start).sorted())
    }

    func testPlayedByHand() throws {
        var project = drums()
        let clip = project.clips[0].id
        project.setNotes(project.clips[0].notes.map { var note = $0; note.start = max(0, note.start - 0.03); return note }, of: clip)
        project.add(DrumFill.all.first { $0.id == "snare" }!, to: clip, bar: 0..<2)
        let notes = project.clips[0].notes
        XCTAssertEqual(notes.filter { $0.start > 3.9 && $0.start < 4.1 }.map(\.pitch).sorted(), [36, 49], "the kick on the next one stays")
        XCTAssertFalse(notes.contains { $0.start > 1.9 && $0.start < 1.99 }, "nothing twice where it begins")
    }

    func testAClipThatEndsALittleLate() throws {
        var project = drums()
        let clip = project.clips[0].id
        project.updateClips([clip]) { $0.length = 8.1 }
        XCTAssertEqual(project.barForFill(in: clip, near: 90), 6..<8)
        XCTAssertEqual(project.barForFill(in: clip, near: 8.05), 8..<10)
    }

    func testInShortBarsOnlyItsEnd() throws {
        var project = drums(tempo: Tempo(bpm: 120, beats: 3, unit: 8))
        let clip = project.clips[0].id
        project.add(DrumFill.all.first { $0.id == "rise" }!, to: clip, bar: try XCTUnwrap(project.barForFill(in: clip, near: 90)))
        let notes = project.clips[0].notes.filter { $0.start >= 4.5 }
        XCTAssertEqual(notes.filter { $0.pitch == 38 }.count, 6)
        XCTAssertTrue(notes.allSatisfy { $0.start < 6 })
    }

    func testTheLastBarAndAudio() throws {
        var project = drums("Gumusay:hand-drums")
        let fill = DrumFill.suited(to: project.tracks[0].instrument!, isLong: true)
        XCTAssertTrue(fill.isForHands)
        XCTAssertEqual(DrumFill.suited(to: Project.Effect(plugin: "GM:drums", name: ""), isLong: true).id, "toms")
        XCTAssertEqual(DrumFill.suited(to: Project.Effect(plugin: "Gumusay:deep-drums", name: ""), isLong: false).id, "snare")
        XCTAssertTrue(project.add(fill, to: project.clips[0].id, bar: 6..<8))
        XCTAssertFalse(project.clips[0].notes.contains { $0.pitch == 49 })
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 4))
        XCTAssertNil(project.barForFill(in: project.tracks[1].clips[0].id, near: 0))
        XCTAssertFalse(project.add(fill, to: project.tracks[1].clips[0].id, bar: 0..<2))
    }

    func testInASong() throws {
        var project = drums()
        let keys = project.addTrack(name: "Keys", instrument: Project.Effect(plugin: "Gumusay:electric-piano", name: "Keys"))
        _ = project.addClip(on: keys, start: 0, length: 8)
        var plan = try XCTUnwrap(SongPlan(project, form: SongForm.all.first { $0.id == "pop" }!))
        plan.pauses = false
        var bare = plan
        bare.fills = false
        XCTAssertTrue(plan.fills)
        var (with, without) = (project, project)
        with.build(plan)
        without.build(bare)
        func snares(_ project: Project) -> [Int] {
            let map = project.tempoMap
            return Array(Set(project.tracks[0].clips.flatMap { clip in clip.heardNotes(map).filter { $0.pitch == 38 }.map { map.bar(at: clip.start + $0.start) } })).sorted()
        }
        XCTAssertEqual(snares(without), [])
        // In the last bar of every part with drums, but not of the last part.
        let ends = plan.parts.indices.dropLast().filter { plan.parts[$0].tracks.contains(project.tracks[0].id) }.map { plan.parts[...$0].map(\.bars).reduce(0, +) - 1 }
        XCTAssertFalse(ends.isEmpty)
        XCTAssertEqual(snares(with), ends)
    }
}
