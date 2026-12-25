// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class SongPlanTests: XCTestCase {
    private func effect(_ name: String) -> Project.Effect { Project.Effect(plugin: "Gumusay:\(name)", name: name) }

    /// Four bars of drums, bass and chords, of 120 to the minute.
    private func band() -> Project {
        var project = Project()
        for (name, plugin, pitches) in [("Beat", "drums", [36]), ("Low", "synth-bass", [40]), ("Keys", "electric-piano", [60, 64, 67]), ("Tune", "pluck", [72])] {
            let track = project.addTrack(name: name, instrument: effect(plugin))
            let clip = project.addClip(on: track, start: 0, length: 8)!
            project.setNotes((0..<16).flatMap { beat in pitches.map { Note(start: Double(beat), length: 1, pitch: $0) } }, of: clip)
        }
        project.loop = Loop(start: 0, end: 8, on: true)
        return project
    }

    private func form(_ id: String) -> SongForm { SongForm.all.first { $0.id == id }! }
    private func names(_ plan: SongPlan) -> [[String]] { plan.parts.map { part in plan.tracks.filter { part.tracks.contains($0.id) }.map(\.name) } }

    func testWhoPlaysWhere() throws {
        let plan = try XCTUnwrap(SongPlan(band(), form: form("pop")))
        XCTAssertEqual(plan.tracks.map(\.role), [.drums, .bass, .chords, .lead])
        XCTAssertEqual(plan.loopBars, 4)
        XCTAssertEqual(plan.parts.map(\.bars), [4, 8, 8, 8, 8, 8, 8, 4])
        let all = ["Beat", "Low", "Keys", "Tune"]
        XCTAssertEqual(names(plan), [["Keys"], ["Beat", "Low", "Keys"], all, all, all, ["Keys", "Tune"], all, ["Low", "Keys"]])
        XCTAssertEqual(plan.length(in: band()), 112)
        for form in SongForm.all {
            for count in 1...4 {
                var project = band()
                project.tracks = Array(project.tracks.prefix(count))
                let plan = try XCTUnwrap(SongPlan(project, form: form))
                XCTAssertTrue(plan.parts.allSatisfy { !$0.tracks.isEmpty })
                XCTAssertTrue(plan.parts.contains { $0.tracks.count == count })
            }
        }
    }

    func testLengthsFitTheLoop() throws {
        var project = band()
        project.loop = Loop(start: 0, end: 6, on: false) // three bars
        XCTAssertEqual(try XCTUnwrap(SongPlan(project, form: form("pop"))).parts.map(\.bars).prefix(3), [3, 9, 9])
        project.loop = Loop(start: 0.1, end: 2.1, on: false)
        XCTAssertEqual(try XCTUnwrap(SongPlan(project, form: form("short"))).loop, 0..<2)
        project.loop = nil
        let plan = try XCTUnwrap(SongPlan(project, form: form("pop")))
        XCTAssertEqual(plan.loop, 0..<8)
        project.tracks = []
        XCTAssertNil(SongPlan(project, form: form("pop")))
    }

    func testWhatIsMutedPlaysNowhere() throws {
        var project = band()
        project.update(track: project.tracks[2].id) { $0.mute = true }
        project.updateClips([project.tracks[3].clips[0].id]) { $0.mute = true }
        XCTAssertEqual(try XCTUnwrap(SongPlan(project, form: form("pop"))).tracks.map(\.name), ["Beat", "Low"])
        for track in project.tracks { project.update(track: track.id) { $0.mute = true } }
        XCTAssertNil(SongPlan(project, form: form("pop")))
    }

    func testAnEndThatIsALittleLong() throws {
        var project = band()
        for clip in project.clips { project.updateClips([clip.id]) { $0.length = 8.05 } }
        project.build(try XCTUnwrap(SongPlan(project, form: form("pop"))))
        XCTAssertEqual(project.length, 112, accuracy: 0.001)
        XCTAssertEqual(project.sections.count, 8)
        // Other music behind the loop stays.
        project = band()
        for clip in project.clips { project.updateClips([clip.id]) { $0.length = 10 } }
        project.build(try XCTUnwrap(SongPlan(project, form: form("pop"))))
        XCTAssertEqual(project.length, 114, accuracy: 0.001)
    }

    func testTheFilmAndTheWords() throws {
        var project = band()
        project.setVideo(path: "/v.mov", length: 30)
        let singer = project.addTrack(name: "Vocals", instrument: effect("pluck"))
        _ = project.addClip(on: singer, start: 0, length: 8)
        project.setLyrics(text: "One\nTwo")
        let film = project.video, plan = try XCTUnwrap(SongPlan(project, form: form("pop")))
        project.build(plan)
        XCTAssertEqual(project.video, film)
        var place = 0.0
        for part in plan.parts {
            let end = place + 2 * Double(part.bars)
            XCTAssertEqual(project.lyrics.contains { $0.start >= place && $0.start < end }, part.tracks.contains(singer), part.name)
            place = end
        }
        XCTAssertFalse(plan.parts.allSatisfy { $0.tracks.contains(singer) })
    }

    func testALongLoop() throws {
        var project = band()
        for clip in project.clips { project.updateClips([clip.id]) { $0.length = 32 } }
        project.loop = Loop(start: 0, end: 32, on: true) // 16 bars
        let plan = try XCTUnwrap(SongPlan(project, form: form("pop")))
        XCTAssertEqual(plan.parts.map(\.bars).prefix(3), [4, 16, 16])
        project.build(plan)
        XCTAssertEqual(project.sections.map(\.start).prefix(3), [0, 8, 40])
    }

    func testBuilds() throws {
        var project = band()
        // Something is behind the loop and before it.
        project.arrange([8..<12, 0..<Double.infinity])
        project.loop = Loop(start: 4, end: 12, on: true)
        let after = try XCTUnwrap(project.addClip(on: project.tracks[0].id, start: 14, length: 2))
        var plan = try XCTUnwrap(SongPlan(project, form: form("short")))
        XCTAssertEqual(plan.parts.map(\.bars), [2, 8, 2])
        XCTAssertEqual(names(plan), [["Keys", "Tune"], ["Beat", "Low", "Keys", "Tune"], ["Low", "Keys"]])
        plan.parts[2].name = "End"
        project.build(plan)
        // 4 to 8, 8 to 24, 24 to 28, and then what came after 12.
        XCTAssertEqual(project.sections.map(\.start), [4, 8, 24, 28])
        XCTAssertEqual(project.sections[2].name, "End")
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [8, 16, 30])
        XCTAssertEqual(project.tracks[0].clips.map(\.end), [16, 24, 32])
        XCTAssertEqual(project.tracks[0].clips.last?.id, after)
        XCTAssertEqual(project.tracks[2].clips.map(\.start), [4, 8, 16, 24])
        XCTAssertEqual(project.tracks[2].clips.map(\.end), [7.5, 16, 24, 28], "silent for a beat before all of them play")
        XCTAssertEqual(project.tracks[3].clips.map(\.end), [7.5, 16, 24])
        XCTAssertEqual(Set(project.clips.map(\.id)).count, project.clips.count)
        XCTAssertEqual(project.loop?.on, false)
        XCTAssertEqual(project.length, 32)
    }

    func testRolesByTheirNotes() {
        var project = Project()
        for (name, together) in [("One", false), ("Two", true)] {
            let track = project.addTrack(name: name, instrument: effect("pluck")), clip = project.addClip(on: track, start: 0, length: 8)!
            project.setNotes((0..<8).flatMap { beat in (together ? [60, 64] : [60]).map { Note(start: Double(beat), length: 1, pitch: $0) } }, of: clip)
        }
        project.addTrack(name: "Vokal", file: project.addFile("/a.wav", length: 8))
        XCTAssertEqual(project.tracks.map(SongPlan.role), [.lead, .chords, .voice])
    }
}
