// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class AutomationTests: XCTestCase {
    private let ramp = Automation(target: .volume, points: [.init(time: 3, value: 1), .init(time: 1, value: 0)])

    func testValues() {
        XCTAssertNil(Automation(target: .pan).value(at: 1))
        XCTAssertEqual([0, 1, 2, 3, 9].map { ramp.value(at: $0) }, [0, 0, 0.5, 1, 1])
        let jump = Automation(target: .pan, points: [.init(time: 1, value: 0.2), .init(time: 1, value: 0.8)])
        XCTAssertEqual([0.9, 1, 1.1].map { jump.value(at: $0) }, [0.2, 0.8, 0.8])
    }

    func testPoints() {
        var ramp = ramp
        XCTAssertEqual(ramp.add(.init(time: 2, value: 5)), 1)
        XCTAssertEqual(ramp.points[1], .init(time: 2, value: 1))
        ramp.move(1, to: .init(time: 9, value: 0.3))
        XCTAssertEqual(ramp.points[1], .init(time: 3, value: 0.3), "not past the next point")
        ramp.move(0, to: .init(time: -4, value: 0.1))
        XCTAssertEqual(ramp.points[0], .init(time: 0, value: 0.1))
        ramp.move(7, to: .init(time: 0, value: 0))
        ramp.remove(1)
        XCTAssertEqual(ramp.points.count, 2)
    }

    func testFindsThePointUnderTheMouse() {
        XCTAssertEqual(ramp.point(near: 2.95, 0.95, pointsPerSecond: 100, height: 80), 1)
        XCTAssertNil(ramp.point(near: 2.9, 0.95, pointsPerSecond: 100, height: 80))
        XCTAssertNil(Automation(target: .pan).point(near: 0, 0, pointsPerSecond: 100, height: 80))
    }

    func testLevels() {
        for level in [-59.0, -12, 0, 6] { XCTAssertEqual(Automation.level(Automation.value(ofLevel: level)), level, accuracy: 1e-9) }
        XCTAssertEqual(Automation.value(ofLevel: Project.silence), 0)
        XCTAssertEqual(Automation.level(0), Project.silence)
        XCTAssertEqual(ramp.text(1), "+6.0")
        XCTAssertEqual(ramp.text(0), "-∞")
        let pan = Automation(target: .pan)
        XCTAssertEqual([0, 0.35, 0.5, 1].map(pan.text), ["L 100", "L 30", "C", "R 100"])
    }

    func testOnATrack() throws {
        var track = Project.Track(name: "A")
        let effect = Project.Effect(plugin: "p", name: "EQ")
        track.effects = [effect]
        track.set(ramp)
        track.set(Automation(target: .effect(effect.id, parameter: "gain"), points: ramp.points))
        track.set(Automation(target: .pan))
        XCTAssertEqual(track.automation.count, 2)
        XCTAssertEqual(try JSONDecoder().decode(Project.Track.self, from: JSONEncoder().encode(track)), track)
        track.removeEffect(effect.id)
        XCTAssertEqual(track.automation, [ramp])
        track.set(Automation(target: .volume))
        XCTAssertEqual(track, { var plain = Project.Track(id: track.id, name: "A"); plain.effects = []; return plain }())
    }
}
