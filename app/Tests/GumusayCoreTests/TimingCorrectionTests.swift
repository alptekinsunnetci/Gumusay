// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class TimingCorrectionTests: XCTestCase {
    private static let rate = 44_100.0

    /// Drums that are hit at these times, over a low tone that goes on.
    private static func drums(_ hits: [Double], length: Double, tone: Double = 0.02) -> [Float] {
        var seed: UInt32 = 7
        var samples = (0..<Int(length * rate)).map { index -> Float in
            let time = Double(index) / rate
            return Float(tone * min(1, time * 3) * sin(2 * Double.pi * 55 * time))
        }
        for (number, hit) in hits.enumerated() {
            let from = Int((hit * rate).rounded())
            for index in 0..<Int(0.3 * rate) where from + index < samples.count {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let time = Double(index) / rate, noise = Double(seed >> 8) / Double(1 << 24) - 0.5
                let skin = sin(2 * Double.pi * (number % 2 == 0 ? 90 : 190) * time) * exp(-time * 18)
                samples[from + index] += Float(0.4 * skin + 0.5 * noise * exp(-time * 45))
            }
        }
        return samples
    }

    /// At 120 beats, eighth notes that are missed by up to 24 ms.
    private static let late = [0.012, -0.02, 0.024, 0.0, -0.015, 0.018, -0.022, 0.009, -0.01, 0.02, 0.005, -0.018]
    private static let played = late.enumerated().map { 0.5 + Double($0.offset) * 0.25 + $0.element }
    private let map = TempoMap(Tempo(bpm: 120))

    func testFindsHits() throws {
        let hits = try PlayedHit.all(in: Self.drums(Self.played, length: 4, tone: 0), rate: Self.rate)
        XCTAssertEqual(hits.count, Self.played.count)
        for (hit, time) in zip(hits, Self.played) { XCTAssertEqual(hit.time, time, accuracy: 0.003) }
        XCTAssertEqual(try PlayedHit.all(in: [], rate: 44_100), [])
        XCTAssertEqual(try PlayedHit.all(in: [Float](repeating: 0, count: 88_200), rate: 44_100), [])
        XCTAssertThrowsError(try PlayedHit.all(in: Self.drums([1], length: 2), rate: 44_100) { _ in throw CancellationError() })
    }

    func testMovesThemToTheGrid() throws {
        // The beginning of the tone is one as well.
        let samples = Self.drums(Self.played, length: 4), hits = try PlayedHit.all(in: samples, rate: Self.rate).filter { $0.time > 0.4 }
        var correction = TimingCorrection(hits, map: map)
        XCTAssertEqual(correction.grid, .eighth)
        XCTAssertTrue(correction.fits)
        XCTAssertEqual(correction.unevenness, Self.late.reduce(0) { $0 + abs($1) } / Double(Self.late.count), accuracy: 0.002)
        for (index, target) in correction.targets.enumerated() { XCTAssertEqual(target, 0.5 + Double(index) * 0.25, accuracy: 1e-6) }

        let result = try HitMover.moved([samples, samples.map { $0 / 2 }], rate: Self.rate, hits: Array(zip(hits.map(\.time), correction.targets)))
        XCTAssertEqual(result.map(\.count), [samples.count, samples.count])
        let after = try PlayedHit.all(in: result[0], rate: Self.rate).filter { $0.time > 0.4 }
        XCTAssertEqual(after.count, Self.played.count, "none is lost or heard twice")
        for (index, hit) in after.enumerated() { XCTAssertEqual(hit.time, 0.5 + Double(index) * 0.25, accuracy: 0.003) }
        for index in stride(from: 0, to: samples.count, by: 101) { XCTAssertEqual(result[1][index], result[0][index] / 2, accuracy: 1e-5) }
        // Every attack sample by sample.
        for (hit, target) in zip(hits, correction.targets) {
            let from = Int((hit.time * Self.rate).rounded()), to = Int((target * Self.rate).rounded())
            XCTAssertEqual(Array(result[0][to..<to + 1000]), Array(samples[from..<from + 1000]))
        }
        // The tone does not click where the sound was cut.
        func bend(_ x: ArraySlice<Float>) -> Float { zip(x, x.dropFirst()).map { abs($0 - $1) }.max() ?? 0 }
        XCTAssertLessThan(bend(result[0][..<Int(0.45 * Self.rate)]), 0.001)
        XCTAssertLessThan(bend(result[0][Int(3.75 * Self.rate)...]), 0.001)

        correction.strength = 0.5
        for (hit, target) in zip(hits, correction.targets) { XCTAssertEqual(target - hit.time, 0.5 * ((target / 0.25).rounded() * 0.25 - hit.time), accuracy: 1e-6) }
        correction.strength = 0
        XCTAssertEqual(try HitMover.moved([samples], rate: Self.rate, hits: Array(zip(hits.map(\.time), correction.targets)))[0], samples)
    }

    /// Far more than anyone would want.
    func testLongWays() throws {
        let played = [0.5, 0.7, 0.8, 1.5, 1.56, 2.2], targets = [0.6, 0.65, 1.1, 1.2, 1.3, 2.5]
        let samples = Self.drums(played, length: 3)
        let result = try HitMover.moved([samples], rate: Self.rate, hits: Array(zip(played, targets)))[0]
        XCTAssertEqual(result.count, samples.count)
        XCTAssertTrue(result.allSatisfy { $0.isFinite && abs($0) < 1.5 })
        for target in [0.65, 1.1, 1.2, 1.3, 2.5] {
            XCTAssertTrue(try PlayedHit.all(in: result, rate: Self.rate).contains { abs($0.time - target) < 0.004 }, "\(target)")
        }
        // Outside of the recording, backwards, and twice the same.
        for hits in [[(from: -1.0, to: 0.2), (0.5, 9)], [(from: 0.7, to: 0.8), (0.5, 0.9)], [(from: 0.5, to: 0.4), (0.5, 0.45)]] {
            XCTAssertEqual(try HitMover.moved([samples], rate: Self.rate, hits: hits)[0].count, samples.count)
        }
        XCTAssertEqual(try HitMover.moved([], rate: Self.rate, hits: [(0, 1)]), [])
    }

    private func correction(_ hits: [(Double, Double)], bpm: Double = 120, heard: Range<Double> = 0..<100, grid: TimingCorrection.Grid? = nil) -> TimingCorrection {
        TimingCorrection(hits.map { PlayedHit(time: $0.0, strength: $0.1) }, map: TempoMap(Tempo(bpm: bpm)), heard: heard, grid: grid)
    }

    func testFindsTheGrid() {
        func grid(_ step: Double) -> TimingCorrection.Grid {
            let hits = (0..<40).map { index -> (Double, Double) in
                let line = Double(index) * step * 0.5
                return (line + Self.late[index % 12] / 2, 1)
            }
            return correction(hits).grid
        }
        XCTAssertEqual(grid(1), .quarter)
        XCTAssertEqual(grid(1.0 / 2), .eighth)
        XCTAssertEqual(grid(1.0 / 3), .triplet)
        XCTAssertEqual(grid(1.0 / 4), .sixteenth)
        // A shuffle: the first and the last of three.
        let beats = (0..<20).map { Double($0) * 0.5 }
        let shuffle = beats.flatMap { beat -> [(Double, Double)] in [(beat, 1), (beat + 0.335, 0.5)] }
        XCTAssertEqual(correction(shuffle).grid, .triplet)
        let other = (0..<60).map { index -> (Double, Double) in (Double(index) * 0.297, 1) }
        XCTAssertFalse(correction(other).fits)
        XCTAssertTrue(correction([]).fits)
    }

    func testSomeGoAlong() {
        // A flam: the quiet stroke stays as far before the loud one.
        let flam = correction([(0.02, 1), (0.48, 0.2), (0.51, 1), (1.0, 1)], grid: .quarter)
        XCTAssertEqual(flam.lines, [0, nil, 0.5, 1])
        XCTAssertEqual(flam.targets[1], 0.48 - 0.0106, accuracy: 0.001)
        // Between two lines, in the middle of both.
        let between = correction([(0.02, 1), (0.26, 1), (0.5, 1)], grid: .quarter)
        XCTAssertEqual(between.lines, [0, nil, 0.5])
        XCTAssertEqual(between.targets[1], 0.25, accuracy: 0.001)
    }

    func testStaysInTheClip() {
        // What is around it does not move, and nothing goes over the end.
        let edges = correction([(0.97, 1), (1.02, 1), (1.48, 1), (1.99, 1), (2.03, 1)], heard: 1..<2, grid: .quarter)
        XCTAssertEqual(edges.count, 3)
        XCTAssertEqual(edges.lines, [nil, 1, 1.5, nil, nil])
        XCTAssertEqual(edges.targets[0], 0.97)
        XCTAssertEqual(edges.targets[4], 2.03)
        XCTAssertLessThan(edges.targets[3], 2.02)
    }

    func testFollowsTheTempo() {
        var project = Project()
        project.tempo = Tempo(bpm: 120)
        project.setTempo(Tempo(bpm: 60), at: 2)
        let hits = [1.52, 2.03, 2.96, 3.55].map { PlayedHit(time: $0, strength: 1) }
        XCTAssertEqual(TimingCorrection(hits, map: project.tempoMap, grid: .eighth).targets.map { ($0 * 100).rounded() / 100 }, [1.5, 2, 3, 3.5])
    }

    func testTogether() {
        let one = [PlayedHit(time: 1, strength: 1), .init(time: 2, strength: 0.2)], other = [PlayedHit(time: 1.004, strength: 0.4), .init(time: 2.006, strength: 1), .init(time: 3, strength: 1)]
        XCTAssertEqual(TimingCorrection.together([one, other]).map(\.time), [1, 2.006, 3])
    }

    // MARK: In the project

    func testClipBeginsWithItsHit() throws {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/drums.wav", length: 12))
        let id = project.tracks[0].clips[0].id
        project.splitClips([id], at: 4.02)
        let second = project.tracks[0].clips[1].id
        // The copy has a second more than the clip on both sides.
        project.addTake(Project.AudioFile(path: "/copy.wav", length: 9.98), to: second, startingAt: 3.02)
        project.openStart(of: second, to: 4)
        XCTAssertEqual(try XCTUnwrap(project.clip(second)).start, 4.02, accuracy: 1e-9, "the clip before it is in the way")
        project.trimClip(id, .trailing, to: 3.99)
        project.openStart(of: second, to: 3.98)
        let clip = try XCTUnwrap(project.clip(second))
        XCTAssertEqual(clip.start, 3.99, accuracy: 1e-9)
        XCTAssertEqual(clip.offset, 0.97, accuracy: 1e-9)
        XCTAssertEqual(clip.end, 12, accuracy: 1e-9)
        project.openStart(of: second, to: 5)
        XCTAssertEqual(project.clip(second), clip)
    }

    /// A file that begins with a hit: its copy begins before it.
    func testCopyBeginsBeforeTheFile() throws {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/loop.wav", length: 4), start: 2.01)
        let id = project.tracks[0].clips[0].id
        project.addTake(Project.AudioFile(path: "/copy.wav", length: 6), to: id, startingAt: -1)
        project.openStart(of: id, to: 1.994)
        let clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual([clip.start, clip.offset, clip.end].map { ($0 * 1000).rounded() }, [1994, 984, 6010])
        project.chooseTake(0, clips: [id])
        let old = try XCTUnwrap(project.clip(id))
        XCTAssertEqual([old.start, old.offset, old.end].map { ($0 * 1000).rounded() }, [2010, 0, 6010])
    }
}
