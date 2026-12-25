// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class HeardBeatTests: XCTestCase {
    private let rate = 44_100.0

    /// "b", "t" and "s": a low tone that falls, a burst with some tone in it,
    /// and a short hiss.
    private func sound(_ beat: String, step: Double = 0.25) -> [Float] {
        var random = SystemRandom(seed: 5), sound = [Float](repeating: 0, count: Int(Double(beat.count) * step * rate) + 22_050)
        for (index, letter) in beat.enumerated() where letter != "." {
            let begin = Int(Double(index) * step * rate) + 4410
            var phase = 0.0, last = 0.0, slow = 0.0
            for frame in 0..<Int(0.15 * rate) {
                let time = Double(frame) / rate, noise = Double.random(in: -1...1, using: &random)
                switch letter {
                case "b":
                    phase += 2 * .pi * (60 + 120 * exp(-time * 40)) / rate
                    sound[begin + frame] = Float(0.6 * sin(phase) * exp(-time * 22))
                case "t":
                    slow += 0.35 * (noise - slow)
                    sound[begin + frame] = Float(0.7 * slow * exp(-time * 28) + 0.15 * sin(2 * .pi * 210 * time) * exp(-time * 30))
                default:
                    sound[begin + frame] = Float(0.12 * (noise - last) * exp(-time * 70))
                    last = noise
                }
            }
        }
        return sound
    }

    /// The same numbers at every run.
    private struct SystemRandom: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    func testTellsThemApart() throws {
        let text = "b.s.t.s.b.bst.s.b.s.t.s.b.bst.ss"
        let beat = try HeardBeat(sound(text), rate: rate)
        XCTAssertEqual(beat.hits.count, text.filter { $0 != "." }.count)
        let drums = beat.played.map(\.drum), wanted = text.compactMap { ["b": 36, "t": 38, "s": 42][$0] }
        XCTAssertEqual(drums, wanted)
        for (hit, place) in zip(beat.hits, text.indices.filter { text[$0] != "." }) {
            XCTAssertEqual(hit.time, Double(text.distance(from: text.startIndex, to: place)) * 0.25 + 0.1, accuracy: 0.012)
        }
        XCTAssertEqual(Set(beat.groups.flatMap(\.hits)), Set(beat.hits.indices))
        XCTAssertTrue(beat.groups.allSatisfy { $0.hits.contains($0.example) })
    }

    func testNothingToHear() throws {
        let beat = try HeardBeat([Float](repeating: 0, count: 44_100), rate: rate)
        XCTAssertTrue(beat.groups.isEmpty && beat.played.isEmpty)
        XCTAssertEqual(try HeardBeat([], rate: rate).hits, [])
        // One hit alone.
        XCTAssertEqual(try HeardBeat(sound("b"), rate: rate).played.map(\.drum), [36])
    }

    private func beat(_ times: [Double], levels: [Double]? = nil) -> HeardBeat {
        HeardBeat(hits: times.map { PlayedHit(time: $0, strength: 1) }, groups: [
            .init(id: 0, hits: Array(times.indices.filter { $0 % 2 == 0 }), example: 0, drum: 36),
            .init(id: 1, hits: Array(times.indices.filter { $0 % 2 == 1 }), example: 1, drum: 38),
        ], levels: levels ?? times.map { _ in -10 })
    }

    func testNotes() throws {
        var project = Project() // of 120 to the minute
        let file = project.addFile("/a/Beat.wav", length: 10)
        project.addTrack(name: "Beat", file: file)
        let clip = project.clips[0].id
        project.moveClips([clip], by: 1, tracks: 0)
        var beat = beat([0.02, 0.49, 1.03, 1.12, 1.14, 9.99], levels: [-10, -10, -10, -4, -30, -10])
        XCTAssertTrue(project.isInTime(self.beat([0.02, 0.49, 1.01, 1.26]), in: clip))
        XCTAssertFalse(project.isInTime(self.beat([0.05, 0.31, 0.57, 0.82]), in: clip))
        let track = try XCTUnwrap(project.addBeat(beat, from: clip, name: "Drums", instrument: Project.Effect(plugin: "Gumusay:drums", name: "Kit"), grid: 0.25))
        XCTAssertEqual(project.tracks.map(\.name), ["Beat", "Drums"])
        XCTAssertEqual(project.tracks[1].id, track)
        let notes = project.tracks[1].clips[0].notes
        XCTAssertEqual(notes.map(\.start), [0, 1, 2, 2.25, 2.25])
        XCTAssertEqual(notes.map(\.pitch), [36, 38, 36, 38, 36])
        XCTAssertEqual(notes.map(\.velocity), [100, 100, 100, 115, 50])
        XCTAssertEqual(project.tracks[1].clips[0].start, 1)
        XCTAssertTrue(project.clip(clip)!.mute)
        // Where they were played, and without the snare.
        beat.groups[1].drum = nil
        XCTAssertEqual(project.notes(of: beat, in: clip, grid: nil).map { ($0.start * 100).rounded() / 100 }, [0.04, 2.06, 2.28])
        beat.groups[0].drum = nil
        XCTAssertNil(project.addBeat(beat, from: clip, name: "", instrument: Project.Effect(plugin: "Gumusay:drums", name: ""), grid: nil))
    }

    /// With recordings of people who are not in the repository: a folder of
    /// .f32 files of 44.1 kHz, each with a .txt of "time drum".
    func testRecordings() throws {
        guard let folder = ProcessInfo.processInfo.environment["BEATS"] else { throw XCTSkip("no recordings") }
        var found = 0, wanted = 0, right = 0, best = 0, matched = 0, groups = 0, files = 0
        for name in try FileManager.default.contentsOfDirectory(atPath: folder).sorted() where name.hasSuffix(".txt") {
            let lines = try String(contentsOfFile: "\(folder)/\(name)", encoding: .utf8).split(separator: "\n").map { $0.split(separator: " ") }
            let written = lines.map { (time: Double($0[0])!, drum: Int($0[1])!) }
            let data = try Data(contentsOf: URL(filePath: "\(folder)/\(name.dropLast(4)).f32"))
            let beat = try HeardBeat(data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }, rate: 44_100)
            found += beat.hits.count
            wanted += written.count
            groups += beat.groups.count
            files += 1
            var left = written
            let loudest = beat.levels.max() ?? 0, strongest = beat.hits.map(\.strength).max() ?? 1
            for (index, hit) in beat.hits.enumerated() {
                print("LEVEL", written.contains { abs($0.time - hit.time) < 0.05 } ? 1 : 0, Int(beat.levels[index] - loudest), Int(1000 * hit.strength / strongest), Int(1000 * (hit.time - (index > 0 ? beat.hits[index - 1].time : -1))), index > 0 ? Int(beat.levels[index] - beat.levels[index - 1]) : 0)
            }
            for group in beat.groups {
                var counts: [Int: Int] = [:]
                for hit in group.hits {
                    guard let place = left.indices.min(by: { abs(left[$0].time - beat.hits[hit].time) < abs(left[$1].time - beat.hits[hit].time) }), abs(left[place].time - beat.hits[hit].time) < 0.05 else { continue }
                    let drum = min(left.remove(at: place).drum, 42)
                    matched += 1
                    counts[drum, default: 0] += 1
                    if drum == min(group.drum ?? 0, 42) { right += 1 }
                }
                best += counts.values.max() ?? 0
            }
        }
        print("BEATS \(files) files, \(wanted) hits, \(found) found, \(matched) of them real, \(right) with the right drum, \(best) if the groups are named by hand, \(Double(groups) / Double(files)) groups")
    }
}
