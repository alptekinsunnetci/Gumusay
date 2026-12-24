// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class MixBalanceTests: XCTestCase {
    private func track(_ name: String, volume: Double = 0) -> Project.Track {
        var track = Project.Track(name: name)
        track.volume = volume
        return track
    }

    private func heard(_ name: String, _ loudness: Double, volume: Double = 0, lows: Double = 0, width: Double = 0) -> MixBalance.Heard {
        .init(track(name, volume: volume), sound: TrackSound(loudness: loudness, lows: lows, width: width))
    }

    private func power(_ db: Double) -> Double { pow(10, db / 10) }

    func testWhatATrackPlays() {
        func role(_ name: String, lows: Double = 0) -> MixBalance.Role { MixBalance.role(of: track(name), sound: TrackSound(loudness: -20, lows: lows)) }
        XCTAssertEqual(role("Vokal · Song"), .vocals)
        XCTAssertEqual(role("Lead Vox 2"), .vocals)
        XCTAssertEqual(role("Geri Vokal"), .backing)
        XCTAssertEqual(role("BACKING VOCALS"), .backing)
        XCTAssertEqual(role("Bass Drum"), .drums)
        XCTAssertEqual(role("TRAMPET"), .drums)
        XCTAssertEqual(role("My Beat"), .drums)
        XCTAssertEqual(role("Bas"), .bass)
        XCTAssertEqual(role("Bass · Song"), .bass)
        XCTAssertEqual(role("Basit fikir"), .other)
        XCTAssertEqual(role("Piyano"), .other)
        XCTAssertEqual(role("Kanal 3", lows: 0.9), .bass)
        XCTAssertEqual(role("Kanal 3", lows: 0.3), .other)
        var kit = track("Kanal 1")
        kit.instrument = Project.Effect(plugin: "Gumusay:deep-drums", name: "")
        XCTAssertEqual(MixBalance.role(of: kit, sound: TrackSound(loudness: -20)), .drums)
    }

    func testLevels() throws {
        let balance = MixBalance([heard("Vokal", -30), heard("Davul", -12), heard("Bas", -20), heard("Piyano", -25), heard("Gitar", -15)])
        let places = balance.places
        let result = balance.tracks.map { $0.sound.loudness + places[$0.id]!.volume }
        XCTAssertEqual(result[1] - result[0], -1, accuracy: 0.11)
        XCTAssertEqual(result[2] - result[0], -3, accuracy: 0.11)
        XCTAssertEqual(result[3] - result[0], -6, accuracy: 0.12, "two of them share the level")
        XCTAssertEqual(result[3], result[4], accuracy: 0.11)
        // The quiet vocals would need more than the fader has.
        XCTAssertEqual(places[balance.tracks[0].id]?.volume, Project.loudest)
        let louder = MixBalance([heard("Vokal", -20), heard("Davul", -12)])
        let all = louder.tracks.map { power($0.sound.loudness + louder.places[$0.id]!.volume) }.reduce(0, +)
        XCTAssertEqual(10 * log10(all), MixBalance.loudness, accuracy: 0.1)
    }

    func testDrumsKeepTheirOwnBalance() {
        let balance = MixBalance([heard("Vokal", -20), heard("Kick", -20), heard("Snare", -25, volume: -3)])
        let places = balance.places, faders = balance.tracks.map { places[$0.id]!.volume }
        XCTAssertEqual(faders[1] - faders[2], 3, accuracy: 0.11)
        let drums = 10 * log10(power(-20 + faders[1]) + power(-25 + faders[2]))
        XCTAssertEqual(drums - (-20 + faders[0]), -1, accuracy: 0.1)
        // Once more changes nothing.
        let again = MixBalance([heard("Vokal", -20, volume: faders[0]), heard("Kick", -20, volume: faders[1]), heard("Snare", -25, volume: faders[2])])
        for (track, fader) in zip(again.tracks, faders) { XCTAssertEqual(again.places[track.id]!.volume, fader, accuracy: 0.11) }
    }

    func testPans() {
        var balance = MixBalance([heard("Vokal", -20), heard("Piyano", -20), heard("Gitar 1", -20), heard("Pad", -20, width: 0.3),
                                  heard("Gitar 2", -20), heard("Bas", -20), heard("Synth", -20), heard("Organ", -20)])
        func pans() -> [Double] { balance.tracks.map { balance.places[$0.id]!.pan } }
        XCTAssertEqual(pans(), [0, 0, -0.3, 0, 0.3, 0, -0.55, 0.55])
        balance.spreads = false
        XCTAssertEqual(pans(), Array(repeating: 0, count: 8))
    }

    func testWhatStays() {
        var moving = track("Vokal")
        moving.set(Automation(target: .volume, points: [.init(time: 0, value: 0.5), .init(time: 1, value: 0.7)]))
        var balance = MixBalance([.init(moving, sound: TrackSound(loudness: -20)), heard("Empty", LoudnessMeter.silence), heard("Bas", -20), heard("Piyano", -20)])
        XCTAssertEqual(balance.tracks.map(\.isFixed), [true, true, false, false])
        XCTAssertEqual(Set(balance.places.keys), Set(balance.tracks[2...].map(\.id)))
        balance.tracks[2].role = .none
        XCTAssertEqual(Set(balance.places.keys), [balance.tracks[3].id])
        balance.tracks[3].role = .none
        XCTAssertEqual(balance.places, [:])
    }

    func testInAProject() throws {
        var project = Project()
        let file = project.addFile("/a.wav", length: 10)
        project.addTrack(name: "Vokal", file: file)
        project.addTrack(name: "Bas", file: file)
        let ids = project.tracks.map(\.id), bus = project.addBus(name: "B")
        project.setSend(from: ids[0], to: bus, -6)
        project.update(track: ids[0]) {
            ($0.volume, $0.pan) = (-9, 0.4)
            $0.set(Automation(target: .pan, points: [.init(time: 0, value: 0.2), .init(time: 1, value: 0.7)]))
        }
        let alone = project.beforeFader(ids[0])
        XCTAssertEqual([alone.tracks[0].volume, alone.tracks[0].pan], [0, 0])
        XCTAssertEqual(alone.tracks[0].sends.count + alone.tracks[0].automation.count, 0)
        XCTAssertEqual(alone.tracks.map(\.mute), [false, true])
        let balance = MixBalance(project.tracks.map { .init($0, sound: TrackSound(loudness: -20)) })
        project.apply(balance)
        XCTAssertEqual(project.tracks[0].volume - project.tracks[1].volume, 3, accuracy: 0.11)
        XCTAssertEqual(project.tracks[0].pan, 0.4)
        XCTAssertEqual(project.tracks[0].sends.count, 1)
    }

    func testListening() {
        func sound(_ left: (Double) -> Double, _ right: (Double) -> Double) -> TrackSound {
            var listener = TrackSound.Listener(rate: 48000)
            let samples = (0..<96000).flatMap { [Float(left(Double($0) / 48000)), Float(right(Double($0) / 48000))] }
            samples.withUnsafeBufferPointer { listener.add($0) }
            return listener.sound
        }
        func tone(_ frequency: Double) -> (Double) -> Double { { 0.1 * sin(2 * .pi * frequency * $0) } }
        let middle = sound(tone(1000), tone(1000))
        XCTAssertEqual(middle.loudness, -20, accuracy: 0.1) // as BS.1770 has it
        XCTAssertLessThan(middle.lows, 0.02)
        XCTAssertEqual(middle.width, 0, accuracy: 0.001)
        XCTAssertGreaterThan(sound(tone(55), tone(55)).lows, 0.9)
        XCTAssertGreaterThan(sound(tone(500), tone(700)).width, 0.4)
        XCTAssertTrue(sound({ _ in 0 }, { _ in 0 }).isSilent)
    }
}
