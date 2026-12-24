// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class MakamTests: XCTestCase {
    private func makam(_ id: String, tonic: Int) -> Intonation { Intonation(Makam.all.first { $0.id == id }!, tonic: tonic) }

    func testEveryNoteHasAKeyOfItsOwn() {
        XCTAssertEqual(Set(Makam.all.map(\.id)).count, Makam.all.count)
        for makam in Makam.all {
            XCTAssertEqual(makam.commas, makam.commas.sorted())
            XCTAssertTrue(makam.commas.allSatisfy { 0..<53 ~= $0 })
            for tonic in 0..<12 {
                let intonation = Intonation(makam, tonic: tonic)
                XCTAssertEqual(intonation.notes.count, makam.commas.count, makam.id)
                XCTAssertTrue(intonation.isPlain)
                XCTAssertTrue(intonation.cents.allSatisfy { abs($0) <= Intonation.most })
                for (note, cents) in intonation.cents.enumerated() where !intonation.notes.contains(note) { XCTAssertEqual(cents, 0) }
                // From the first note up, each key sounds as many commas higher.
                let scale = intonation.scale(from: 5)
                XCTAssertEqual(scale.count, makam.commas.count + 1)
                for (key, commas) in zip(scale, makam.commas + [53]) {
                    XCTAssertEqual(100 * (intonation.place(of: key) - intonation.place(of: scale[0])), Double(commas) * Makam.comma, accuracy: 0.11, makam.id)
                }
            }
        }
    }

    func testPlaces() {
        let rast = makam("rast", tonic: 7)
        XCTAssertEqual(rast.cents[11], -15.1, accuracy: 0.01) // segâh
        XCTAssertEqual(rast.place(of: 71), 70.849, accuracy: 1e-9)
        // The same segâh is the karar of its own makam.
        XCTAssertEqual(makam("segah", tonic: 11).cents[11], rast.cents[11])
        let ussak = makam("ussak", tonic: 9)
        XCTAssertEqual(ussak.cents[11], -41.5, accuracy: 0.01)
        XCTAssertEqual(ussak.nearest(to: 70.6).key, 71)
        XCTAssertEqual(ussak.nearest(to: 70.6).cents, 1.5, accuracy: 0.01)
        XCTAssertEqual(ussak.nearest(to: 70.05).key, 70)
        XCTAssertEqual(ussak.nearest(to: 70.05, onlyMakam: true).key, 71)
    }

    func testProject() throws {
        var project = Project()
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(project), as: UTF8.self).contains("intonation"))
        let before = project
        var hicaz = makam("hicaz", tonic: 9)
        project.intonation = hicaz
        XCTAssertFalse(project.isSameSong(as: before))
        hicaz.set(-80, of: 10)
        XCTAssertEqual(hicaz.cents[10], -50)
        XCTAssertFalse(hicaz.isPlain)
        project.intonation = hicaz
        let read = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(read.intonation, hicaz)
        XCTAssertEqual(read.intonation?.makam?.name, "Hicaz")
        XCTAssertNil(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(before)).intonation)
        XCTAssertThrowsError(try JSONDecoder().decode(Intonation.self, from: Data(#"{"makam":"rast","tonic":7,"cents":[1],"notes":[7]}"#.utf8)))
        XCTAssertNil(try JSONDecoder().decode(Intonation.self, from: Data(#"{"makam":"later","tonic":7,"cents":[0,0,0,0,0,0,0,0,0,0,0,0],"notes":[7]}"#.utf8)).makam)
    }

    /// A voice goes to the notes of the makam, not to those of a piano.
    func testVoice() {
        let ussak = makam("ussak", tonic: 9)
        func one(_ key: Double, _ transposed: Double = 0) -> PitchCorrection {
            PitchCorrection(SungPitch(keys: [Double?](repeating: key, count: 100)), scale: Key(note: 0, minor: false), intonation: ussak, transposed: transposed)
        }
        XCTAssertEqual(one(70.8).target(of: one(70.8).notes[0]), 71)
        XCTAssertEqual(one(70.8).result[50] ?? 0, 70.585, accuracy: 1e-6)
        XCTAssertEqual(one(70.2).result[50] ?? 0, 70.585, accuracy: 1e-6) // B flat is not in it
        XCTAssertEqual(one(68.8, 2).result[50] ?? 0, 70.585, accuracy: 1e-6)
        XCTAssertEqual(one(69.2).result[50] ?? 0, 69, accuracy: 1e-6)
        XCTAssertTrue(one(60).isAllowed(72))
        XCTAssertFalse(one(60).isAllowed(70))
        var chosen = one(70.8)
        chosen.notes[0].chosen = 70
        XCTAssertEqual(chosen.result[50] ?? 0, 70, accuracy: 1e-6)
    }

    func testTuner() {
        var tuner = Tuner(rate: 48000)
        let frequency = SungPitch.frequency(ofKey: 70.585), sound = (0..<12000).map { Float(0.2 * sin(2 * .pi * frequency * Double($0) / 48000)) }
        tuner.add(sound)
        _ = tuner.read()
        XCTAssertEqual(tuner.read()?.cents ?? 0, -41.5, accuracy: 0.5)
        let reading = tuner.read(intonation: makam("ussak", tonic: 9))
        XCTAssertEqual(reading?.key, 71)
        XCTAssertEqual(reading?.isInTune, true)
    }
}
