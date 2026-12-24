// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class TunerTests: XCTestCase {
    /// A plucked string: its overtones are a little too high and fade sooner,
    /// and the lowest tone is not the loudest.
    private func string(_ frequency: Double, rate: Double, seconds: Double = 0.9, noise: Double = 0.002) -> [Float] {
        var random = SystemRandomNumberGenerator()
        let tones = (1...12).filter { Double($0) * frequency < 0.45 * rate }.map { n -> (Double, Double, Double) in
            let n = Double(n)
            return (2 * .pi * frequency * n * (1 + 0.00004 * n * n).squareRoot() / rate, (n == 1 ? 0.5 : 1) / n, 0.8 + 0.5 * n)
        }
        return (0..<Int(seconds * rate)).map { index in
            let time = Double(index) / rate
            let sound = tones.reduce(0) { $0 + $1.1 * exp(-$1.2 * time) * sin($1.0 * Double(index)) }
            return Float(0.2 * sound + noise * Double.random(in: -1...1, using: &random))
        }
    }

    private func readings(_ sound: [Float], rate: Double, reference: Double = 440) -> [Tuner.Reading?] {
        var tuner = Tuner(rate: rate)
        return stride(from: 0, to: sound.count, by: Int(rate / 20)).map { start in
            tuner.add(Array(sound[start..<min(sound.count, start + Int(rate / 20))]))
            return tuner.read(reference: reference)
        }
    }

    func testStrings() throws {
        // A bass with five strings, a guitar, a bağlama and the highest E.
        for (rate, keys) in [(48000.0, [23, 28, 33, 38, 43, 40, 45, 50]), (44100, [55, 59, 64, 62, 69, 88]), (96000, [40, 64])] {
            for key in keys {
                for cents in [-30.0, 0, 12] {
                    let sound = string(SungPitch.frequency(ofKey: Double(key) + cents / 100), rate: rate)
                    let all = readings(sound, rate: rate).compactMap(\.self)
                    XCTAssertGreaterThan(all.count, 9, "\(key) at \(rate)")
                    XCTAssertEqual(Set(all.map(\.key)), [key])
                    let last = try XCTUnwrap(all.last)
                    XCTAssertEqual(last.cents, cents, accuracy: 1.2, "\(key) at \(rate)")
                    XCTAssertEqual(last.isInTune, cents == 0)
                }
            }
        }
    }

    func testReference() throws {
        let last = readings(string(442, rate: 48000), rate: 48000, reference: 442).last
        XCTAssertEqual(try XCTUnwrap(last ?? nil).cents, 0, accuracy: 0.8)
    }

    func testAnotherStringAndSilence() {
        let rate = 48000.0, silence = [Float](repeating: 0, count: 48000)
        let all = readings(string(110, rate: rate) + silence + string(146.83, rate: rate), rate: rate)
        XCTAssertEqual(all[10]?.key, 45)
        XCTAssertNil(all[36])
        XCTAssertEqual(all.last??.key, 50)
        var random = SystemRandomNumberGenerator()
        let noise = (0..<96000).map { _ in Float.random(in: -0.2...0.2, using: &random) }
        XCTAssertLessThan(readings(noise, rate: rate).compactMap(\.self).count, 3)
    }
}
