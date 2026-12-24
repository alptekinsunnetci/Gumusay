// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class ToneMatchTests: XCTestCase {
    private func noise(_ count: Int, seed: UInt32) -> [Float] {
        var seed = seed
        return (0..<count).map { _ -> Float in
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(Double(seed >> 8) / Double(1 << 24) - 0.5)
        }
    }

    private func curve(_ left: [Float], _ right: [Float], rate: Double = 44_100) -> ToneCurve? {
        var listener = ToneCurve.Listener(rate: rate)
        // In blocks of any length.
        for start in stride(from: 0, to: left.count, by: 5000) {
            let end = min(left.count, start + 5000)
            listener.add(Array(left[start..<end]), Array(right[start..<end]))
        }
        return listener.curve
    }

    func testHearsTheTone() throws {
        XCTAssertEqual(ToneCurve.frequencies.count, 28)
        let left = noise(400_000, seed: 1), right = noise(400_000, seed: 2)
        // White noise has as much power in every Hz, so 1 dB more in each third
        // of an octave.
        let white = try XCTUnwrap(curve(left, right)).levels
        for index in 6..<27 { XCTAssertEqual(white[index + 1] - white[index], 1, accuracy: 0.8, "\(index)") }
        XCTAssertEqual(white[27] - white[6], 21, accuracy: 1)
        // It does not matter how loud it is, or how many channels it has.
        let quiet = left.map { $0 / 50 }
        let soft = try XCTUnwrap(curve(quiet, quiet)).levels
        for index in 6..<28 { XCTAssertEqual(soft[index], white[index], accuracy: 1) }
        XCTAssertNil(curve([Float](repeating: 0, count: 50_000), [Float](repeating: 0, count: 50_000)))
        XCTAssertNil(curve(Array(left.prefix(1000)), Array(right.prefix(1000))))
        // A low rate has no highs, which is no error.
        XCTAssertNotNil(curve(left, right, rate: 16_000))
    }

    func testBandsAreThoseOfTheEngine() {
        XCTAssertEqual(EqualizerBand.response(.lowShelf, 200, gain: 6, at: 20), 6, accuracy: 0.05)
        XCTAssertEqual(EqualizerBand.response(.lowShelf, 200, gain: 6, at: 200), 3, accuracy: 0.05)
        XCTAssertEqual(EqualizerBand.response(.lowShelf, 200, gain: 6, at: 4000), 0, accuracy: 0.05)
        XCTAssertEqual(EqualizerBand.response(.highShelf, 5000, gain: -4, at: 18_000), -4, accuracy: 0.1)
        XCTAssertEqual(EqualizerBand.response(.highShelf, 5000, gain: -4, at: 5000), -2, accuracy: 0.05)
        XCTAssertEqual(EqualizerBand.response(.bell(width: 1), 1000, gain: 5, at: 1000), 5, accuracy: 0.01)
        XCTAssertEqual(EqualizerBand.response(.bell(width: 1), 1000, gain: 5, at: 50), 0, accuracy: 0.1)
    }

    func testFindsTheDifference() {
        let own = ToneCurve(levels: ToneCurve.frequencies.map { -3 * log2($0 / 1000) })
        // The other song has more lows and less in the middle.
        let wanted = ToneCurve(levels: zip(ToneCurve.frequencies, own.levels).map { frequency, level in
            level + EqualizerBand.response(.lowShelf, 110, gain: 5, at: frequency) + EqualizerBand.response(.bell(width: 0.9), 850, gain: -4, at: frequency)
        })
        var match = ToneMatch(own: own, wanted: wanted)
        match.amount = 1
        XCTAssertGreaterThan(match.distance(of: own), 1.8)
        XCTAssertLessThan(match.distance(of: match.result), 0.4)
        XCTAssertGreaterThan(match.settings["lowGain"] ?? 0, 3)
        // Half as much is half as far.
        let whole = match.settings["lowGain"] ?? 0
        match.amount = 0.5
        XCTAssertEqual(match.settings["lowGain"] ?? 0, whole / 2, accuracy: 0.06)
        match.amount = 0
        XCTAssertEqual(match.distance(of: match.result), match.distance(of: own), accuracy: 1e-9)
    }

    func testNothingToDo() {
        let own = ToneCurve(levels: ToneCurve.frequencies.map { -4 * log2($0 / 1000) })
        let match = ToneMatch(own: own, wanted: own)
        for name in ["low", "first", "second", "high"] { XCTAssertEqual(match.settings[name + "Gain"] ?? 1, 0, accuracy: 0.05) }
    }

    func testIsNeverTooMuch() {
        let dull = ToneCurve(levels: ToneCurve.frequencies.map { -12 * log2($0 / 1000) }), bright = ToneCurve(levels: ToneCurve.frequencies.map { 6 * log2($0 / 1000) })
        var match = ToneMatch(own: dull, wanted: bright)
        match.amount = 1
        for name in ["low", "first", "second", "high"] { XCTAssertLessThanOrEqual(abs(match.settings[name + "Gain"] ?? 99), 9) }
        XCTAssertLessThan(match.distance(of: match.result), match.distance(of: dull))
    }
}
