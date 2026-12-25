// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

/// Projects that earlier versions have written must open with all they contain.
/// Every file in Earlier/ was written by the code of the version in its name;
/// scripts/earlier-projects.sh makes them.
final class EarlierProjectsTests: XCTestCase {
    private let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Earlier")

    private func id(_ number: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012X", number + 0x100))! }

    /// A project that uses everything a project can keep. What is new in the
    /// format belongs here; `testEverythingIsUsed` says if it is missing.
    private var everything: Project {
        var song = Project()
        for (number, name, length) in [(1, "voice.wav", 40.0), (2, "second.wav", 40), (3, "kick.wav", 2), (4, "frozen.wav", 60), (5, "film.mov", 90)] {
            song.addFile(Project.AudioFile(id: id(number), path: "/Audio/\(name)", length: length))
        }
        var room = Project.Track(id: id(10), name: "Room")
        room.effects = [Project.Effect(id: id(11), plugin: "gumusay:reverb", name: "Reverb")]
        song.addBus(room)

        var voice = Project.Track(id: id(20), name: "Voice")
        (voice.volume, voice.pan, voice.mute, voice.solo) = (-3.5, -0.25, true, true)
        (voice.input, voice.color) = (Project.Input(channel: 2, channels: 2), .pink)
        (voice.sends, voice.folder) = ([Project.Send(bus: id(10), level: -12)], id(60))
        var clip = Project.Clip(id: id(21), file: id(1), start: 4, offset: 1.5, length: 12, mute: true)
        (clip.gain, clip.fadeIn, clip.fadeOut, clip.speed, clip.pitch, clip.tempo) = (2.5, 0.5, 0.75, 1.25, -2, 96)
        (clip.takes, clip.take) = ([Project.Clip.Take(file: id(2), origin: 0.5), Project.Clip.Take(file: id(1), origin: 1)], 1)
        voice.clips = [clip]
        var squeeze = Project.Effect(id: id(22), plugin: "gumusay:compressor", name: "Compressor")
        (squeeze.state, squeeze.key, squeeze.on) = ("threshold=-20;ratio=4", id(30), false)
        voice.effects = [squeeze]
        voice.set(Automation(target: .volume, points: [.init(time: 0, value: 0.5), .init(time: 8, value: 0.75)]))
        voice.set(Automation(target: .pan, points: [.init(time: 2, value: 0.25)]))
        voice.set(Automation(target: .effect(id(22), parameter: "threshold"), points: [.init(time: 3, value: 0.5)]))

        var drums = Project.Track(id: id(30), name: "Drums")
        var sampler = Project.Effect(id: id(31), plugin: "gumusay:sampler", name: "Sampler")
        sampler.sample = Project.Sample(file: id(3), offset: 0.25, length: 1.5, pads: [0.25, 0.5, 1])
        drums.instrument = sampler
        drums.frozen = id(4)
        drums.folder = id(60)
        let notes = [Note(id: id(40), start: 0, length: 0.5, pitch: 36, velocity: 110), Note(id: id(41), start: 1, length: 0.25, pitch: 38, velocity: 64)]
        let controls = [Control(.sustain, at: 0, 127), Control(.bend, at: 1.5, 9000)]
        var beat = Project.Clip(id: id(32), notes: notes, controls: controls, start: 2, length: 8)
        beat.takes = [Project.Clip.Take(file: nil, notes: notes, controls: controls, origin: 0.5), Project.Clip.Take(file: nil, notes: [notes[0]], origin: 0)]
        drums.clips = [beat]

        song.tracks = [voice, drums]
        song.folders = [Project.Folder(id: id(60), name: "Band")]
        song.folders[0].isClosed = true
        song.tempo = Tempo(bpm: 96, beats: 9, unit: 8)
        song.tempoChanges = [TempoChange(bar: 8, tempo: Tempo(bpm: 104.5, beats: 4, unit: 4))]
        song.key = Key(note: 9, minor: true)
        song.intonation = Intonation(Makam.all[1], tonic: 9)
        song.loop = Loop(start: 2, end: 10, on: true)
        song.sections = [Project.Section(id: id(70), name: "Verse", start: 0), Project.Section(id: id(71), name: "Chorus", start: 16)]
        song.chords = [Project.ChordMark(id: id(72), chord: Chord("Am"), start: 0), Project.ChordMark(id: id(73), chord: Chord("F"), start: 5)]
        song.lyrics = [Project.LyricLine(id: id(74), words: [.init(text: "Gümüş", start: 4), .init(text: "ay", start: 5)], end: 6)]
        song.knobs = [KnobLink(knob: Knob(channel: 1, number: 7), target: .volume(id(20))), KnobLink(knob: Knob(channel: 2, number: 10), target: .pan(id(20))),
                      KnobLink(knob: Knob(channel: 1, number: 20), target: .send(id(20), to: id(10))), KnobLink(knob: Knob(channel: 1, number: 21), target: .mute(id(20))),
                      KnobLink(knob: Knob(channel: 1, number: 22), target: .solo(id(20))),
                      KnobLink(knob: Knob(channel: 1, number: 23), target: .effect(id(22), parameter: "threshold"))]
        song.barGroups = [BarGroups([2, 2, 2, 3], unit: 8)]
        song.video = Project.Video(file: id(5), pieces: [.init(start: 0, offset: 3, length: 60)])
        var remark = Project.Remark(id: id(80), text: "Louder here", start: 12, isDone: true)
        remark.changed = Date(timeIntervalSinceReferenceDate: 800_000_000)
        song.remarks = [remark]
        (song.details.title, song.details.artist, song.details.album) = ("Song", "Demo", "Album")
        (song.details.year, song.details.genre, song.details.withLyrics) = ("2026", "Pop", false)
        // The beginning of a PNG of 600 × 600.
        song.details.cover = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 2, 0x58, 0, 0, 2, 0x58, 8, 2, 0, 0, 0])
        return song
    }

    /// Whatever a project can keep has another value than usual somewhere.
    func testEverythingIsUsed() {
        var used: [String: Bool] = [:]
        func look(_ value: Any) {
            let mirror = Mirror(reflecting: value)
            if mirror.displayStyle == .optional || mirror.displayStyle == .collection {
                for child in mirror.children { look(child.value) }
            } else if mirror.displayStyle == .struct, String(reflecting: type(of: value)).hasPrefix("GumusayCore.") {
                for child in mirror.children {
                    guard let label = child.label else { continue }
                    let inner = Mirror(reflecting: child.value), text = String(describing: child.value)
                    let isUsual = [.optional, .collection, .set].contains(inner.displayStyle) ? inner.children.isEmpty : text.isEmpty
                    let name = "\(type(of: value)).\(label)"
                    used[name] = used[name, default: false] || !isUsual
                    look(child.value)
                }
            }
        }
        look(everything)
        XCTAssertGreaterThan(used.count, 80)
        XCTAssertEqual(used.filter { !$0.value }.keys.sorted(), [], "add these to `everything`")
    }

    func testEverythingIsKept() throws {
        let data = try ProjectDocument(project: everything).encoded()
        if let file = ProcessInfo.processInfo.environment["EARLIER_OUT"] { try data.write(to: URL(filePath: file)) }
        let opened = try ProjectDocument.decode(data).project
        XCTAssertEqual(try missing(from: data, in: opened), [])
        XCTAssertTrue(opened == everything)
    }

    /// What is in a file and not in the project.
    private func missing(from data: Data, in project: Project) throws -> [String] {
        let now = try JSONSerialization.jsonObject(with: ProjectDocument(project: project).encoded()) as? [String: Any]
        let then = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return missing(try XCTUnwrap(then["project"]), in: now?["project"], at: "")
    }

    /// Where the first of two has something that the second has not.
    private func missing(_ old: Any, in new: Any?, at place: String) -> [String] {
        switch old {
        case let old as [String: Any]:
            guard let new = new as? [String: Any] else { return [place] }
            return old.keys.sorted().flatMap { missing(old[$0]!, in: new[$0], at: "\(place).\($0)") }
        case let old as [Int] where place.hasSuffix(".notes"): // of a makam, in any order
            return Set(old) == (new as? [Int]).map(Set.init) ? [] : [place]
        case let old as [Any]:
            guard let new = new as? [Any], new.count == old.count else { return [place] }
            return old.indices.flatMap { missing(old[$0], in: new[$0], at: "\(place)[\($0)]") }
        case let old as NSNumber:
            guard let new = new as? NSNumber else { return [place] }
            return abs(old.doubleValue - new.doubleValue) < 1e-9 ? [] : ["\(place): \(old), now \(new)"]
        default:
            return "\(old)" == new.map { "\($0)" } ? [] : ["\(place): \(old), now \(new.map { "\($0)" } ?? "nothing")"]
        }
    }

    func testEarlierVersions() throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 5)
        for file in files {
            let data = try Data(contentsOf: file), name = file.lastPathComponent
            let project = try ProjectDocument.decode(data).project
            XCTAssertEqual(project.tracks.map(\.name), ["Voice", "Drums"], name)
            XCTAssertEqual(try missing(from: data, in: project), [], name)
        }
    }
}
