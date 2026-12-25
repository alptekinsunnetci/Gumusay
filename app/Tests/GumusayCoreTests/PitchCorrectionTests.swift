// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class PitchCorrectionTests: XCTestCase {
    private static let rate = 22_050.0

    /// A voice that sings "ah" on these keys, each for 0.6 seconds with a
    /// pause of 0.1 after it.
    private static func voice(_ keys: [Double], vibrato: Double = 0) -> [Float] {
        let vowel: [(middle: Double, width: Double, level: Double)] = [(700, 110, 1), (1200, 130, 0.6), (2600, 200, 0.25)]
        let long = 0.7, count = Int(Double(keys.count) * long * rate)
        var phase = 0.0, samples: [Float] = []
        samples.reserveCapacity(count)
        for index in 0..<count {
            let time = Double(index) / rate, note = min(keys.count - 1, Int(time / long)), at = time - Double(note) * long
            let key = keys[note] + vibrato * sin(2 * Double.pi * 5.5 * time)
            let hertz = SungPitch.frequency(ofKey: key)
            phase += hertz / rate
            var sound = 0.0
            if at < 0.6 {
                for harmonic in 1..<Int(5000 / hertz) {
                    let number = Double(harmonic)
                    var color = 0.02
                    for part in vowel {
                        let far = (number * hertz - part.middle) / part.width
                        color += part.level / (1 + far * far)
                    }
                    sound += color / number.squareRoot() * sin(2 * Double.pi * number * phase)
                }
            }
            let fade = min(1, at * 20, max(0, (0.6 - at) * 20))
            samples.append(Float(0.2 * sound * fade))
        }
        return samples
    }

    private static let sung = [57.3, 59.65, 64.2, 62.4]

    func testFindsWhatWasSung() throws {
        let pitch = try SungPitch(Self.voice(Self.sung), rate: Self.rate)
        for (note, key) in Self.sung.enumerated() {
            let middle = Int((Double(note) * 0.7 + 0.3) / SungPitch.step)
            for place in middle - 15...middle + 15 { XCTAssertEqual(try XCTUnwrap(pitch.keys[place]), key, accuracy: 0.03) }
        }
        XCTAssertNil(pitch.keys[66], "the pause")
        let notes = PitchCorrection(pitch, scale: nil).notes
        XCTAssertEqual(notes.count, 4)
        for (note, key) in zip(notes, Self.sung) { XCTAssertEqual(note.key, key, accuracy: 0.03) }
    }

    func testNothingInSilenceAndNoise() throws {
        XCTAssertTrue(try SungPitch([], rate: 44_100).keys.isEmpty)
        XCTAssertTrue(try SungPitch([Float](repeating: 0, count: 100), rate: 44_100).keys.allSatisfy { $0 == nil })
        XCTAssertTrue(try SungPitch([Float](repeating: 0, count: 44_100), rate: 44_100).keys.allSatisfy { $0 == nil })
        var seed: UInt32 = 1
        let noise = (0..<44_100).map { _ -> Float in seed = seed &* 1_664_525 &+ 1_013_904_223; return Float(seed >> 8) / Float(1 << 24) - 0.5 }
        XCTAssertLessThan(try SungPitch(noise, rate: 44_100).keys.filter { $0 != nil }.count, 5)
    }

    func testStopsWhenAsked() {
        XCTAssertThrowsError(try SungPitch(Self.voice([60]), rate: Self.rate) { _ in throw CancellationError() })
    }

    /// One note of a second, at this key.
    private func one(_ key: Double, scale: Key? = nil, transposed: Double = 0) -> PitchCorrection {
        PitchCorrection(SungPitch(keys: [Double?](repeating: key, count: 100)), scale: scale, transposed: transposed)
    }

    private func target(_ key: Double, scale: Key? = nil, transposed: Double = 0) -> Int? {
        let correction = one(key, scale: scale, transposed: transposed)
        return correction.notes.first.map { correction.target(of: $0) }
    }

    func testTargets() {
        XCTAssertEqual(target(60.4), 60)
        XCTAssertEqual(target(61.2), 61)
        let major = Key(note: 0, minor: false), minor = Key(note: 9, minor: true)
        XCTAssertEqual(target(61.2, scale: major), 62)
        XCTAssertEqual(target(60.9, scale: major), 60)
        XCTAssertEqual(target(67.9, scale: minor), 68, "the seventh that leads to A")
        XCTAssertEqual(target(66.9, scale: minor), 67)
        // The clip is heard a semitone higher: what is sung as C sharp is D.
        XCTAssertEqual(target(61.2, scale: major, transposed: 1), 62)
        XCTAssertEqual(target(60.4, transposed: 2.5), 63)
    }

    func testStrengthAndChoice() throws {
        var correction = one(60.4)
        XCTAssertEqual(correction.shifts[50], -0.4, accuracy: 0.001)
        correction.strength = 0.5
        XCTAssertEqual(correction.shifts[50], -0.2, accuracy: 0.001)
        correction.notes[0].chosen = 64
        XCTAssertEqual(correction.shifts[50], 3.6, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(correction.result[50]), 64, accuracy: 0.001)
        correction.notes[0].chosen = nil
        correction.strength = 0
        XCTAssertTrue(correction.shifts.allSatisfy { abs($0) < 0.001 })
        // What is heard higher is moved as little.
        XCTAssertEqual(one(60.4, transposed: 2.5).shifts[50], 0.1, accuracy: 0.001)
    }

    func testVibratoStaysOrGoes() throws {
        let samples = Self.voice([57.3], vibrato: 0.4), pitch = try SungPitch(samples, rate: Self.rate)
        var correction = PitchCorrection(pitch, scale: nil)
        func width(_ keys: [Double?]) -> Double {
            let middle = keys[10..<50].compactMap { $0 }
            return (middle.max() ?? 0) - (middle.min() ?? 0)
        }
        XCTAssertEqual(width(pitch.keys), 0.8, accuracy: 0.1)
        XCTAssertEqual(width(correction.result), 0.8, accuracy: 0.1)
        correction.flatness = 1
        XCTAssertLessThan(width(correction.result), 0.15)
        let flat = try VoiceShifter.shifted([samples], rate: Self.rate, pitch: pitch, shifts: correction.shifts)[0]
        XCTAssertLessThan(width(try SungPitch(flat, rate: Self.rate).keys), 0.25)
    }

    func testSoundIsInTuneAfterwards() throws {
        let samples = Self.voice(Self.sung), pitch = try SungPitch(samples, rate: Self.rate)
        var correction = PitchCorrection(pitch, scale: nil)
        correction.notes[2].chosen = 67
        let result = try VoiceShifter.shifted([samples, samples.map { $0 / 2 }], rate: Self.rate, pitch: pitch, shifts: correction.shifts)
        XCTAssertEqual(result.map(\.count), [samples.count, samples.count])
        XCTAssertEqual(PitchCorrection(try SungPitch(result[0], rate: Self.rate), scale: nil).notes.count, 4)
        for (note, key) in PitchCorrection(try SungPitch(result[0], rate: Self.rate), scale: nil).notes.map(\.key).enumerated() {
            XCTAssertEqual(key, [57, 60, 67, 62][note], accuracy: 0.05)
        }
        // Both channels alike, as loud as before, and no jump in the sound.
        for index in stride(from: 0, to: samples.count, by: 97) { XCTAssertEqual(result[1][index], result[0][index] / 2, accuracy: 1e-4) }
        func power(_ x: [Float]) -> Double { x.reduce(0) { $0 + Double($1 * $1) } }
        XCTAssertEqual(10 * log10(power(result[0]) / power(samples)), 0, accuracy: 1)
        func jump(_ x: [Float]) -> Float { zip(x, x.dropFirst()).map { abs($0 - $1) }.max() ?? 0 }
        XCTAssertLessThan(jump(result[0]), 1.3 * jump(samples))
        // The pauses are as they were.
        XCTAssertEqual(Array(result[0][13_900..<15_000]), Array(samples[13_900..<15_000]))
    }

    func testWhatIsInTuneStays() throws {
        let samples = Self.voice([57, 60]), pitch = try SungPitch(samples, rate: Self.rate)
        XCTAssertEqual(try VoiceShifter.shifted([samples], rate: Self.rate, pitch: pitch, shifts: [Double](repeating: 0, count: pitch.keys.count))[0], samples)
        XCTAssertEqual(try VoiceShifter.shifted([], rate: Self.rate, pitch: pitch, shifts: []), [])
    }

    // MARK: In the project

    private func project() throws -> (Project, UUID) {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/voice.wav", length: 12))
        let id = project.tracks[0].clips[0].id
        project.updateClips([id]) { ($0.start, $0.offset, $0.length) = (20, 3, 5) }
        return (project, id)
    }

    /// The copy begins at the second 2 of the file.
    private let copy = Project.AudioFile(path: "/copy.wav", length: 7)

    func testCopyIsOneMoreTake() throws {
        var (project, id) = try project()
        let before = try XCTUnwrap(project.clip(id))
        project.addTake(copy, to: id, startingAt: 2)
        let clip = try XCTUnwrap(project.clip(id))
        XCTAssertEqual([clip.start, clip.offset, clip.length], [20, 1, 5], "the same sound at the same time")
        XCTAssertEqual(clip.file, copy.id)
        XCTAssertEqual([clip.takes.count, clip.take], [2, 1])
        project.chooseTake(0, clips: [id])
        XCTAssertEqual(project.clip(id)?.file, before.file)
        XCTAssertEqual(project.clip(id)?.offset, 3)
    }

    func testCopyOfAStretchedClip() throws {
        var (project, id) = try project()
        project.updateClips([id]) { $0.speed = 1.25 }
        let before = try XCTUnwrap(project.clip(id)).heardPart
        project.addTake(copy, to: id, startingAt: 2)
        let after = try XCTUnwrap(project.clip(id))
        XCTAssertEqual(after.speed, 1.25)
        XCTAssertEqual(after.heardPart.lowerBound, before.lowerBound - 2, accuracy: 1e-9)
        XCTAssertEqual(after.heardPart.upperBound, before.upperBound - 2, accuracy: 1e-9)
        project.chooseTake(0, clips: [id])
        XCTAssertEqual(try XCTUnwrap(project.clip(id)).heardPart.lowerBound, before.lowerBound, accuracy: 1e-9)
    }

    func testCopyOfATake() throws {
        var (project, id) = try project()
        let second = project.addFile("/second.wav", length: 9)
        project.addTake(second, to: id, startingAt: 0)
        project.addTake(copy, to: id, startingAt: 2)
        XCTAssertEqual(project.clip(id)?.takes.count, 3)
        XCTAssertEqual(project.clip(id)?.offset, 1)
        project.chooseTake(1, clips: [id])
        XCTAssertEqual(project.clip(id)?.file, second.id)
        XCTAssertEqual(project.clip(id)?.offset, 3)
    }

    /// Another take can be chosen while the copy is written.
    func testCopyOfTheTakeThatWasHeard() throws {
        var (project, id) = try project()
        let second = project.addFile("/second.wav", length: 30)
        project.addTake(second, to: id, startingAt: -10) // its passage begins 10 seconds later
        let heard = try XCTUnwrap(project.takesHeard[id])
        XCTAssertEqual(project.clip(id)?.offset, 13)
        project.chooseTake(0, clips: [id])
        project.addTake(copy, to: id, startingAt: 12, of: heard)
        XCTAssertEqual(project.clip(id)?.offset, 1)
        XCTAssertEqual(project.clip(id)?.file, copy.id)
    }
}
