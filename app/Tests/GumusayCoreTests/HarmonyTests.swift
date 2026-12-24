// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class HarmonyTests: XCTestCase {
    private let major = Key(note: 0, minor: false), minor = Key(note: 9, minor: true)

    private func voice(_ voice: HarmonyVoice, _ melody: [Int], _ key: Key, _ chord: String? = nil) -> [Int] {
        melody.map { voice.note(with: $0, in: key, chord: chord.flatMap { Chord($0) }) }
    }

    func testStaysInTheKey() {
        let scale = [60, 62, 64, 65, 67, 69, 71, 72]
        XCTAssertEqual(voice(.thirdAbove, scale, major), [64, 65, 67, 69, 71, 72, 74, 76])
        XCTAssertEqual(voice(.fifthAbove, scale, major), [67, 69, 71, 72, 74, 76, 77, 79])
        XCTAssertEqual(voice(.thirdBelow, scale, major), [57, 59, 60, 62, 64, 65, 67, 69])
        XCTAssertEqual(voice(.sixthBelow, scale, major), [52, 53, 55, 57, 59, 60, 62, 64])
        XCTAssertEqual(voice(.double, scale, major), scale)
        XCTAssertEqual(voice(.thirdAbove, [69, 71, 72, 74, 76, 77, 79], minor), [72, 74, 76, 77, 79, 81, 83])
        // Notes that are not in the scale still get one that is.
        XCTAssertEqual(voice(.thirdAbove, [61, 66], major), [64, 69])
        XCTAssertEqual(voice(.thirdBelow, [61, 66], major), [57, 62])
    }

    func testFollowsTheChord() {
        // E and G over C; over F a C gets an F and not an E.
        XCTAssertEqual(voice(.thirdAbove, [60, 64, 67], major, "C"), [64, 67, 72])
        XCTAssertEqual(voice(.thirdAbove, [60, 65], major, "F"), [65, 69])
        XCTAssertEqual(voice(.thirdBelow, [60, 64, 67], major, "C"), [55, 60, 64])
        XCTAssertEqual(voice(.sixthBelow, [60, 64, 67], major, "C"), [52, 55, 60])
        // D only passes by.
        XCTAssertEqual(voice(.thirdAbove, [62], major, "C"), [65])
        // The G sharp of E in A minor, for B and also for E.
        XCTAssertEqual(voice(.thirdBelow, [71], minor, "E"), [68])
        XCTAssertEqual(voice(.thirdAbove, [76], minor, "E"), [80])
        XCTAssertEqual(voice(.thirdBelow, [71], minor), [67])
    }

    /// Whatever is sung, no voice crosses the melody or goes far away.
    func testAlwaysNear() {
        var chords: [Chord?] = [nil]
        for root in 0..<12 { for kind in Chord.Kind.allCases { chords.append(Chord(root: root, kind: kind)) } }
        for key in Key.all {
            for chord in chords {
                for melody in 48..<72 {
                    for (voice, range) in [(HarmonyVoice.thirdAbove, 3...5), (.fifthAbove, 5...9), (.thirdBelow, -5 ... -3), (.sixthBelow, -9 ... -7), (.double, 0...0)] {
                        let away = voice.note(with: melody, in: key, chord: chord) - melody
                        if !range.contains(away) { return XCTFail("\(voice) \(key.symbol) \(chord?.name() ?? "-") \(melody): \(away)") }
                    }
                }
            }
        }
    }

    private func sung(_ keys: [Double?]) -> PitchCorrection { PitchCorrection(SungPitch(keys: keys), scale: nil) }

    func testPartOfAMelody() {
        let keys = [Double?](repeating: 60.3, count: 60) + [nil, nil] + [Double?](repeating: 63.8, count: 60)
        let part = HarmonyVoice.thirdAbove.part(of: sung(keys), in: major) { $0 < 60 ? Chord("F") : nil }
        XCTAssertEqual(part.notes.map(\.chosen), [65, 67])
        XCTAssertEqual(part.shifts[30], 4.7, accuracy: 0.001)
        XCTAssertEqual(part.shifts[90], 3.2, accuracy: 0.001)
    }

    func testLikelyKey() {
        let song = [60, 60, 67, 67, 69, 69, 67, 65, 65, 64, 64, 62, 62, 60].flatMap { [Double?](repeating: Double($0) + 0.1, count: 40) + [nil] }
        XCTAssertEqual(sung(song).likelyKey, major)
        XCTAssertNil(sung([nil, nil]).likelyKey)
    }

    func testSound() throws {
        let rate = 22_050.0, count = Int(1.2 * rate)
        // A note, noise like an s, and a pause.
        var phase = 0.0, seed: UInt32 = 3
        let samples = (0..<count).map { index -> Float in
            let time = Double(index) / rate
            phase += 220 / rate
            seed = seed &* 1_664_525 &+ 1_013_904_223
            var sound = 0.0
            if time < 0.6 {
                for harmonic in 1...12 { sound += 0.2 / Double(harmonic) * sin(2 * Double.pi * Double(harmonic) * phase) }
            } else if time < 0.9 {
                sound = Double(seed >> 8) / Double(1 << 24) * 0.2 - 0.1
            }
            return Float(sound)
        }
        let pitch = try SungPitch(samples, rate: rate), lead = PitchCorrection(pitch, scale: nil)
        XCTAssertEqual(lead.notes.count, 1)
        let part = HarmonyVoice.thirdAbove.part(of: lead, in: minor) { _ in nil }
        let voices = try (0..<2).map { try VoiceShifter.voice([samples, samples], rate: rate, part, number: $0)[0] }
        for voice in voices {
            XCTAssertEqual(voice.count, count)
            let heard = try SungPitch(voice, rate: rate).keys[10..<50].compactMap(\.self)
            XCTAssertEqual(heard.count, 40)
            XCTAssertTrue(heard.allSatisfy { abs($0 - 60) < 0.2 }, "\(heard)")
        }
        XCTAssertNotEqual(voices[0], voices[1])
        func level(_ x: [Float]) -> Double { (x[Int(0.7 * rate)..<Int(0.85 * rate)].reduce(0) { $0 + Double($1 * $1) }).squareRoot() }
        XCTAssertEqual(level(voices[0]) / level(samples), 0.35, accuracy: 0.03)
        XCTAssertEqual(try VoiceShifter.voice([], rate: rate, part, number: 0), [])
    }

    func testNewTracks() throws {
        var project = Project()
        project.addTrack(name: "Vocals", file: project.addFile("/voice.wav", length: 12))
        project.addTrack(name: "Bass", file: project.addFile("/bass.wav", length: 12))
        let track = project.tracks[0].id, clip = project.tracks[0].clips[0].id
        project.trimClip(clip, .leading, to: 3)
        project.splitClips([clip], at: 6)
        project.update(track: track) { track in
            (track.volume, track.pan) = (-3, 0.2)
            var reverb = Project.Effect(plugin: "Gumusay:reverb", name: "Hall")
            reverb.state = "mix=0.3"
            track.effects = [reverb]
        }
        let files = [clip: (file: Project.AudioFile(path: "/high.wav", length: 5), start: 2.0)]
        let new = project.addVoices([("High", files), ("Low", files)], below: track)
        XCTAssertEqual(project.tracks.map(\.name), ["Vocals", "High", "Low", "Bass"])
        XCTAssertEqual(new, project.tracks[1...2].map(\.id))
        let high = project.tracks[1]
        XCTAssertEqual(high.clips.count, 1, "only of the clips that were sung anew")
        XCTAssertEqual([high.clips[0].start, high.clips[0].offset, high.clips[0].length], [3, 1, 3])
        XCTAssertEqual(high.volume, -11)
        XCTAssertEqual([high.pan, project.tracks[2].pan].map { ($0 * 100).rounded() }, [-25, 65])
        XCTAssertEqual(high.effects.map(\.state), ["mix=0.3"])
        XCTAssertNotEqual(high.effects[0].id, project.tracks[0].effects[0].id)
        XCTAssertEqual(project.files.count, 3)
        XCTAssertEqual(project.addVoices([("X", files)], below: UUID()), [])
    }
}
