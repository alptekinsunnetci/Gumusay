// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class MixAnalyzerTests: XCTestCase {
    private func analyzer(_ seconds: Double, rate: Double = 48000, _ sound: (Double) -> (Double, Double)) -> MixAnalyzer {
        var analyzer = MixAnalyzer(rate: rate)
        let samples = (0..<Int(seconds * rate)).flatMap { frame -> [Float] in
            let (a, b) = sound(Double(frame) / rate)
            return [Float(a), Float(b)]
        }
        // In blocks as they come.
        for start in stride(from: 0, to: samples.count, by: 3174) {
            Array(samples[start..<min(samples.count, start + 3174)]).withUnsafeBufferPointer { analyzer.add($0) }
        }
        return analyzer
    }

    func testLoudness() {
        // The tone that the standard measures with, louder for the last second.
        let sound = analyzer(6) { time in
            let value = (time < 5 ? 0.05 : 0.5) * sin(2 * .pi * 997 * time)
            return (value, value)
        }
        let quiet = 20 * log10(0.05), loud = 20 * log10(0.5)
        XCTAssertEqual(sound.momentary, loud, accuracy: 0.1)
        XCTAssertEqual(sound.shortTerm, loud + 10 * log10((1 + 2 * 0.01) / 3), accuracy: 0.1)
        XCTAssertLessThan(sound.integrated, loud + 0.1)
        XCTAssertGreaterThan(sound.integrated, quiet)
        XCTAssertEqual(sound.truePeak, loud, accuracy: 0.05)
        XCTAssertEqual(MixAnalyzer(rate: 44100).momentary, LoudnessMeter.silence)
    }

    func testSpectrum() throws {
        for rate in [44100.0, 48000, 96000] {
            for band in [12, 30, 45, 57] {
                let frequency = MixAnalyzer.frequency(ofBand: Double(band) + 0.5)
                let levels = analyzer(0.5, rate: rate) { let value = 0.5 * sin(2 * .pi * frequency * $0); return (value, value) }.spectrum()
                XCTAssertEqual(levels.count, MixAnalyzer.bands)
                XCTAssertEqual(levels.indices.max { levels[$0] < levels[$1] }, band, "\(frequency) Hz at \(rate) Hz")
                // Deep tones reach into the bands beside theirs.
                let power = levels.reduce(0) { $0 + pow(10, $1 / 10) }
                XCTAssertEqual(10 * log10(power), -6, accuracy: 0.3)
                XCTAssertLessThan(levels[band > 40 ? 10 : 58], -70)
            }
        }
    }

    /// Noise with as much in every octave is flat.
    func testPinkNoiseIsFlat() {
        var random = SystemRandomNumberGenerator(), state = [Double](repeating: 0, count: 7)
        let sound = { (_: Double) -> (Double, Double) in
            let white = Double.random(in: -1...1, using: &random)
            // Paul Kellet's filter, within 0.05 dB above 9 Hz at 44.1 kHz.
            state[0] = 0.99886 * state[0] + white * 0.0555179
            state[1] = 0.99332 * state[1] + white * 0.0750759
            state[2] = 0.96900 * state[2] + white * 0.1538520
            state[3] = 0.86650 * state[3] + white * 0.3104856
            state[4] = 0.55000 * state[4] + white * 0.5329522
            state[5] = -0.7616 * state[5] - white * 0.0168980
            let pink = 0.05 * (state[0...5].reduce(0, +) + state[6] + white * 0.5362)
            state[6] = white * 0.115926
            return (pink, pink)
        }
        var sums = [Double](repeating: 0, count: MixAnalyzer.bands)
        for _ in 0..<60 { for (band, level) in analyzer(0.25, rate: 44100, sound).spectrum().enumerated() { sums[band] += pow(10, level / 10) / 60 } }
        let octaves = (1..<10).map { octave in 10 * log10(sums[(6 * octave)..<(6 * octave + 6)].reduce(0, +)) }
        let middle = octaves.reduce(0, +) / Double(octaves.count)
        for (octave, level) in octaves.enumerated() { XCTAssertEqual(level, middle, accuracy: octave < 2 ? 3 : 1.2, "octave \(octave + 1)") }
    }

    func testBothSides() throws {
        func correlation(_ sound: (Double) -> (Double, Double)) -> Double? { analyzer(2, sound).correlation }
        func tone(_ time: Double, _ frequency: Double = 440) -> Double { 0.2 * sin(2 * .pi * frequency * time) }
        XCTAssertEqual(try XCTUnwrap(correlation { (tone($0), 0.3 * tone($0)) }), 1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(correlation { (tone($0), -tone($0)) }), -1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(correlation { (tone($0), tone($0, 660)) }), 0, accuracy: 0.02)
        XCTAssertEqual(correlation { (tone($0), 0) }, 0)
        XCTAssertNil(correlation { _ in (0, 0) })
    }
}
