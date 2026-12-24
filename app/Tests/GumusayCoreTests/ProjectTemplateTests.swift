// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ProjectTemplateTests: XCTestCase {
    func testEachHasWhatItSays() throws {
        XCTAssertEqual(ProjectTemplate.all.map(\.id), ["song", "band", "beat", "turkish", "podcast"])
        for template in ProjectTemplate.all {
            let project = template.project
            XCTAssertGreaterThan(project.tracks.count, 1, template.id)
            for effect in project.strips.flatMap(\.effects) {
                XCTAssertFalse(effect.state.isEmpty, "\(template.id): no settings for \(effect.plugin)")
                XCTAssertFalse(effect.name.isEmpty)
                if let key = effect.key { XCTAssertTrue(project.tracks.contains { $0.id == key }) }
            }
            for track in project.tracks where track.instrument != nil { XCTAssertFalse(track.instrument!.name.isEmpty, "\(template.id): \(track.name)") }
            XCTAssertEqual(Set(project.tracks.map(\.name)).count, project.tracks.count)
            XCTAssertEqual(project.master.effects.map(\.plugin), ["Gumusay:limiter"])
            // It can be written and read.
            let data = try ProjectDocument(project: project).encoded()
            XCTAssertEqual(try ProjectDocument.decode(data).project, project)
            XCTAssertNotEqual(template.project.tracks.map(\.id), project.tracks.map(\.id))
        }
    }

    func testRhythms() throws {
        func project(_ id: String) throws -> Project { try XCTUnwrap(ProjectTemplate.all.first { $0.id == id }).project }
        let beat = try project("beat")
        XCTAssertEqual(beat.tempo.bpm, 90)
        XCTAssertEqual(beat.length, 8 * 4 * 60 / 90, accuracy: 1e-6)
        XCTAssertGreaterThan(beat.clips[0].notes.count, 50)
        XCTAssertEqual(beat.tracks[1].effects[0].key, beat.tracks[0].id)
        let turkish = try project("turkish")
        XCTAssertEqual(turkish.intonation?.makam?.id, "hicaz")
        XCTAssertEqual(turkish.intonation?.tonic, 9)
        XCTAssertEqual([turkish.tempo.beats, turkish.tempo.unit], [Rhythm.all.first { $0.id == "duyek" }!.beats, Rhythm.all.first { $0.id == "duyek" }!.unit])
        XCTAssertTrue(try project("song").clips.isEmpty)
    }

    func testOnesOwn() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sound = folder.appending(path: "Ses.wav"), song = folder.appending(path: "Song.wav")
        try Data("sound".utf8).write(to: sound)
        try Data("song".utf8).write(to: song)
        var project = try XCTUnwrap(ProjectTemplate.all.first { $0.id == "beat" }).project
        let file = project.addFile(sound.path, length: 1)
        project.addTrack(name: "Song", file: project.addFile(song.path, length: 20))
        project.setLyrics(text: "la la")
        var sampler = Project.Effect(plugin: "Gumusay:sampler", name: "S")
        sampler.sample = Project.Sample(file: file.id, offset: 0, length: 1, pads: nil)
        _ = project.addTrack(name: "Sampler", instrument: sampler)

        let store = TemplateStore(folder: folder.appending(path: "Templates"))
        XCTAssertTrue(store.all.isEmpty)
        try store.save(project, named: "Benim/şablonum", current: nil)
        try store.save(project, named: "A", current: nil)
        XCTAssertEqual(store.all.map(\.name), ["A", "Benim şablonum"])
        let new = try store.all[1].read()
        XCTAssertTrue(new.clips.isEmpty && new.lyrics.isEmpty)
        XCTAssertEqual(new.tracks.map(\.name), project.tracks.map(\.name))
        XCTAssertEqual(new.tracks.map(\.effects), project.tracks.map(\.effects))
        XCTAssertEqual(new.buses, project.buses)
        XCTAssertEqual(new.tempo, project.tempo)
        // Only the sound of the sampler came along; and once more from there.
        XCTAssertEqual(new.usedFiles.map { try? Data(contentsOf: $0.url) }, [Data("sound".utf8)])
        try store.save(new, named: "Benim şablonum", current: nil)
        XCTAssertEqual(try store.all[1].read().usedFiles.map { try? Data(contentsOf: $0.url) }, [Data("sound".utf8)])
        XCTAssertEqual(store.all.count, 2)
    }

    func testNames() {
        XCTAssertEqual(TemplateStore.fileName(" ..a/b:c "), "a b c")
        XCTAssertEqual(TemplateStore.fileName("/"), "")
    }
}
