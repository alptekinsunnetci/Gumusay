// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SongListenerTests: XCTestCase {
    /// Kick, snare, hi-hat and one chord in each bar, from a time on.
    private func song(bpm: Double, first: Double, bars: Int, rate: Double, chords: [[Int]], warp: (Double) -> Double = { $0 }) -> [Float] {
        let beat = 60 / bpm
        var sound = [Float](repeating: 0, count: Int((warp(first + Double(bars) * 4 * beat) + 0.5) * rate))
        var random = UInt32(1)
        func noise() -> Double {
            random = random &* 1_664_525 &+ 1_013_904_223
            return Double(random >> 8) / Double(1 << 23) - 1
        }
        func add(_ time: Double, _ length: Double, _ value: (Double) -> Double) {
            let start = Int((warp(time) * rate).rounded())
            for index in 0..<Int(length * rate) where start + index < sound.count { sound[start + index] += Float(value(Double(index) / rate)) }
        }
        for bar in 0..<bars {
            let begin = first + Double(4 * bar) * beat
            for number in 0..<4 {
                let time = begin + Double(number) * beat
                if number % 2 == 0 {
                    add(time, 0.2) { 0.8 * sin(2 * .pi * 55 * $0) * exp(-14 * $0) }
                } else {
                    add(time, 0.15) { 0.4 * noise() * exp(-25 * $0) }
                }
                for half in [0, 0.5] { add(time + half * beat, 0.03) { 0.1 * noise() * exp(-90 * $0) } }
            }
            for pitch in chords[bar % chords.count] {
                let hertz = 440 * pow(2, Double(pitch - 69) / 12)
                add(begin, 4 * beat - 0.02) { 0.08 * (sin(2 * .pi * hertz * $0) + 0.4 * sin(4 * .pi * hertz * $0)) * min(1, 200 * $0) }
            }
        }
        return sound
    }

    private func heard(_ sound: [Float], rate: Double) -> HeardSong {
        var listener = SongListener(rate: rate)
        for start in stride(from: 0, to: sound.count, by: 10_000) { listener.hear(sound[start..<min(sound.count, start + 10_000)]) }
        return listener.result()
    }

    func testFindsBarsInAPiece() throws {
        // The first beat of a piece says nothing about the chords before it.
        let rate = 22050.0
        for from in [0.0, 0.3, 0.5, 0.9, 1.3, 2.3] {
            let clicks = (0..<Int(15 * rate)).map { frame -> Float in
                let time = from + Double(frame) / rate, beat = (time / 0.6).rounded(.down), since = time - beat * 0.6
                let level = beat.truncatingRemainder(dividingBy: 4) == 0 ? 0.9 : 0.4
                return Float(level * sin(2 * .pi * 80 * since) * exp(-30 * since))
            }
            let tempo = try XCTUnwrap(heard(clicks, rate: rate).tempo)
            XCTAssertEqual(tempo.bpm, 100)
            XCTAssertEqual(tempo.firstBar, (from / 2.4).rounded(.up) * 2.4 - from, accuracy: 0.015, "\(from)")
        }
    }

    func testFindsTempoFirstBarAndKey() throws {
        // C, F, G, C, and A minor, D minor, E, A minor.
        let major = [[48, 64, 67], [53, 65, 69], [55, 62, 71], [48, 64, 67]], minor = [[45, 60, 64], [50, 62, 65], [52, 59, 68], [45, 60, 64]]
        for (bpm, first, rate, chords, key) in [(120.0, 0.0, 22050.0, major, Key(note: 0, minor: false)), (97, 0.31, 44100, minor, Key(note: 9, minor: true)),
                                                (134.5, 1.1, 24000, major, Key(note: 0, minor: false))] {
            let song = heard(song(bpm: bpm, first: first, bars: 12, rate: rate, chords: chords), rate: rate)
            let tempo = try XCTUnwrap(song.tempo)
            XCTAssertEqual(tempo.bpm, bpm, accuracy: 0.05)
            XCTAssertEqual(tempo.firstBar, first, accuracy: 0.012, "\(bpm)")
            XCTAssertTrue(tempo.isSteady)
            XCTAssertEqual(song.key, key)
            // One in each bar, the first and the last being the same.
            let names = key.minor ? ["Am", "Dm", "E", "Am"] : ["C", "F", "G", "C"], bar = 240 / bpm
            let wanted = (0..<12).filter { $0 == 0 || $0 % 4 != 0 }
            // The last one ends with the song.
            XCTAssertEqual(song.chords.map { $0.chord?.name() ?? "-" }, wanted.map { names[$0 % 4] } + ["-"])
            for (chord, number) in zip(song.chords, wanted) where number > 0 {
                XCTAssertEqual(chord.time, first + Double(number) * bar, accuracy: 0.03)
            }
        }
    }

    func testFollowsASongThatGetsFaster() throws {
        // From 100 to 125 beats per minute and back within a minute.
        func warp(_ time: Double) -> Double { time - 0.1 * 60 / (2 * .pi) * (1 - cos(2 * .pi * time / 60)) }
        let rate = 22050.0, bar = 2.4
        let song = heard(song(bpm: 100, first: 1, bars: 25, rate: rate, chords: [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]], warp: warp), rate: rate)
        let tempo = try XCTUnwrap(song.tempo)
        XCTAssertFalse(tempo.isSteady)
        XCTAssertGreaterThan(tempo.bars.count, 22)
        XCTAssertEqual(tempo.bars[0], tempo.firstBar)
        for heard in tempo.bars.dropFirst() {
            let nearest = (0...26).map { warp(1 + Double($0) * bar) }.min { abs($0 - heard) < abs($1 - heard) }!
            XCTAssertEqual(heard, nearest, accuracy: 0.03)
        }
        XCTAssertEqual(song.chords.compactMap { $0.chord?.name() }.prefix(8), ["Am", "F", "C", "G", "Am", "F", "C", "G"])

        var project = Project()
        project.addTrack(name: "Song", file: project.addFile("/song.wav", length: 60))
        let id = project.clips[0].id, notes = project.addTrack(name: "N", instrument: .init(plugin: "p", name: "p"))
        project.follow(tempo.bars, ofClip: id, bpm: tempo.bpm)
        let map = project.tempoMap, start = project.clips[0].start
        XCTAssertGreaterThan(map.parts.count, 3)
        for bar in tempo.bars { XCTAssertEqual(map.nearestBar(to: start + bar), start + bar, accuracy: 0.045) }
        XCTAssertNotNil(project.addClip(on: notes, start: 0, length: 4))
    }

    func testBarsOfAnotherTempo() {
        let tempo = HeardTempo(bpm: 100, firstBar: 1, isSteady: false, bars: [1, 3, 6, 8])
        XCTAssertEqual(tempo.bars(at: 100), [1, 3, 6, 8])
        XCTAssertEqual(tempo.bars(at: 50), [1, 6])
        XCTAssertEqual(tempo.bars(at: 200), [1, 2, 3, 4.5, 6, 7, 8])
        XCTAssertNil(tempo.bars(at: 90))
        XCTAssertNil(HeardTempo(bpm: 100, firstBar: 1, isSteady: true).bars(at: 100))
        XCTAssertEqual([-4, -1, 0, 2, 4, 5, 12, 16].map { tempo.place(ofBeat: $0, perBar: 4) }, [-1, 0.5, 1, 2, 3, 3.75, 8, 10])
    }

    func testTheGridTakesOverTheBars() {
        var project = Project()
        project.addTrack(name: "Song", file: project.addFile("/song.wav", length: 60), start: 0)
        let id = project.clips[0].id
        // Two bars of 2 seconds, then two of 3, and a last one of 2.
        project.follow([0.5, 2.5, 4.5, 7.5, 10.5, 12.5], ofClip: id, bpm: 120)
        XCTAssertEqual(project.clips[0].start, 1.5, accuracy: 1e-9)
        XCTAssertEqual(project.tempoMap.parts.map(\.bar), [0, 3, 5])
        XCTAssertEqual(project.tempoMap.parts.map(\.tempo.bpm), [120, 80, 120])
        for (part, time) in zip(project.tempoMap.parts, [0, 6, 12]) { XCTAssertEqual(part.time, Double(time), accuracy: 1e-9) }
        // A second time nothing changes.
        let before = project.tempoMap
        project.follow([0.5, 2.5, 4.5, 7.5, 10.5, 12.5], ofClip: id, bpm: 120)
        XCTAssertEqual(project.tempoMap, before)
    }

    func testMovesTheBarsOfASongByABeat() {
        var project = Project()
        project.addTrack(name: "Song", file: project.addFile("/song.wav", length: 40), start: 0)
        // Every bar takes a bit longer than the one before.
        var bars = [0.5]
        for bar in 0..<16 { bars.append(bars[bar] + 2 + 0.04 * Double(bar)) }
        project.follow(bars, ofClip: project.clips[0].id, bpm: 120)
        func beats(_ project: Project) -> [Double] {
            let map = project.tempoMap, start = project.clips[0].start
            return bars.dropFirst(2).map { time in
                let quarters = map.quarters(at: start + time) / 4
                return (quarters - quarters.rounded(.down)) * 4
            }
        }
        for beat in beats(project) { XCTAssertEqual(min(beat, 4 - beat), 0, accuracy: 0.06) }
        project.moveAudio(beats: 1)
        for beat in beats(project) { XCTAssertEqual(beat, 1, accuracy: 0.08) }
        project.moveAudio(beats: -1)
        for beat in beats(project) { XCTAssertEqual(min(beat, 4 - beat), 0, accuracy: 0.1) }
    }

    func testChordsOfAPadAreOnTheGridOfTheProject() {
        // Without drums the beat is hard to hear, but the project knows it.
        let rate = 22050.0, bar = 240 / 97.0
        var project = Project()
        project.setTempo(Tempo(bpm: 97))
        project.addTrack(name: "Pad", file: project.addFile("/a.wav", length: 9 * bar), start: 0.7 * bar)
        let grid = project.grid(in: project.clips[0])
        XCTAssertEqual(grid?.firstBar ?? 0, 0.3 * bar, accuracy: 0.000_1)
        var listener = SongListener(rate: rate)
        var pad = [Float](repeating: 0, count: Int(9 * bar * rate))
        for (number, chord) in [[45, 60, 64], [41, 60, 65], [48, 64, 67], [43, 59, 62]].enumerated() {
            for frame in Int((0.3 + Double(2 * number)) * bar * rate)..<Int((2.3 + Double(2 * number)) * bar * rate) {
                for pitch in chord { pad[frame] += Float(0.1 * sin(2 * .pi * 440 * pow(2, Double(pitch - 69) / 12) * Double(frame) / rate)) }
            }
        }
        listener.hear(pad)
        project.setChords(listener.result(grid: grid).chords, ofClip: project.clips[0].id)
        XCTAssertEqual(project.chords.map { "\($0.chord?.name() ?? "-") \(($0.start / bar * 1000).rounded() / 1000)" }, ["Am 1.0", "F 3.0", "C 5.0", "G 7.0", "- 9.0"])
        XCTAssertNil(Project().grid(in: project.clips[0]), "nobody has chosen its tempo")
    }

    func testDrumsHaveNoChords() {
        let rate = 22050.0
        XCTAssertEqual(heard(song(bpm: 110, first: 0, bars: 12, rate: rate, chords: [[]]), rate: rate).chords, [])
    }

    func testSilenceAndTooLittleHaveNoTempo() {
        XCTAssertEqual(heard([Float](repeating: 0, count: 200_000), rate: 22050), HeardSong(tempo: nil, key: nil))
        XCTAssertEqual(heard([], rate: 44100), HeardSong(tempo: nil, key: nil))
        XCTAssertNil(heard([0.5, -0.5], rate: 44100).tempo)
    }

    func testTheAudioGoesToTheGrid() {
        func project(start: Double) -> Project {
            var project = Project()
            let file = project.addFile("/song.wav", length: 100)
            project.addTrack(name: "Song", file: file, start: start)
            project.addTrack(name: "Again", file: file, start: start + 4)
            let track = project.addTrack(name: "Piano", instrument: Project.Effect(plugin: "x", name: ""))
            _ = project.addClip(on: track, start: 2, length: 2)
            project.tracks[0].set(Automation(target: .volume, points: [.init(time: 3, value: 1)]))
            return project
        }
        func starts(_ project: Project) -> [Double] { project.clips.map { ($0.start * 1000).rounded() / 1000 } }
        // Bars of 2 seconds. Without room before it, the song goes on to the next bar.
        var song = project(start: 0)
        song.alignAudio(barAt: 0.5)
        XCTAssertEqual(starts(song), [1.5, 5.5, 2])
        XCTAssertEqual(song.tracks[0].automation[0].points[0].time, 4.5, accuracy: 1e-9)
        song = project(start: 5)
        song.alignAudio(barAt: 5.5)
        XCTAssertEqual(starts(song), [3.5, 7.5, 2])
        // What cannot be heard does not count.
        song = project(start: 0)
        song.alignAudio(barAt: 0.015)
        song.alignAudio(barAt: 1.99)
        XCTAssertEqual(starts(song), [0, 4, 2])
        // Beat by beat, and once around.
        song.moveAudio(beats: -1)
        XCTAssertEqual(starts(song), [1.5, 5.5, 2])
        song.moveAudio(beats: 1)
        XCTAssertEqual(starts(song), [0, 4, 2])
        for _ in 0..<4 { song.moveAudio(beats: 1) }
        XCTAssertEqual(starts(song), [0, 4, 2])
    }

    func testTheKeyIsSaved() throws {
        var project = Project()
        XCTAssertNil(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)).key)
        project.key = Key(note: 9, minor: true)
        XCTAssertFalse(project.isSameSong(as: Project()))
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)).key?.symbol, "Am")
        XCTAssertEqual(try JSONDecoder().decode(Key.self, from: Data(#"{"note": -1, "minor": false}"#.utf8)), Key(note: 11, minor: false))
    }
}
