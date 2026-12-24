// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class PartTests: XCTestCase {
    func testArguments() {
        var request = PartRequest(instrument: .bass, start: 4, length: 8.5, tempo: Tempo(bpm: 99.6, beats: 3, unit: 4), seed: 5)
        XCTAssertEqual(request.arguments, [
            "part", "--instrument", "bass", "--description", PartInstrument.bass.description,
            "--seed", "5", "--from", "4.0", "--length", "8.5", "--tempo", "100", "--beats", "3",
        ])
        request.description = " funky slap bass\n"
        request.key = Key(note: 3, minor: true)
        request.tempo.beats = 7
        XCTAssertEqual(request.arguments.dropFirst(3).prefix(2), ["--description", "funky slap bass"])
        XCTAssertEqual(request.arguments.suffix(2), ["--key", "Eb minor"])
        XCTAssertFalse(request.arguments.contains("--beats"), "the model does not know bars of seven")
    }

    func testLyricsAreForThoseWhoSing() {
        var request = PartRequest(instrument: .vocals, start: 0, length: 8, tempo: Tempo(), seed: 5)
        request.lyrics = "\nGel gidelim \n"
        request.language = "tr"
        XCTAssertEqual(request.arguments.suffix(4), ["--lyrics", "Gel gidelim", "--language", "tr"])
        request.instrument = .backingVocals
        XCTAssertEqual(request.arguments.prefix(3), ["part", "--instrument", "backing_vocals"])
        XCTAssertTrue(request.arguments.contains("--lyrics"))
        request.instrument = .bass
        XCTAssertFalse(request.arguments.contains("--lyrics"))
    }

    func testArgumentsOfASong() {
        var wish = SongWish(description: " slow blues \n", length: 60, seed: 3)
        XCTAssertEqual(wish.arguments, ["song", "--description", "slow blues", "--seed", "3", "--length", "60.0"])
        wish.lyrics = "\n[Verse]\nGel gidelim\n"
        wish.language = "tr"
        wish.tempo = Tempo(bpm: 92.4, beats: 3, unit: 4)
        wish.key = Key(note: 9, minor: true)
        XCTAssertEqual(wish.arguments.suffix(10), ["--lyrics", "[Verse]\nGel gidelim", "--language", "tr", "--tempo", "92", "--beats", "3", "--key", "A minor"])
        wish.description = ""
        XCTAssertEqual(wish.arguments[2], SongWish.Style.pop.description)
        XCTAssertEqual(Set(SongWish.Style.allCases.map(\.description)).count, SongWish.Style.allCases.count)
    }

    func testKeys() {
        XCTAssertEqual(Key.all.count, 24)
        XCTAssertEqual(Set(Key.all.map(\.text)).count, 24)
        XCTAssertEqual(Key.all.first?.text, "C major")
    }

    func testAttemptsAreTakes() throws {
        var project = Project()
        let files = (0..<3).map { project.addFile("/part \($0).wav", length: 8) }
        let id = try XCTUnwrap(project.addParts(files, name: "Bas", start: 4))
        XCTAssertEqual(project.tracks.map(\.name), ["Bas"])
        var clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual([clip.start, clip.length], [4, 8])
        XCTAssertEqual(clip.file, files[0].id)
        XCTAssertEqual([clip.takes.count, clip.take], [3, 0])
        project.stepTake(1, clips: [id])
        clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual(clip.file, files[1].id)
        XCTAssertEqual(clip.offset, 0)
        XCTAssertEqual(project.usedFiles.count, 3)

        XCTAssertNotNil(project.addParts([files[0]], name: "Bas", start: 0))
        XCTAssertEqual(project.tracks.last?.clips.first?.takes, [])
        XCTAssertNil(project.addParts([], name: "Bas", start: 0))
    }

    func testRewritingHearsWhatIsAround() {
        let make = { (passage: Range<Double>, length: Double) in
            PartRequest.rewriting(passage, songLength: length, instrument: .bass, tempo: Tempo(), seed: 1)
        }
        let middle = make(20..<24, 60)
        XCTAssertEqual([middle.start, middle.length], [4, 36])
        XCTAssertEqual(middle.arguments.suffix(4), ["--new-from", "20.0", "--new-length", "4.0"])
        let whole = make(0..<8, 8)
        XCTAssertEqual([whole.start, whole.length], [0, 8])
        let behind = make(6..<12, 8) // goes on after the end of the song
        XCTAssertEqual([behind.start, behind.length], [0, 12])
    }

    func testRewritingKeepsTheRest() throws {
        var project = Project()
        let song = project.addFile("/bass.wav", length: 60)
        project.addTrack(name: "Bas", file: song)
        let track = project.tracks[0].id, old = project.tracks[0].clips[0]
        let request = PartRequest.rewriting(20..<24, songLength: 60, instrument: .bass, tempo: Tempo(), seed: 1)
        let new = project.addFile("/new.wav", length: 36)
        let id = try XCTUnwrap(project.rewrite(request, on: track, with: new))
        let clips = project.tracks[0].clips
        XCTAssertEqual(clips.map(\.file), [song.id, new.id, song.id])
        XCTAssertEqual(clips.map(\.start), [0, 19.25, 24.75])
        XCTAssertEqual(clips.map(\.end), [19.25, 24.75, 60])
        // The same moment of the song on both sides of the cuts.
        XCTAssertEqual(clips.map(\.offset), [0, 15.25, 24.75])
        XCTAssertEqual(clips[1].id, id)
        XCTAssertTrue(clips.contains { $0.id == old.id })

        // The old sound of the passage is a take, and so is another new one.
        XCTAssertEqual([clips[1].takes.count, clips[1].take], [2, 1])
        let another = project.addFile("/another.wav", length: 36)
        let second = try XCTUnwrap(project.rewrite(request, on: track, with: another))
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 19.25, 24.75])
        XCTAssertEqual(project.clip(second)?.takes.count, 3)
        project.stepTake(-1, clips: [second])
        XCTAssertEqual(project.clip(second)?.file, new.id)
        XCTAssertEqual(project.clip(second)?.offset, 15.25)
        project.stepTake(-1, clips: [second])
        XCTAssertEqual(project.clip(second)?.file, song.id)
        XCTAssertEqual(project.clip(second)?.offset, 19.25, "as if nothing had been written")

        // With a level of its own the old clip would be heard differently.
        project.setGain({ _ in -6 }, clips: [second])
        XCTAssertEqual(project.rewrite(request, on: track, with: another).flatMap(project.clip)?.takes, [])

        let instrument = project.addTrack(name: "Piyano", instrument: Project.Effect(plugin: "x", name: "x"))
        XCTAssertNil(project.rewrite(request, on: instrument, with: new))
    }

    func testMixesForTheAI() {
        var project = Project()
        let file = project.addFile("/a.wav", length: 8)
        for name in ["A", "B"] { project.addTrack(name: name, file: file) }
        let (a, b, bus) = (project.tracks[0].id, project.tracks[1].id, project.addBus(name: "Bus"))
        project.setSend(from: a, to: bus, 0)
        for id in [a, bus, Project.masterID] {
            project.update(track: id) {
                ($0.volume, $0.pan) = (-6, 0.5)
                $0.effects = [Project.Effect(plugin: "x", name: "x")]
                $0.set(Automation(target: .volume, points: [.init(time: 0, value: -9)]))
            }
        }
        project.update(track: a) { $0.mute = true }
        project.update(track: b) { $0.solo = true }

        let dry = project.dry(a)
        for strip in [dry.tracks[0], dry.master] {
            XCTAssertEqual([strip.volume, strip.pan], [0, 0])
            XCTAssertFalse(strip.mute || strip.solo)
            XCTAssertTrue(strip.sends.isEmpty && strip.automation.isEmpty)
            XCTAssertEqual(strip.effects.map(\.on), [false], "it stays loaded")
        }
        XCTAssertTrue(dry.tracks[1].mute && dry.buses[0].mute)
        XCTAssertFalse(dry.tracks[1].solo)
        XCTAssertEqual(dry.effects.map(\.id), project.effects.map(\.id))

        let without = project.without(b)
        XCTAssertEqual(without.tracks.map(\.mute), [true, true])
        XCTAssertFalse(without.tracks[1].solo, "or nothing else would be heard")
        XCTAssertEqual(without.master, project.master)
    }
}
