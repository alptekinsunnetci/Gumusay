// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class PartTests: XCTestCase {
    func testArguments() {
        var request = PartRequest(instrument: .bass, start: 4, length: 8.5, tempo: Tempo(bpm: 99.6, beats: 3, unit: 4), seed: 5)
        XCTAssertEqual(request.arguments, [
            "part", "--instrument", "bass", "--description", PartInstrument.bass.description,
            "--seed", "5", "--from", "4.0", "--length", "8.5", "--tempo", "100", "--beats", "3",
        ])
        request.description = " funky slap bass\n"
        request.key = Key(note: 3, minor: true)
        request.tempo.beats = 7
        XCTAssertEqual(request.arguments.dropFirst(3).prefix(2), ["--description", "funky slap bass"])
        XCTAssertEqual(request.arguments.suffix(2), ["--key", "Eb minor"])
        XCTAssertFalse(request.arguments.contains("--beats"), "the model does not know bars of seven")
    }

    func testKeys() {
        XCTAssertEqual(Key.all.count, 24)
        XCTAssertEqual(Set(Key.all.map(\.text)).count, 24)
        XCTAssertEqual(Key.all.first?.text, "C major")
    }

    func testOnlyTheFirstIsHeard() {
        var project = Project()
        let files = (0..<3).map { project.addFile("/part \($0).wav", length: 8) }
        let clips = project.addParts(files, name: "Bas", start: 4)
        XCTAssertEqual(project.tracks.map(\.name), ["Bas 1", "Bas 2", "Bas 3"])
        XCTAssertEqual(project.tracks.map(\.mute), [false, true, true])
        XCTAssertEqual(project.tracks.flatMap(\.clips).map(\.id), clips)
        XCTAssertTrue(project.tracks.flatMap(\.clips).allSatisfy { $0.start == 4 && $0.length == 8 })

        project.addParts([files[0]], name: "Bas", start: 0)
        XCTAssertEqual(project.tracks.last?.name, "Bas")
        XCTAssertEqual(project.tracks.last?.mute, false)
    }
}
