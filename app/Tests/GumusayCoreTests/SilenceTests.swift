// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class SilenceTests: XCTestCase {
    private let rate = 8000.0

    /// Tones at certain times in ten seconds of soft noise.
    private func recording(_ tones: [Range<Double>], noise: Double = 0.001) -> [Float] {
        var seed: UInt32 = 7
        return (0..<80_000).map { index -> Float in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let time = Double(index) / rate, hiss = noise * (Double(seed >> 8) / Double(1 << 23) - 1)
            let sounds = tones.contains { $0.contains(time) }
            return Float(hiss + (sounds ? 0.2 * sin(2 * Double.pi * 300 * time) : 0))
        }
    }

    func testFindsWhatIsPlayed() throws {
        let finder = SoundFinder([recording([1..<2, 2.2..<3, 5..<6.5])], rate: rate)
        XCTAssertEqual(finder.levels.count, 1000)
        let guess = try XCTUnwrap(finder.guess)
        XCTAssertGreaterThan(guess, -60)
        XCTAssertLessThan(guess, -30)
        let sounds = finder.sounds(above: guess)
        XCTAssertEqual(sounds.count, 2, "a short pause stays")
        for (sound, wanted) in zip(sounds, [0.95..<3.1, 4.95..<6.6]) {
            XCTAssertEqual(sound.lowerBound, wanted.lowerBound, accuracy: 0.011)
            XCTAssertEqual(sound.upperBound, wanted.upperBound, accuracy: 0.011)
        }
        XCTAssertEqual(finder.sounds(above: guess, pause: 0.02).count, 3)
        XCTAssertEqual(finder.sounds(above: -5), [])
        XCTAssertEqual(finder.sounds(above: -90).count, 1)
    }

    func testOneChannelIsEnough() throws {
        let finder = SoundFinder([recording([]), recording([4..<5])], rate: rate)
        XCTAssertEqual(finder.sounds(above: try XCTUnwrap(finder.guess)).count, 1)
    }

    func testNoSilence() {
        XCTAssertNil(SoundFinder([recording([0..<10])], rate: rate).guess)
        XCTAssertNil(SoundFinder([recording([])], rate: rate).guess)
        XCTAssertNil(SoundFinder([], rate: rate).guess)
        XCTAssertEqual(SoundFinder([], rate: rate).sounds(above: -40), [])
    }

    func testKeepsThePieces() throws {
        var project = Project()
        project.addTrack(name: "Voice", file: project.addFile("/voice.wav", length: 30))
        let id = project.tracks[0].clips[0].id
        project.trimClip(id, .leading, to: 10)
        project.fadeClip(id, .leading, to: 11)
        project.fadeClip(id, .trailing, to: 28)
        let kept = project.keep([9..<12, 15..<16, 20..<20.001, 25..<30], of: id)
        let clips = project.tracks[0].clips
        XCTAssertEqual(kept, Set(clips.map(\.id)))
        XCTAssertEqual(clips.map(\.start), [10, 15, 25])
        XCTAssertEqual(clips.map(\.offset), [10, 15, 25])
        XCTAssertEqual(clips.map(\.length), [2, 1, 5])
        XCTAssertEqual(clips.map(\.fadeIn), [1, 0.005, 0.005])
        XCTAssertEqual(clips.map(\.fadeOut), [0.02, 0.02, 2])
        XCTAssertEqual(clips[0].id, id)
        XCTAssertEqual(project.keep([1..<2], of: UUID()), [])
    }

    func testMirror() throws {
        var project = Project()
        project.addTrack(name: "Voice", file: project.addFile("/voice.wav", length: 30))
        let id = project.tracks[0].clips[0].id
        XCTAssertEqual(project.mirror(of: id), 0..<30)
        project.trimClip(id, .leading, to: 10)
        XCTAssertEqual(project.mirror(of: id), 10..<30, "there is nothing after it")
        project.trimClip(id, .trailing, to: 29.5)
        XCTAssertEqual(project.mirror(of: id), 9.5..<30)
        project.trimClip(id, .trailing, to: 20)
        XCTAssertEqual(project.mirror(of: id), 9..<21)
        // The new take plays the same part from the other end.
        let file = Project.AudioFile(path: "/reversed.wav", length: 12)
        project.addTake(file, to: id, startingAt: 9)
        let clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual([clip.start, clip.offset, clip.length], [10, 1, 10])
        XCTAssertNil(project.mirror(of: UUID()))
    }
}
