// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class MasteringTests: XCTestCase {
    private let rate = 48000.0

    /// A tone of 997 Hz on both channels; each part has a level in dB and a
    /// length in seconds.
    private func tone(_ parts: [(level: Double, length: Double)]) -> [Float] {
        var samples: [Float] = [], frame = 0
        for part in parts {
            let size = pow(10, part.level / 20)
            for _ in 0..<Int(part.length * rate) {
                let value = Float(size * sin(2 * .pi * 997 * Double(frame) / rate))
                samples += [value, value]
                frame += 1
            }
        }
        return samples
    }

    /// In blocks of odd sizes.
    private func sound(_ samples: [Float]) -> Mastering.Sound {
        { block in
            try samples.withUnsafeBufferPointer { all in
                for start in stride(from: 0, to: all.count, by: 2 * 1777) {
                    try block(UnsafeBufferPointer(rebasing: all[start..<min(all.count, start + 2 * 1777)]))
                }
            }
        }
    }

    private func measure(_ samples: [Float]) -> LoudnessMeter {
        var meter = LoudnessMeter(rate: rate)
        samples.withUnsafeBufferPointer { meter.add($0) }
        return meter
    }

    /// From EBU Tech 3341, the first with shorter parts.
    func testLoudness() {
        XCTAssertEqual(measure(tone([(-23, 5)])).integrated, -23, accuracy: 0.1)
        XCTAssertEqual(measure(tone([(-36, 3), (-23, 12), (-36, 3)])).integrated, -23, accuracy: 0.15, "quiet parts do not count")
        XCTAssertEqual(measure(tone([(-200, 3)])).integrated, LoudnessMeter.silence)
        XCTAssertEqual(measure([]).integrated, LoudnessMeter.silence)
    }

    /// A quarter of the sample rate, between its peaks: the samples are 3 dB
    /// lower than the sound.
    func testTruePeak() {
        let samples = (0..<4800).flatMap { frame -> [Float] in
            let value = Float(0.5 * min(1, Double(frame) / 1000) * sin(.pi / 2 * Double(frame) + .pi / 4))
            return [value, 0]
        }
        XCTAssertEqual(samples.max()!, 0.354, accuracy: 0.001)
        XCTAssertEqual(measure(samples).truePeak, -6.02, accuracy: 0.1)
    }

    func testAMixIsOnlyMeasuredWithoutATarget() throws {
        let samples = tone([(3, 1)])
        var written: [Float] = []
        let result = try Mastering.master(sound(samples), rate: rate, target: nil) { written += $0 }
        XCTAssertEqual(written, samples)
        XCTAssertEqual(result.truePeak, 3, accuracy: 0.1)
        XCTAssertEqual(result.limited, 0)
    }

    func testReachesTheTarget() throws {
        // Quiet with one loud second: turned up, it would go over the ceiling.
        let samples = tone([(-24, 2), (-6, 0.5), (-24, 2)])
        for target in Mastering.Target.allCases {
            var written: [Float] = []
            let result = try Mastering.master(sound(samples), rate: rate, target: target) { written += $0 }
            XCTAssertEqual(written.count, samples.count)
            XCTAssertEqual(result.loudness, target.loudness, accuracy: 0.15, target.rawValue)
            let meter = measure(written)
            XCTAssertEqual(meter.integrated, result.loudness, accuracy: 0.01, "it says what it wrote")
            XCTAssertLessThanOrEqual(meter.truePeak, Mastering.ceiling + 0.05)
        }
    }

    func testDoesNotCrushASong() throws {
        // A click in silence would need far more limiting.
        var samples = tone([(-40, 3)])
        for index in 48000..<48040 { samples[index] = 0.9 }
        var written: [Float] = []
        let result = try Mastering.master(sound(samples), rate: rate, target: .loud) { written += $0 }
        XCTAssertLessThanOrEqual(result.limited, Mastering.mostLimiting + 0.1)
        XCTAssertLessThan(result.loudness, Mastering.Target.loud.loudness)
        XCTAssertLessThanOrEqual(result.truePeak, Mastering.ceiling + 0.05)
    }

    /// The sound neither moves in time nor changes where nothing is limited.
    func testKeepsTheRest() throws {
        let samples = tone([(-14, 1), (0, 0.2), (-14, 2)])
        var written: [Float] = []
        _ = try Mastering.master(sound(samples), rate: rate, target: .streaming) { written += $0 }
        let late = 2 * Int(rate * 2.8)..<2 * Int(rate * 3)
        let gain = written[late].max()! / samples[late].max()!
        for index in late { XCTAssertEqual(written[index], samples[index] * gain, accuracy: 0.004) }
    }

    func testSilence() throws {
        var written: [Float] = []
        let result = try Mastering.master(sound([Float](repeating: 0, count: 96000)), rate: rate, target: .loud) { written += $0 }
        XCTAssertEqual(written.count, 96000)
        XCTAssertEqual(result.loudness, LoudnessMeter.silence)
    }
}
