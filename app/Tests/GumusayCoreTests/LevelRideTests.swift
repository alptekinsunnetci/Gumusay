// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class LevelRideTests: XCTestCase {
    private let rate = 16_000.0

    /// Tones of some seconds at a level in dB, with pauses of half a second
    /// that are not quite silent.
    private func sound(_ phrases: [(seconds: Double, level: Double)], pause: Double = 0.5) -> [[Float]] {
        var samples: [Float] = []
        func add(_ seconds: Double, _ level: Double) {
            let height = pow(10, level / 20)
            for index in 0..<Int(seconds * rate) { samples.append(Float(height * sin(2 * .pi * 500 * Double(index) / rate))) }
        }
        for phrase in phrases {
            add(pause, -75)
            add(phrase.seconds, phrase.level)
        }
        add(pause, -75)
        return [samples]
    }

    private func project(_ sound: [[Float]], start: Double = 0, speed: Double = 1) -> (Project, (clip: Project.Clip, sound: LevelRide)) {
        var project = Project()
        let file = project.addFile("/voice.wav", length: Double(sound[0].count) / rate)
        project.addTrack(name: "Voice", file: file, start: start)
        let clip = project.clips[0].id
        if speed != 1 { project.stretchClips([clip], speed: speed, pitch: 0) }
        return (project, (project.clip(clip)!, LevelRide(sound, rate: rate)))
    }

    private func ride(_ project: inout Project, _ heard: [(clip: Project.Clip, sound: LevelRide)], _ amount: Double) {
        guard var way = project.ride(heard) else { return }
        way.amount = amount
        project.apply(way)
    }

    private func level(_ project: Project, _ time: Double) throws -> Double {
        Automation.level(try XCTUnwrap(project.tracks[0].automation(of: .volume)?.value(at: time)))
    }

    func testPhrasesAreMeasured() {
        let ride = LevelRide(sound([(2, -20), (1, -32), (2, -14)]), rate: rate)
        XCTAssertEqual(ride.phrases.count, 3)
        for (phrase, start) in zip(ride.phrases, [0.5, 3, 4.5]) { XCTAssertEqual(phrase.part.lowerBound, start, accuracy: 0.05) }
        XCTAssertEqual(ride.phrases[1].loudness - ride.phrases[0].loudness, -12, accuracy: 0.3)
        XCTAssertEqual(ride.phrases[2].loudness - ride.phrases[0].loudness, 6, accuracy: 0.3)
        XCTAssertEqual(LevelRide.middle(ride.phrases), ride.phrases[0].loudness)
    }

    func testWhatIsVeryFaintIsNoPhrase() {
        XCTAssertEqual(LevelRide(sound([(2, -20), (0.4, -45), (2, -22)]), rate: rate).phrases.count, 2)
        XCTAssertEqual(LevelRide([[Float](repeating: 0, count: 48_000)], rate: rate).phrases, [])
        XCTAssertEqual(LevelRide([[]], rate: rate).phrases, [])
    }

    func testALongPartIsCutWhereItIsSoftest() {
        // No pause at all, but a softer moment after four seconds.
        let ride = LevelRide(sound([(4, -20), (0.3, -26), (4, -23)], pause: 0), rate: rate)
        XCTAssertGreaterThan(ride.phrases.count, 1)
        XCTAssertTrue(ride.phrases.allSatisfy { $0.part.upperBound - $0.part.lowerBound <= LevelRide.longest + 0.001 })
        XCTAssertTrue(ride.phrases.contains { abs($0.part.lowerBound - 4.1) < 0.25 })
        for (one, next) in zip(ride.phrases, ride.phrases.dropFirst()) { XCTAssertEqual(one.part.upperBound, next.part.lowerBound, accuracy: 1e-9) }
    }

    func testTheFaderFollows() throws {
        var (project, heard) = project(sound([(2, -20), (1, -28), (2, -14)]), start: 10)
        project.update(track: project.tracks[0].id) { $0.volume = -4 }
        ride(&project, [heard], 1)
        let line = try XCTUnwrap(project.tracks[0].automation(of: .volume))
        func level(_ time: Double) throws -> Double { Automation.level(try XCTUnwrap(line.value(at: time))) }
        XCTAssertEqual(try level(9), -4, accuracy: 0.01)
        XCTAssertEqual(try level(11.5), -4, accuracy: 0.01)
        XCTAssertEqual(try level(13.2), 4, accuracy: 0.4)
        XCTAssertEqual(try level(13.8), 4, accuracy: 0.4)
        XCTAssertEqual(try level(15.5), -10, accuracy: 0.4)
        XCTAssertEqual(try level(30), -4, accuracy: 0.01)
        XCTAssertLessThan(line.points.count, 14)
        // Once more is the same, and half of it is half.
        let first = project
        ride(&project, [heard], 1)
        XCTAssertEqual(project, first)
        ride(&project, [heard], 0.5)
        XCTAssertEqual(Automation.level(try XCTUnwrap(project.tracks[0].automation(of: .volume)?.value(at: 13.5))), 0, accuracy: 0.3)
        ride(&project, [heard], 0)
        XCTAssertTrue(try XCTUnwrap(project.tracks[0].automation(of: .volume)).points.allSatisfy { abs(Automation.level($0.value) + 4) < 0.01 })
    }

    func testNotTooFar() throws {
        var (project, heard) = project(sound([(3, -15), (1, -28)]))
        ride(&project, [heard], 1)
        let line = try XCTUnwrap(project.tracks[0].automation(of: .volume))
        XCTAssertEqual(Automation.level(try XCTUnwrap(line.value(at: 4.5))), 6, accuracy: 0.01, "the top of the lane")
        // The window says what the fader can do.
        var way = try XCTUnwrap(project.ride([heard]))
        way.amount = 1
        let low = project.tracks[0].volume
        XCTAssertEqual(way.spread.before - way.spread.after, min(LevelRide.most, Project.loudest - low), accuracy: 0.01)
    }

    func testTheGainOfAClipCounts() throws {
        var (project, first) = project(sound([(2, -14)]))
        let soft = sound([(2, -26)]), file = project.addFile("/soft.wav", length: Double(soft[0].count) / rate)
        let clip = try XCTUnwrap(project.addTake(file, on: project.tracks[0].id, start: first.clip.end))
        project.setGain({ _ in 12 }, clips: [clip])
        let way = try XCTUnwrap(project.ride([first, (try XCTUnwrap(project.clip(clip)), LevelRide(soft, rate: rate))]))
        XCTAssertLessThan(way.spread.before, 0.2)
    }

    func testTheDrawnLevelIsTheBase() throws {
        for start in [0.0, 10] {
            var (project, heard) = project(sound([(2, -20), (1, -26), (2, -20)]), start: start)
            project.update(track: project.tracks[0].id) { $0.set(Automation(target: .volume, points: [.init(time: 0, value: Automation.value(ofLevel: -12))])) }
            ride(&project, [heard], 1)
            XCTAssertEqual(try level(project, start + 1.5), -12, accuracy: 0.1)
            XCTAssertEqual(try level(project, start + 3.5), -6, accuracy: 0.3)
            XCTAssertEqual(try level(project, start + 20), -12, accuracy: 0.01)
            let first = project
            ride(&project, [heard], 1)
            XCTAssertEqual(project, first)
        }
    }

    func testBreathsAndTheRoomStay() throws {
        // A breath by itself, in noise.
        var samples = sound([(2, -20), (0.4, -31), (2, -23)], pause: 0.4)[0], state: UInt32 = 1
        XCTAssertEqual(LevelRide([samples], rate: rate).phrases.count, 2)
        // A room that is only 16 dB below the voice, and long pauses in it.
        samples = sound([(2, -20), (2, -24), (2, -20)], pause: 6)[0]
        for index in samples.indices {
            state = state &* 1_664_525 &+ 1_013_904_223
            samples[index] += Float(Double(state) / Double(UInt32.max) - 0.5) * 0.04
        }
        let ride = LevelRide([samples], rate: rate)
        XCTAssertEqual(ride.phrases.count, 3)
        XCTAssertEqual(ride.phrases.map(\.part.lowerBound).max() ?? 0, 22, accuracy: 0.1)
    }

    func testAClipThatPlaysFaster() throws {
        var (project, heard) = project(sound([(2, -20), (1, -26), (2, -20)]), start: 2, speed: 2)
        ride(&project, [heard], 1)
        let line = try XCTUnwrap(project.tracks[0].automation(of: .volume))
        XCTAssertEqual(Automation.level(try XCTUnwrap(line.value(at: 2 + 3.5 / 2))), project.tracks[0].volume + 6, accuracy: 0.4)
    }

    func testWhatWasDrawnElsewhereStays() throws {
        var (project, heard) = project(sound([(2, -20), (1, -26), (2, -20)]), start: 10)
        let id = project.tracks[0].id
        project.update(track: id) { $0.set(Automation(target: .volume, points: [.init(time: 0, value: 0.2), .init(time: 8, value: 0.3), .init(time: 12, value: 0.9), .init(time: 40, value: 0.5)])) }
        ride(&project, [heard], 1)
        let line = try XCTUnwrap(project.tracks[0].automation(of: .volume))
        XCTAssertEqual(line.value(at: 4), 0.25)
        XCTAssertEqual(try XCTUnwrap(line.value(at: 40)), 0.5, accuracy: 1e-9)
        XCTAssertFalse(line.points.contains { $0.value == 0.9 })
        // A clip that has changed since is left alone.
        var other = project
        other.moveClips([heard.clip.id], by: 5, tracks: 0)
        let moved = other
        ride(&other, [heard], 1)
        XCTAssertEqual(other, moved)
    }

    func testTwoClipsHaveOneTarget() throws {
        let loud = sound([(2, -14)]), soft = sound([(3, -22)])
        var (project, first) = project(loud)
        let file = project.addFile("/soft.wav", length: Double(soft[0].count) / rate)
        let clip = try XCTUnwrap(project.addTake(file, on: project.tracks[0].id, start: first.clip.end))
        ride(&project, [first, (try XCTUnwrap(project.clip(clip)), LevelRide(soft, rate: rate))], 1)
        let line = try XCTUnwrap(project.tracks[0].automation(of: .volume)), fader = project.tracks[0].volume
        XCTAssertEqual(Automation.level(try XCTUnwrap(line.value(at: 1.5))), fader - 8, accuracy: 0.4)
        XCTAssertEqual(Automation.level(try XCTUnwrap(line.value(at: first.clip.end + 2))), fader, accuracy: 0.1)
    }
}

