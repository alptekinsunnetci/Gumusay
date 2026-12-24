// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class AutomationPassTests: XCTestCase {
    private typealias Point = Automation.Point

    /// A straight move is a line, and the setting stays where it was left.
    func testAMove() throws {
        var pass = AutomationPass(target: .volume, before: nil, value: 0.5, at: 2)
        for step in 1...30 { pass.add(0.5 + 0.01 * Double(step), at: 2 + Double(step) / 30) }
        let written = pass.finished(at: 4)
        XCTAssertEqual(written.points.count, 3)
        XCTAssertEqual(written.points.map(\.time), [2, 3, 4])
        XCTAssertEqual(try XCTUnwrap(written.value(at: 0)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(written.value(at: 2.5)), 0.65, accuracy: 0.005)
        XCTAssertEqual(try XCTUnwrap(written.value(at: 9)), 0.8, accuracy: 1e-9)
    }

    /// The same on a Mac that has little time to look.
    func testASlowMac() {
        var pass = AutomationPass(target: .volume, before: nil, value: 0.6, at: 2)
        for step in 1...10 { pass.add(0.6 - 0.04 * Double(step), at: 2 + Double(step) * 0.12) }
        XCTAssertEqual(pass.finished(at: 3.5).points.count, 3)
    }

    /// Curves keep their shape with far fewer points.
    func testACurve() {
        func curve(_ time: Double) -> Double { 0.5 + 0.4 * sin(time * 3) }
        var pass = AutomationPass(target: .pan, before: nil, value: 0.5, at: 0)
        for step in 1...300 { pass.add(curve(Double(step) / 30), at: Double(step) / 30) }
        let written = pass.finished(at: 10)
        XCTAssertLessThan(written.points.count, 130)
        for step in 1..<300 { XCTAssertEqual(written.value(at: Double(step) / 30)!, curve(Double(step) / 30), accuracy: 0.005) }
    }

    /// A hand that rests and then moves does not make a slope of the rest.
    func testARest() {
        var pass = AutomationPass(target: .pan, before: nil, value: 0.5, at: 0)
        pass.add(0.6, at: 0.03)
        pass.add(0.9, at: 5)
        let written = pass.finished(at: 5)
        XCTAssertEqual(written.value(at: 4.9)!, 0.6, accuracy: 0.005)
        XCTAssertEqual(written.value(at: 5)!, 0.9, accuracy: 1e-9)
    }

    /// What was there stays, but for the part in which the hand was at work.
    func testOnlyThatPartIsNew() {
        let before = Automation(target: .volume, points: [Point(time: 0, value: 0.2), Point(time: 3, value: 0.9), Point(time: 10, value: 0.4)])
        var pass = AutomationPass(target: .volume, before: before, value: 0.77, at: 2)
        pass.add(0.1, at: 2.05)
        pass.add(0.1, at: 5)
        let written = pass.finished(at: 5.5)
        for time in [0, 1, 1.99, 5.6, 7, 10, 12] { XCTAssertEqual(written.value(at: time)!, before.value(at: time)!, accuracy: 1e-6, "\(time)") }
        for time in [2.1, 3, 4, 5.5] { XCTAssertEqual(written.value(at: time)!, 0.1, accuracy: 0.005, "\(time)") }
        XCTAssertEqual(written.points.map(\.time), written.points.map(\.time).sorted())
    }

    func testThinning() {
        let points = [Point(time: 1, value: 0.5), Point(time: 1, value: 0.5), Point(time: 1, value: 0.5)]
        XCTAssertEqual(AutomationPass.thinned(points), [points[0]])
        XCTAssertEqual(AutomationPass.thinned([Point(time: 1, value: 0.5), Point(time: 1, value: 0.9), Point(time: 2, value: 0.9)]).count, 3)
        // Another order of times is ignored.
        var pass = AutomationPass(target: .pan, before: nil, value: 0.5, at: 4)
        pass.add(0.9, at: 1)
        XCTAssertEqual(pass.finished(at: 1).points, [Point(time: 4, value: 0.5)])
    }
}
