// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import XCTest
@testable import GumusayCore

final class RecordingTests: XCTestCase {
    func testInputs() {
        XCTAssertEqual(Project.Input.all(channels: 0), [])
        XCTAssertEqual(Project.Input.all(channels: 1), [.init(channel: 0)])
        XCTAssertEqual(Project.Input.all(channels: 3).map(\.channels), [1, 1, 1, 2])
        XCTAssertEqual(Project.Input.all(channels: 4).last, .init(channel: 2, channels: 2))
    }

    func testTakeCoversWhatWasThere() throws {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 10))
        let take = project.addFile("/take.wav", length: 3)
        let clip = try XCTUnwrap(project.addTake(take, on: project.tracks[0].id, start: 4))
        XCTAssertEqual(project.tracks[0].clips.map(\.start), [0, 4, 7])
        XCTAssertEqual(project.clip(clip)?.length, 3)
        XCTAssertNil(project.addTake(take, on: UUID(), start: 0))
    }

    /// A file as it is after a crash: with sound, but both lengths are 0.
    private func brokenWav(sound: Int) -> Data {
        var data = Data("RIFF\0\0\0\0WAVE".utf8)
        data += Data("JUNK".utf8) + Data([3, 0, 0, 0, 1, 2, 3, 0]) // an odd length is padded
        data += Data("fmt ".utf8) + Data([16, 0, 0, 0, 1, 0, 2, 0, 0x80, 0xBB, 0, 0, 0, 0x65, 4, 0, 6, 0, 24, 0])
        data += Data("data".utf8) + Data([0, 0, 0, 0]) + Data(repeating: 7, count: sound)
        return data
    }

    func testRepair() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        try brokenWav(sound: 604).write(to: file) // the last frame is not complete
        XCTAssertTrue(try WavRepair.repair(file))
        let data = try Data(contentsOf: file)
        XCTAssertEqual(data.count, brokenWav(sound: 604).count)
        XCTAssertEqual(Array(data[4..<8]), [UInt8((data.count - 8) & 255), UInt8((data.count - 8) >> 8), 0, 0])
        let length = data.count - 604 - 4
        XCTAssertEqual(Array(data[length..<length + 4]), [88, 2, 0, 0], "600 bytes")
        XCTAssertEqual(data.suffix(604), brokenWav(sound: 604).suffix(604))

        try brokenWav(sound: 0).write(to: file)
        XCTAssertFalse(try WavRepair.repair(file))
        try Data("not a sound file, but long enough to be looked at".utf8).write(to: file)
        XCTAssertFalse(try WavRepair.repair(file))
        XCTAssertThrowsError(try WavRepair.repair(URL(filePath: "/missing.wav")))
    }

    func testRecoveryRemembersTakes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = RecoveryStore(folder: folder)
        let take = Take(track: UUID(), path: "/take.wav", start: 2.5)
        try store.write(Project(), package: nil, takes: [take])
        XCTAssertEqual(store.read()?.takes, [take])
        try store.write(Project(), package: nil)
        XCTAssertEqual(store.read()?.takes, [])
    }
}
