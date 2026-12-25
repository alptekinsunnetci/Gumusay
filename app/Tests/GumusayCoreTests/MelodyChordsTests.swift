// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class MelodyChordsTests: XCTestCase {
    /// "E4 E4 F4 G4:2" one after the other; a note lasts for a quarter if it
    /// does not say how many, and "-" is a rest.
    private func tones(_ text: String) -> [MelodyChords.Tone] {
        var tones: [MelodyChords.Tone] = [], at = 0.0
        for word in text.split(whereSeparator: { $0 == " " || $0 == "|" || $0 == "\n" }) {
            let parts = word.split(separator: ":"), length = parts.count > 1 ? Double(parts[1])! : 1
            if parts[0] != "-" {
                var name = String(parts[0])
                let octave = Int(String(name.removeLast()))!
                tones.append(.init(start: at, length: length, pitch: Key.notes.firstIndex(of: name)! + 12 * (octave + 1)))
            }
            at += length
        }
        return tones
    }

    private func chords(_ melody: String, bar: Double = 4, _ taste: MelodyChords.Taste = .simple, key: Key? = nil) throws -> String {
        let found = try XCTUnwrap(MelodyChords(tones(melody), bar: bar, key: key))
        return found.line(taste).text(in: found.key)
    }

    func testOdeToJoy() throws {
        let text = try chords("""
            E4 E4 F4 G4 | G4 F4 E4 D4 | C4 C4 D4 E4 | E4:1.5 D4:0.5 D4:2 |
            E4 E4 F4 G4 | G4 F4 E4 D4 | C4 C4 D4 E4 | D4:1.5 C4:0.5 C4:2
            """)
        let bars = text.components(separatedBy: " | ")
        XCTAssertEqual([bars[0], bars[2], bars[4], bars[7]], ["C", "C", "C", "C"])
    }

    func testTheKeyIsFound() throws {
        XCTAssertEqual(try XCTUnwrap(MelodyChords(tones("G4 G4 A4 B4 | B4 A4 G4 F#4 | E4 E4 F#4 G4 | A4:2 G4:2"), bar: 4)).key, Key(note: 7, minor: false))
        XCTAssertEqual(try XCTUnwrap(MelodyChords(tones("A4 C5:2 | D5 E5:1.5 F5:0.5 | E5 D5:2 | B4 G4:1.5 A4:0.5 | B4 C5:2 | A4 A4:1.5 Ab4:0.5 | A4:3"), bar: 3)).key, Key(note: 9, minor: true))
    }

    func testTastes() throws {
        let melody = "C5:2 B4 A4 | G4:3 E4 | A4:2 F4:2 | G4:4 | E4:2 A4 B4 | C5:3 A4 | D4:2 B4:2 | C5:4"
        let found = try XCTUnwrap(MelodyChords(tones(melody), bar: 4, key: Key(note: 0, minor: false)))
        XCTAssertTrue(found.line(.simple).bars.allSatisfy { $0.count == 1 })
        XCTAssertTrue(found.line(.jazzy).bars.joined().allSatisfy { $0.kind.notes.count == 4 })
        func minor(_ taste: MelodyChords.Taste) -> Int { found.line(taste).bars.joined().filter { $0.kind == .minor }.count }
        XCTAssertGreaterThan(minor(.darker), minor(.simple))
        XCTAssertEqual(found.line(.simple).bars.count, 8)
        XCTAssertGreaterThan(found.suggestions.count, 2)
        XCTAssertEqual(found.line(.simple).bars.last?.last?.root, 0)
    }

    func testAnyKeyIsTheSame() throws {
        let melody = tones("E4 E4 F4 G4 | G4 F4 E4 D4 | C4 C4 D4 E4 | E4:1.5 D4:0.5 D4:2")
        let first = try XCTUnwrap(MelodyChords(melody, bar: 4, key: Key(note: 0, minor: false)))
        for up in 1..<12 {
            let moved = melody.map { MelodyChords.Tone(start: $0.start, length: $0.length, pitch: $0.pitch + up) }
            let other = try XCTUnwrap(MelodyChords(moved, bar: 4, key: Key(note: up, minor: false)))
            for taste in MelodyChords.Taste.allCases { XCTAssertEqual(other.line(taste), first.line(taste).transposed(by: up)) }
        }
    }

    func testLittleAndMuch() throws {
        XCTAssertNil(MelodyChords([], bar: 4))
        XCTAssertEqual(try XCTUnwrap(MelodyChords(tones("C4"), bar: 4)).line(.simple).bars.count, 1)
        // Of a very long one the first part.
        let long = (0..<600).map { MelodyChords.Tone(start: Double($0), length: 1, pitch: 60 + [0, 4, 7, 5][$0 % 4]) }
        XCTAssertEqual(try XCTUnwrap(MelodyChords(long, bar: 4)).line(.lively).bars.count, ChordLine.longest)
        // A pause in the middle has a chord too.
        XCTAssertEqual(try XCTUnwrap(MelodyChords(tones("C4:4 | -:4 | -:4 | C4:4"), bar: 4)).line(.simple).bars.count, 4)
    }

    func testInAProject() throws {
        var project = Project() // a bar is two seconds
        let track = project.addTrack(name: "Lead", instrument: Project.Effect(plugin: "Gumusay:piano", name: "Piano"))
        // It leads with one beat to the bar at 4 s.
        let id = try XCTUnwrap(project.addClip(on: track, start: 2, length: 10))
        project.setNotes([Note(start: 3, length: 1, pitch: 67)] + tones("C5 E5 G5 E5 | F5:2 A5:2 | G5 D5 B4 D5 | C5:4").map {
            Note(start: 4 + $0.start, length: $0.length, pitch: $0.pitch)
        }, of: id)
        let clip = try XCTUnwrap(project.clip(id)), found = try XCTUnwrap(project.melody(of: clip))
        XCTAssertEqual(found.start, 4)
        XCTAssertEqual(found.chords.line(.simple).text(in: found.chords.key), "C | F | G | C")
        XCTAssertEqual(found.chords.with(Key(note: 9, minor: true)).key, Key(note: 9, minor: true))
        project.setNotes([], of: id)
        XCTAssertNil(project.melody(of: try XCTUnwrap(project.clip(id))))
    }

    func testAVoice() throws {
        var project = Project()
        let file = project.addFile("/voice.wav", length: 20)
        project.addTrack(name: "Voice", file: file, start: 1)
        project.trimClip(project.clips[0].id, .leading, to: 4) // three seconds into the file
        // A note for half a second each, a little late and out of tune.
        let sung = [60.3, 64.2, 67.3, 64.1, 65.2, 65.1, 69.3, 69.1, 67.2, 62.1, 59.2, 62.3, 60.2, 60.1, 60.2, 60.1]
        var keys: [Double?] = []
        for key in sung { keys += [Double?](repeating: nil, count: 4) + [Double?](repeating: key, count: 42) + [Double?](repeating: nil, count: 4) }
        let melody = PitchCorrection(SungPitch(keys: keys), scale: nil)
        let found = try XCTUnwrap(project.melody(of: project.clips[0], heard: (melody, 3)))
        XCTAssertEqual(found.start, 4)
        XCTAssertEqual(found.chords.line(.simple).text(in: found.chords.key), "C | F | G | C")
    }

    /// With the tunes of the Nottingham Music Database: SOUNDS=<a file .json that
    /// was made of it>. Every second tune was used to choose the weights, which
    /// TAIL=999 does again.
    func testTunes() throws {
        guard let path = ProcessInfo.processInfo.environment["SOUNDS"], path.hasSuffix(".json") else { throw XCTSkip("no tunes") }
        struct Tune: Decodable {
            let name: String, bar: Double, first: Double, melody: [[Double]]
            let chords: [Sung]
            struct Sung: Decodable {
                let start, end: Double, notes: [Int]
                init(from decoder: any Decoder) throws {
                    var values = try decoder.unkeyedContainer()
                    (start, end, notes) = (try values.decode(Double.self), try values.decode(Double.self), try values.decode([Int].self))
                }
            }
        }
        let tunes = try JSONDecoder().decode([Tune].self, from: Data(contentsOf: URL(filePath: path)))
        /// Of all beats with a chord: how many have the same root and third, and
        /// how many a chord that shares two notes with it.
        func measure(_ taste: MelodyChords.Taste, _ weights: MelodyChords.Weights, half: Int) -> (same: Double, near: Double, home: Double) {
            var (same, near, all, home, count) = (0, 0, 0, 0, 0)
            for (number, tune) in tunes.enumerated() where number % 2 == half {
                let melody = tune.melody.map { MelodyChords.Tone(start: $0[0] - tune.first, length: $0[1], pitch: Int($0[2])) }
                guard let found = MelodyChords(melody, bar: tune.bar) else { continue }
                let line = found.line(taste, weights)
                count += 1
                if let last = tune.chords.last, Set(last.notes).contains(found.key.note) { home += 1 }
                for chord in tune.chords {
                    var beat = chord.start - tune.first
                    while beat < chord.end - tune.first - 0.01 {
                        defer { beat += 1 }
                        let bar = Int((beat / tune.bar + 0.001).rounded(.down))
                        guard beat >= 0, bar < line.bars.count else { continue }
                        let own = line.bars[bar], mine = own[min(own.count - 1, Int((beat - Double(bar) * tune.bar) / tune.bar * Double(own.count) + 0.001))]
                        let notes = Set(mine.kind.notes.prefix(3).map { ($0 + mine.root) % 12 }), shared = notes.intersection(chord.notes).count
                        all += 1
                        if shared == 3 { same += 1 }
                        if shared >= 2 { near += 1 }
                    }
                }
            }
            return (Double(same) / Double(all), Double(near) / Double(all), Double(home) / Double(count))
        }
        var weights = MelodyChords.Weights()
        print("TUNES start", measure(.simple, weights, half: 0))
        // Better one after the other, as long as it helps.
        if ProcessInfo.processInfo.environment["TAIL"] == "999" {
            let paths: [(String, WritableKeyPath<MelodyChords.Weights, Double>)] = [("melody", \.melody), ("change", \.change), ("fifthDown", \.fifthDown), ("fifthUp", \.fifthUp), ("step", \.step), ("third", \.third), ("first", \.first), ("last", \.last), ("closing", \.closing)]
            var best = measure(.simple, weights, half: 0).same
            for size in [0.5, 0.2] {
                for (name, path) in paths {
                    for way in [size, -size] {
                        while true {
                            var next = weights
                            next[keyPath: path] += way * (name == "melody" ? 2 : 1)
                            let score = measure(.simple, next, half: 0).same
                            guard score > best + 0.0005 else { break }
                            (best, weights) = (score, next)
                            print("TUNES", name, next[keyPath: path], best)
                        }
                    }
                }
            }
        }
        for taste in MelodyChords.Taste.allCases { print("TUNES other half", taste, measure(taste, weights, half: 1)) }
        XCTAssertGreaterThan(measure(.simple, weights, half: 1).same, 0.5)
    }
}
