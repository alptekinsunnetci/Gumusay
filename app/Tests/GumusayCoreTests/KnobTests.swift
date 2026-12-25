// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class KnobTests: XCTestCase {
    private func cc(_ number: Int, _ channel: Int = 1) -> Knob { Knob(channel: channel, number: number) }

    func testPositions() {
        XCTAssertEqual([0, 64, 127, 200, -4].map(Knob.position), [0, 0.5, 1, 1, 0])
        XCTAssertEqual((0..<127).filter { Knob.position(of: $0) >= Knob.position(of: $0 + 1) }, [])
        XCTAssertEqual([cc(7).name, cc(7, 3).name], ["CC 7", "CC 7 (3)"])
        XCTAssertFalse(cc(64).canBeLinked || cc(120).canBeLinked)
    }

    func testAKnobInEveryProject() throws {
        var map = KnobMap()
        for number in [70, 71, 72, 71] { map.add(cc(number), to: .levels) }
        map.add(cc(80), to: .pans)
        map.add(cc(90), to: .button(.play))
        map.add(cc(91), to: .button(.play))
        map.add(cc(64), to: .master)
        XCTAssertEqual(map.knobs(at: .levels), [cc(70), cc(71), cc(72)])
        XCTAssertEqual(map.knobs(at: .button(.play)), [cc(91)])
        XCTAssertNil(map.place(of: cc(90)))
        XCTAssertEqual(map.knobs(at: .master), [])
        let found = try XCTUnwrap(map.place(of: cc(71)))
        XCTAssertTrue(found.place == .levels && found.index == 1)
        // It leaves the place where it was.
        map.add(cc(71), to: .master)
        XCTAssertEqual(map.knobs(at: .levels), [cc(70), cc(72)])
        XCTAssertEqual(try JSONDecoder().decode(KnobMap.self, from: JSONEncoder().encode(map)), map)
        map.clear(.levels)
        map.clear(.master)
        XCTAssertEqual(map.knobs(at: .levels) + map.knobs(at: .master), [])
    }

    func testAKnobInOneProject() throws {
        var project = Project()
        project.tracks = [Project.Track(name: "A"), Project.Track(name: "B")]
        let (a, b) = (project.tracks[0].id, project.tracks[1].id)
        project.link(cc(20), to: .volume(a))
        project.link(cc(21), to: .pan(a))
        project.link(cc(20), to: .volume(b))
        XCTAssertNil(project.knob(for: .volume(a)))
        XCTAssertEqual(project.target(of: cc(20)), .volume(b))
        project.link(cc(22), to: .volume(b))
        XCTAssertNil(project.target(of: cc(20)))
        project.link(cc(66), to: .mute(a))
        XCTAssertNil(project.knob(for: .mute(a)))
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)).knobs, project.knobs)

        project.update(track: a) { ($0.pan, $0.volume) = (-0.5, 0) }
        XCTAssertEqual(project.position(of: .pan(a)), 0.25)
        XCTAssertEqual(try XCTUnwrap(project.position(of: .volume(a))), 0.82, accuracy: 1e-9)
        // A track that is gone moves no more, and comes back with an undo.
        project.tracks.removeLast()
        XCTAssertNil(project.target(of: cc(22)))
        XCTAssertEqual(project.shownKnobs.map(\.target), [.pan(a)])
        project.link(nil, to: .pan(a))
        XCTAssertEqual(project.knobs, [])
    }

    func testNothingJumps() {
        var pickup = KnobPickup()
        let knob = cc(20)
        // The setting is at 0.8, the knob comes from below.
        XCTAssertFalse(pickup.takes(knob, at: 0.1, now: 0.8))
        XCTAssertEqual(pickup.waiting, knob)
        XCTAssertFalse(pickup.takes(knob, at: 0.6, now: 0.8))
        XCTAssertTrue(pickup.takes(knob, at: 0.9, now: 0.8)) // past it
        XCTAssertNil(pickup.waiting)
        XCTAssertTrue(pickup.takes(knob, at: 0.2, now: 0.9)) // and now it holds it, also in a fast turn
        // The mouse moves it away.
        XCTAssertFalse(pickup.takes(knob, at: 0.25, now: 0.5))
        // Another one that is there already.
        XCTAssertTrue(pickup.takes(cc(21), at: 0.51, now: 0.5))
    }
}
