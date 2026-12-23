// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import XCTest
@testable import GumusayCore

final class TimelineTests: XCTestCase {
    func testTimecode() {
        XCTAssertEqual(Timecode.text(0), "0:00.000")
        XCTAssertEqual(Timecode.text(62.3456), "1:02.346")
        XCTAssertEqual(Timecode.text(59.9999), "1:00.000")
        XCTAssertEqual(Timecode.text(-1), "0:00.000")
    }

    func testRuler() {
        XCTAssertEqual(Timecode.rulerStep(pointsPerSecond: 100), 1)
        XCTAssertEqual(Timecode.rulerStep(pointsPerSecond: 10), 10)
        XCTAssertEqual(Timecode.rulerStep(pointsPerSecond: 0.01), 1800)
        XCTAssertEqual(Timecode.rulerText(90, step: 30), "1:30")
        XCTAssertEqual(Timecode.rulerText(0.5, step: 0.5), "0:00.5")
    }

    func testPeakRange() {
        let wave = Waveform(peaks: [0.1, 0.5, 0.2, 0.9], peaksPerSecond: 2)
        XCTAssertEqual(wave.peak(from: 0, to: 0.5), 0.1)
        XCTAssertEqual(wave.peak(from: 0, to: 1.5), 0.5)
        XCTAssertEqual(wave.peak(from: 1.5, to: 99), 0.9)
        XCTAssertEqual(wave.peak(from: 5, to: 6), 0)
    }

    func testReadsWaveform() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let rate = 44_100.0
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 3)))
        buffer.frameLength = buffer.frameCapacity
        // Silence, then a tone in the right channel, then silence.
        for frame in 0..<Int(buffer.frameLength) {
            let time = Double(frame) / rate
            buffer.floatChannelData![0][frame] = 0
            buffer.floatChannelData![1][frame] = (1..<2).contains(time) ? Float(0.5 * sin(2 * .pi * 440 * time)) : 0
        }
        do { // the file is complete once the writer is gone
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            try file.write(from: buffer)
        }
        let wave = try Waveform(file: url)
        XCTAssertEqual(Double(wave.peaks.count) / wave.peaksPerSecond, 3, accuracy: 0.01)
        XCTAssertEqual(wave.peak(from: 0.1, to: 0.9), 0, accuracy: 0.001)
        XCTAssertEqual(wave.peak(from: 1.1, to: 1.9), 0.5, accuracy: 0.01)
        XCTAssertEqual(wave.peak(from: 2.1, to: 2.9), 0, accuracy: 0.001)
    }
}
