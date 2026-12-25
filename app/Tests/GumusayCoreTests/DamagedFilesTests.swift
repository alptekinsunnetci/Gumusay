// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

/// Files that are damaged, or that another program filled with odd numbers,
/// must be refused or opened, but must not end the app. FUZZ=<count> tries
/// more of them, and FUZZ_LAST=<file> keeps the last one.
final class DamagedFilesTests: XCTestCase {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var x = state
            x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
            x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
            return x ^ (x >> 31)
        }
    }

    private let count = ProcessInfo.processInfo.environment["FUZZ"].flatMap { Int($0) } ?? 150

    private func keep(_ data: Data) {
        if let file = ProcessInfo.processInfo.environment["FUZZ_LAST"] { try? data.write(to: URL(filePath: file)) }
    }

    private static let odd = ["0", "-1", "1e300", "-1e300", "1e18", "9223372036854775807", "1e-300", "0.00001", "4096", "null", "true", "\"x\"", "[]", "{}", "NaN", ""]

    /// The text in pieces: every second one is a number that stands alone.
    private func pieces(_ text: String) -> [[UInt8]] {
        var pieces: [[UInt8]] = [[]], before = UInt8(ascii: " ")
        let bytes = [UInt8](text.utf8)
        var place = 0
        while place < bytes.count {
            let isNumber: (UInt8) -> Bool = { (48...57).contains($0) || $0 == 46 || $0 == 45 }
            if isNumber(bytes[place]), [32, 62, 58].contains(before) {
                let end = bytes[place...].firstIndex { !isNumber($0) } ?? bytes.count
                pieces += [Array(bytes[place..<end]), []]
                place = end
                before = 48
            } else {
                before = bytes[place]
                pieces[pieces.count - 1].append(before)
                place += 1
            }
        }
        return pieces
    }

    /// Puts odd numbers in the place of some.
    private func changed(_ pieces: [[UInt8]], _ dice: inout Dice) -> Data {
        var pieces = pieces
        for _ in 0..<Int.random(in: 1...4, using: &dice) where pieces.count > 2 {
            pieces[Int.random(in: 0..<pieces.count / 2, using: &dice) * 2 + 1] = Array(Self.odd.randomElement(using: &dice)!.utf8)
        }
        return Data(pieces.joined())
    }

    /// Changes, takes out and doubles some bytes.
    private func damaged(_ data: Data, _ dice: inout Dice) -> Data {
        var bytes = [UInt8](data)
        for _ in 0..<Int.random(in: 1...6, using: &dice) where bytes.count > 8 {
            let place = Int.random(in: 0..<bytes.count, using: &dice)
            switch Int.random(in: 0..<6, using: &dice) {
            case 0: bytes.removeSubrange(place..<min(bytes.count, place + Int.random(in: 1...40, using: &dice)))
            case 1: bytes.insert(contentsOf: bytes[place..<min(bytes.count, place + 20)], at: place)
            case 2: bytes[place] = [0, 0xFF, 0x7F, 0x80].randomElement(using: &dice)!
            case 3: bytes.removeLast(min(bytes.count - 1, Int.random(in: 1...bytes.count, using: &dice) / 4))
            default: bytes[place] = UInt8.random(in: 0...255, using: &dice)
            }
        }
        return Data(bytes)
    }

    private var steps = false

    private func step(_ name: String) {
        if steps { FileHandle.standardError.write(Data("\(Date()) \(name)\n".utf8)) }
    }

    /// What the app does with a project when it is opened, shown and exported.
    private func use(_ project: Project) {
        let map = project.tempoMap, end = min(project.length, 600)
        step("length \(project.length)")
        _ = map.lines(from: 0, to: end) { $0.beat }.count
        _ = (project.chordSpans.count, project.counted, project.foreignPlugins(of: []), project.heardTracks.count, project.takesHeard.count)
        step("midi")
        _ = project.midiFile.data
        step("score")
        _ = Score(project, tracks: project.tracks.map(\.id)).musicXML
        step("sheet")
        _ = SongSheet(project)
        _ = project.tags(name: "Song")
        for clip in project.clips {
            step("clip \(clip.start) \(clip.length) \(clip.offset)")
            _ = (project.origin(of: clip), clip.heardPart, project.melody(of: clip)?.chords.suggestions, project.groove(of: clip))
            _ = project.beatGrid(for: clip, step: .sixteenth, swing: 0.5).cells.count
        }
        step("split")
        var other = project
        other.splitClips(Set(other.clips.map(\.id)), at: end / 2)
        step("tempo")
        other.setTempo(Tempo(bpm: 90, beats: 3, unit: 4))
        step("save")
        _ = try? ProjectDocument(project: other).encoded()
        step("done")
    }

    private func song() -> Project {
        ExampleSong { role, wanted in Project.Effect(plugin: wanted.last ?? "", name: role.name) }.project
    }

    /// The song with two notes for a clip, so that every other number gets its turn.
    private func smallSong() -> Project {
        var project = song()
        for track in project.tracks {
            project.update(track: track.id) { track in
                for index in track.clips.indices { track.clips[index].notes = Array(track.clips[index].notes.prefix(2)) }
            }
        }
        return project
    }

    /// FUZZ_FILE=<project>: one file, with the time that each step takes.
    func testOneProject() throws {
        guard let file = ProcessInfo.processInfo.environment["FUZZ_FILE"] else { return }
        steps = true
        use(try ProjectDocument.decode(Data(contentsOf: URL(filePath: file))).project)
    }

    func testImpossibleNumbers() throws {
        var project = smallSong()
        XCTAssertNoThrow(try ProjectDocument.decode(ProjectDocument(project: project).encoded()))
        project.update(track: project.tracks[0].id) { $0.clips[0].notes[0].start = 1e18 }
        XCTAssertThrowsError(try ProjectDocument.decode(ProjectDocument(project: project).encoded())) {
            XCTAssertEqual($0 as? ProjectError, .unreadable)
        }
    }

    func testProjects() throws {
        var dice = Dice(state: 1), project = smallSong()
        project.loop = Loop(start: 2, end: 6, on: true)
        project.update(track: project.tracks[0].id) { $0.set(Automation(target: .volume, points: [.init(time: 1, value: 0.5), .init(time: 3, value: 0.7)])) }
        let text = String(decoding: try ProjectDocument(project: project).encoded(), as: UTF8.self)
        use(project)
        let parts = pieces(text)
        var opened = 0
        for _ in 0..<count {
            let data = changed(parts, &dice)
            keep(data)
            guard let project = try? ProjectDocument.decode(data).project else { continue }
            opened += 1
            use(project)
        }
        XCTAssertGreaterThan(opened, count / 10)
    }

    func testMusicXML() throws {
        var dice = Dice(state: 2), opened = 0
        let project = smallSong(), text = Score(project, tracks: project.tracks.map(\.id)).musicXML
        let parts = pieces(text)
        for number in 0..<count {
            _ = number
            var data = changed(parts, &dice)
            #if canImport(Darwin)
            // The reader of Linux's Foundation can't take every damage.
            if number % 4 == 0 { data = damaged(Data(text.utf8), &dice) }
            #endif
            keep(data)
            guard let score = try? ScoreFile(data) else { continue }
            opened += 1
            var project = Project()
            project.add(score, name: "A") { _ in Project.Effect(plugin: "Gumusay:piano", name: "Piano") }
            use(project)
        }
        XCTAssertGreaterThan(opened, count / 10)
    }

    func testDAWproject() throws {
        var dice = Dice(state: 5), opened = 0, project = smallSong()
        project.loop = Loop(start: 2, end: 6, on: true)
        project.update(track: project.tracks[0].id) { $0.set(Automation(target: .volume, points: [.init(time: 1, value: 0.5), .init(time: 3, value: 0.7)])) }
        let parts = pieces(DAWProject.xml(project, version: "1", audio: [:]).replacingOccurrences(of: "\"", with: " \" "))
        for _ in 0..<count {
            // The numbers are in quotation marks there.
            let data = Data(String(decoding: changed(parts, &dice), as: UTF8.self).replacingOccurrences(of: " \" ", with: "\"").utf8)
            keep(data)
            guard let read = try? DAWProject.read(data, instrument: { Project.Effect(plugin: "Gumusay:piano", name: $0) }, preset: { _ in nil }, audio: { _, _ in nil }) else { continue }
            opened += 1
            use(read.project)
        }
        XCTAssertGreaterThan(opened, count / 10)
    }

    func testMidi() throws {
        var dice = Dice(state: 3), opened = 0
        let file = smallSong().midiFile.data
        for _ in 0..<count {
            let data = damaged(file, &dice)
            keep(data)
            guard let midi = try? MidiFile(data: data) else { continue }
            opened += 1
            var project = Project()
            project.add(midi, name: "A") { _ in Project.Effect(plugin: "Gumusay:piano", name: "Piano") }
            use(project)
        }
        XCTAssertGreaterThan(opened, count / 10)
    }

    func testPicturesAndCrashes() {
        var dice = Dice(state: 4)
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xC4, 0, 6, 1, 2, 3, 4, 0xFF, 0xC0, 0, 17, 8, 2, 0, 3, 0, 3, 0, 0, 0, 0, 0, 0])
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 1, 0, 0, 0, 1, 0, 8, 6, 0, 0, 0])
        let crash = #"{"app_name":"Gumusay","timestamp":"2026-12-25 06:15:00.00 +0300","app_version":"1"}"# + "\n"
            + #"{"exception":{"type":"EXC","signal":"SIGSEGV"},"faultingThread":0,"usedImages":[{"name":"Gumusay"}],"threads":[{"frames":[{"imageIndex":0,"imageOffset":12,"symbol":"a"}]}]}"#
        let parts = pieces(crash)
        for _ in 0..<count * 20 {
            for data in [damaged(jpeg, &dice), damaged(png, &dice)] {
                keep(data)
                _ = PictureSize(data)
            }
            let data = Bool.random(using: &dice) ? damaged(Data(crash.utf8), &dice) : changed(parts, &dice)
            keep(data)
            _ = ProblemReport.Crash(data, name: "a.ips")
        }
    }
}
