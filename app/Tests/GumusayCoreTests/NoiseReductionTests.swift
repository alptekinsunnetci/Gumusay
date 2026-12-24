// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class NoiseReductionTests: XCTestCase {
    private static let rate = 44_100.0

    /// Plucked notes of half a second with pauses as long.
    private static func notes(_ seconds: Int = 6) -> [Float] {
        (0..<seconds * 44_100).map { index -> Float in
            let time = Double(index) / rate, at = time.truncatingRemainder(dividingBy: 1), key = [220.0, 330, 440][Int(time) % 3]
            guard at >= 0.5 else { return 0 }
            let sound = sin(2 * Double.pi * key * time) + 0.4 * sin(4 * Double.pi * key * time)
            return Float(0.3 * sound * exp(-(at - 0.5) * 4) * min(1, (at - 0.5) * 500, (1 - at) * 50))
        }
    }

    /// Hiss and the hum of the mains, together about -47 dB.
    private static func noise(_ count: Int, seed: UInt32 = 5) -> [Float] {
        var seed = seed
        return (0..<count).map { index -> Float in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let hiss = Double(seed >> 8) / Double(1 << 24) - 0.5, hum = sin(2 * Double.pi * 50 * Double(index) / rate)
            return Float(0.012 * hiss + 0.004 * hum)
        }
    }

    private static func sum(_ a: [Float], _ b: [Float]) -> [Float] { zip(a, b).map { $0 + $1 } }
    private func level(_ x: some Collection<Float>) -> Double { 10 * log10(x.reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count) + 1e-15) }
    /// In the pause of a second, or while its note sounds.
    private func pause(_ x: [Float], _ second: Int = 3) -> ArraySlice<Float> { x[(second * 44_100 + 6_000)..<(second * 44_100 + 18_000)] }
    private func note(_ x: [Float], _ second: Int = 3) -> ArraySlice<Float> { x[(second * 44_100 + 22_050)..<(second * 44_100 + 40_000)] }

    func testLearnsTheNoise() throws {
        let notes = Self.notes(), noise = Self.noise(notes.count)
        let heard = try NoiseReduction([Self.sum(notes, noise)], rate: Self.rate)
        XCTAssertEqual(try XCTUnwrap(heard.level), level(noise), accuracy: 1.5)
        XCTAssertEqual(try XCTUnwrap(NoiseReduction([noise, noise], rate: Self.rate).level), level(noise), accuracy: 1.5)
        XCTAssertNil(try NoiseReduction([[Float](repeating: 0, count: 200_000)], rate: Self.rate).level)
        XCTAssertNil(try NoiseReduction([noise.dropLast(noise.count - 5000).map { $0 }], rate: Self.rate).level)
        XCTAssertNil(try NoiseReduction([], rate: Self.rate).level)
        XCTAssertThrowsError(try NoiseReduction([noise], rate: Self.rate) { _ in throw CancellationError() })
    }

    func testTakesItAway() throws {
        let notes = Self.notes(), noise = Self.noise(notes.count), noisy = Self.sum(notes, noise)
        var reduction = try NoiseReduction([noisy], rate: Self.rate)
        for amount in [6.0, 15, 24] {
            reduction.amount = amount
            let clean = try reduction.reduced([noisy])[0]
            XCTAssertEqual(clean.count, noisy.count)
            XCTAssertEqual(level(pause(noisy)) - level(pause(clean)), amount, accuracy: 1.5)
            XCTAssertEqual(level(note(clean)), level(note(notes)), accuracy: 0.1)
            // Nearer to what was played than before.
            let error = zip(note(clean), note(notes)).map { $0 - $1 }
            XCTAssertLessThan(level(error), level(noise) - min(amount, 12) / 3)
        }
        reduction.amount = 0
        XCTAssertEqual(try reduction.reduced([noisy])[0], noisy)
    }

    func testCleanSoundStays() throws {
        let notes = Self.notes()
        var reduction = try NoiseReduction([notes], rate: Self.rate)
        reduction.amount = 30
        let same = try reduction.reduced([notes])[0], error = zip(same, notes).map { $0 - $1 }
        XCTAssertLessThan(level(error), level(notes) - 55)
    }

    /// Both channels get quieter alike, so nothing moves to a side.
    func testKeepsTheBalance() throws {
        let notes = Self.notes(), left = Self.sum(notes, Self.noise(notes.count)), right = Self.sum(notes.map { $0 / 2 }, Self.noise(notes.count, seed: 9))
        let clean = try NoiseReduction([left, right], rate: Self.rate).reduced([left, right])
        XCTAssertEqual(level(note(clean[0])) - level(note(clean[1])), 6.02, accuracy: 0.05)
        XCTAssertEqual(level(pause(left)) - level(pause(clean[0])), 15, accuracy: 1.5)
        XCTAssertEqual(level(pause(right)) - level(pause(clean[1])), 15, accuracy: 1.5)
        // Three channels are no problem either.
        XCTAssertEqual(try NoiseReduction([left, right, left], rate: Self.rate).reduced([left, right, left]).count, 3)
    }

    func testTransformAndBack() {
        let fft = FFT(256)
        var re = (0..<256).map { Float(($0 * 37) % 101) / 101 }, im = (0..<256).map { Float(($0 * 53) % 89) / 89 }
        let (a, b) = (re, im)
        fft.transform(&re, &im)
        XCTAssertEqual(re[0], a.reduce(0, +), accuracy: 1e-3)
        fft.transform(&im, &re)
        for index in 0..<256 {
            XCTAssertEqual(re[index] / 256, a[index], accuracy: 1e-5)
            XCTAssertEqual(im[index] / 256, b[index], accuracy: 1e-5)
        }
    }
}
