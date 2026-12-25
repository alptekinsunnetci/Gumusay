// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SoundLibraryTests: XCTestCase {
    func testWhatANameSays() {
        for (name, bpm, key) in [
            ("Funk Drums 104bpm", 104, nil), ("bass_loop_120_F#m", nil, "F#m"), ("SO_120_BPM_piano_Ebmaj", 120, "Eb"), ("Loop 92.5 BPM (Bb minor)", 92.5, "Bbm"),
            ("I Am 128bpm Cmin", 128, "Cm"), ("Take A", nil, nil), ("Kick 01", nil, nil), ("Gm-Pad", nil, "Gm"), ("Bass 808", nil, nil), ("aman 90bpm", 90, nil),
            ("Strings C major", nil, "C"), ("999bpm", nil, nil), ("", nil, nil),
        ] as [(String, Double?, String?)] {
            let found = SoundName(name)
            XCTAssertEqual(found.bpm, bpm, name)
            XCTAssertEqual(found.key?.symbol, key, name)
        }
        // A number alone counts if the sound has whole bars at it: four bars of
        // 120 are 8 seconds.
        XCTAssertEqual(SoundName("Bass_120_Am", length: 8).bpm, 120)
        XCTAssertEqual(SoundName("Bass_120_Am", length: 8.004).bpm, 120)
        XCTAssertNil(SoundName("Bass_120_Am", length: 7.6).bpm)
        XCTAssertEqual(SoundName("Pack 90 Beat 100", length: 9.6).bpm, 100)
        XCTAssertNil(SoundName("Snare 100", length: 0.4).bpm)
    }

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sounds-\(UUID().uuidString)")
        for name in ["Loops/Drums/Break 90bpm.wav", "Loops/Drums/Ağır Aksak.aif", "Loops/Bass 2.wav", "Loops/Bass 10.wav", "Tune.MID", "read me.txt", ".hidden.wav"] {
            let file = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    func testSoundsInFolders() throws {
        let folder = try folder(), name = folder.lastPathComponent
        // The same folder twice, or one inside of another, adds nothing.
        let library = SoundLibrary(folders: [folder, folder.appendingPathComponent("Loops")])
        XCTAssertEqual(library.items.map(\.name), ["Tune", "Bass 2", "Bass 10", "Ağır Aksak", "Break 90bpm"])
        XCTAssertEqual(library.items.map(\.folder), [name, "\(name)/Loops", "\(name)/Loops", "\(name)/Loops/Drums", "\(name)/Loops/Drums"])
        XCTAssertEqual(library.items.map(\.isMidi), [true, false, false, false, false])
        XCTAssertFalse(library.isCut)
        XCTAssertEqual(library.search("drums").count, 2)
        XCTAssertEqual(library.search("90bpm DRUMS").map(\.name), ["Break 90bpm"])
        XCTAssertEqual(library.search("agir").map(\.name), ["Ağır Aksak"])
        XCTAssertEqual(library.search("  ").count, 5)
        XCTAssertTrue(library.search("drums bass").isEmpty)
        let cut = SoundLibrary(folders: [folder], most: 2)
        XCTAssertTrue(cut.isCut)
        XCTAssertEqual(cut.items.count, 2)
        XCTAssertTrue(SoundLibrary(folders: [folder], goesOn: { false }).items.isEmpty)
        XCTAssertTrue(SoundLibrary(folders: [folder.appendingPathComponent("gone")]).items.isEmpty)
    }

    func testSoundsOnTracks() throws {
        var project = Project()
        project.setTempo(Tempo(bpm: 90))
        let loop = Project.AudioFile(path: "/Loop 120bpm Am.wav", length: 8), name = SoundName("Loop 120bpm Am")
        let fit = SoundFit(name, tempo: true, key: Key(note: 0, minor: true))
        XCTAssertEqual(fit, SoundFit(bpm: 120, semitones: 3))
        XCTAssertEqual(SoundFit(name, tempo: false, key: nil), SoundFit())
        let first = try XCTUnwrap(project.addClip(loop, named: "Loop", on: nil, at: 4, fit: fit))
        let clip = try XCTUnwrap(project.clip(first))
        // Four bars, now slower.
        XCTAssertEqual(clip.length, 16 * 60 / 90, accuracy: 1e-9)
        XCTAssertEqual(clip.start, 4)
        XCTAssertEqual(clip.pitch, 3)
        XCTAssertEqual(clip.tempo, 120)
        XCTAssertEqual(project.tracks.map(\.name), ["Loop"])
        let track = project.tracks[0].id
        // Behind it on the same track, but not on top of it.
        project.addClip(loop, named: "Again", on: track, at: clip.end)
        XCTAssertEqual(project.tracks.map(\.clips.count), [2])
        project.addTrack(name: "Last", instrument: Project.Effect(plugin: "Gumusay:bass", name: "Bass"))
        project.addClip(loop, named: "Below", on: track, at: 5)
        XCTAssertEqual(project.tracks.map(\.name), ["Loop", "Below", "Last"])
        // One that plays notes takes no audio.
        project.addClip(loop, named: "End", on: project.tracks[2].id, at: 0)
        XCTAssertEqual(project.tracks.map(\.name), ["Loop", "Below", "Last", "End"])
        XCTAssertEqual(project.files.count, 1)
        // It goes on following the song.
        project.setTempo(Tempo(bpm: 120))
        XCTAssertEqual(project.clip(first)?.length ?? 0, 8, accuracy: 1e-9)
        XCTAssertEqual(project.clip(first)?.start ?? 0, 3, accuracy: 1e-9)
    }
}