extension LevelRideTests {
    /// With real voices: SOUNDS=<folder> has files of one channel with 44100
    /// samples per second, as 32 bit numbers, that end with .f32.
    func testVoices() throws {
        guard let folder = ProcessInfo.processInfo.environment["SOUNDS"] else { throw XCTSkip("no recordings") }
        func spread(_ ride: LevelRide) -> Double {
            let all = ride.phrases.map(\.loudness), middle = LevelRide.middle(ride.phrases)
            return (all.map { ($0 - middle) * ($0 - middle) }.reduce(0, +) / Double(max(1, all.count))).squareRoot()
        }
        var before: [Double] = [], after: [Double] = [], count = 0, seconds = 0.0
        for name in try FileManager.default.contentsOfDirectory(atPath: folder).sorted() where name.hasSuffix(".f32") {
            let data = try Data(contentsOf: URL(filePath: folder).appending(path: name)), rate = 44_100.0
            var samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            let ride = LevelRide([samples], rate: rate)
            guard ride.phrases.count > 1 else { continue }
            var project = Project()
            let file = project.addFile("/voice.wav", length: Double(samples.count) / rate)
            project.addTrack(name: "Voice", file: file)
            let fader = project.tracks[0].volume
            self.ride(&project, [(project.clips[0], ride)], 0.7)
            let line = try XCTUnwrap(project.tracks[0].automation(of: .volume))
            for start in stride(from: 0, to: samples.count, by: 441) {
                let gain = Float(pow(10, (Automation.level(line.value(at: Double(start) / rate) ?? 0) - fader) / 20))
                for index in start..<min(start + 441, samples.count) { samples[index] *= gain }
            }
            before.append(spread(ride))
            after.append(spread(LevelRide([samples], rate: rate)))
            count += ride.phrases.count
            seconds += ride.phrases.reduce(0) { $0 + $1.part.upperBound - $1.part.lowerBound }
            print("RIDE", name, ride.phrases.count, before.last!, after.last!, line.points.count)
        }
        print("RIDE all: \(before.count) voices, \(count) phrases of \(seconds / Double(count)) s, \(before.sorted()[before.count / 2]) dB before, \(after.sorted()[after.count / 2]) dB after")
        XCTAssertLessThan(after.reduce(0, +), before.reduce(0, +) / 2)
    }
}
