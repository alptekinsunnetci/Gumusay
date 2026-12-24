// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class TrackColorTests: XCTestCase {
    func testUsualColors() throws {
        let names: [(String, TrackColor)] = [
            ("Lead Vocals", .pink), ("Solist", .pink), ("Geri vokal", .purple), ("Kick", .orange), ("Bas gitar", .red), ("Akustik Gitar", .green), ("Bağlama", .green),
            ("Ud", .green), ("Keman", .yellow), ("Piyano", .teal), ("Kanal 1", .blue), ("Stüdyo", .blue),
        ]
        for (name, color) in names { XCTAssertEqual(Project.Track(name: name).shownColor, color, name) }
        var song = Project()
        let id = song.addTrack(name: "Track 1", instrument: Project.Effect(plugin: "Gumusay:warm-pad", name: "Warm Pad"))
        XCTAssertEqual(song.tracks[0].shownColor, .teal)
        song.update(track: id) { $0.color = .gray }
        XCTAssertEqual(song.tracks[0].shownColor, .gray)
        let text = String(decoding: try JSONEncoder().encode(song), as: UTF8.self)
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: Data(text.utf8)), song)
        // One of a later version.
        let later = text.replacingOccurrences(of: "\"gray\"", with: "\"gold\"")
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: Data(later.utf8)).tracks[0].shownColor, .teal)
    }

    func testNames() {
        func next(_ name: String, _ known: String...) -> String { Project.nextName(after: name, among: Set(known + [name])) }
        XCTAssertEqual(next("Gitar"), "Gitar 2")
        XCTAssertEqual(next("Gitar", "Gitar 2"), "Gitar 3")
        XCTAssertEqual(next("Gitar 2", "Gitar 3"), "Gitar 4")
        XCTAssertEqual(next("Take2"), "Take2 2")
        XCTAssertEqual(next("808"), "808 2")
        XCTAssertEqual(next("99999999999999999999 99999999999999999999"), "99999999999999999999 99999999999999999999 2")
    }

    func testDuplicate() throws {
        var song = Project()
        let bus = song.addBus(name: "Reverb")
        for name in ["Voice", "Pad"] { song.addTrack(name: name, file: song.addFile("/\(name).wav", length: 10)) }
        let voice = song.tracks[0].id, other = song.tracks[1].id
        song.setSend(from: other, to: bus, -12)
        song.update(track: other) { track in
            var ducker = Project.Effect(plugin: Plugin.ducker, name: "Ducker")
            (ducker.key, ducker.on) = (voice, false)
            track.effects = [ducker]
            (track.volume, track.pan, track.color) = (-6, 0.5, .green)
            track.set(Automation(target: .volume, points: [.init(time: 0, value: 0.2)]))
            track.set(Automation(target: .effect(ducker.id, parameter: "range"), points: [.init(time: 1, value: 0.4)]))
        }
        var old = song.tracks[1]
        old.effects[0].state = "range=-20" // as the engine has it now
        let id = try XCTUnwrap(song.duplicate(old, withClips: true))
        XCTAssertEqual(song.tracks.map(\.name), ["Voice", "Pad", "Pad 2"])
        let new = song.tracks[2]
        XCTAssertEqual(new.id, id)
        XCTAssertEqual([new.volume, new.pan], [-6, 0.5])
        XCTAssertEqual(new.color, .green)
        XCTAssertEqual(new.sends, old.sends)
        XCTAssertNotEqual(new.effects[0].id, old.effects[0].id)
        XCTAssertEqual(new.effects[0].state, "range=-20")
        XCTAssertEqual(new.effects[0].key, voice)
        XCTAssertFalse(new.effects[0].on)
        XCTAssertEqual(new.automation.map(\.target), [.volume, .effect(new.effects[0].id, parameter: "range")])
        XCTAssertNotEqual(new.clips[0].id, old.clips[0].id)
        XCTAssertEqual(new.clips[0].file, old.clips[0].file)
        song.duplicate(song.tracks[1], withClips: false)
        XCTAssertEqual(song.tracks.map(\.name), ["Voice", "Pad", "Pad 3", "Pad 2"])
        XCTAssertTrue(song.tracks[2].clips.isEmpty && song.tracks[2].automation.isEmpty && song.tracks[2].effects.count == 1)
    }
}
