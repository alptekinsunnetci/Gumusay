// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Automation that is written while a fader or a knob moves and the song
/// plays, from the first move until it is let go. Before and after that the
/// automation stays as it was.
public struct AutomationPass: Sendable {
    public let target: Automation.Target
    private let before: Automation?
    private let first: Automation.Point
    private var points: [Automation.Point] = []
    /// How often the hand is looked at, at least.
    private static let step = 0.04
    /// The way back to what was there before.
    static let back = 0.1
    /// So much away from the hand nobody hears.
    private static let near = 0.004

    /// `value` is where the setting is, before it moves.
    public init(target: Automation.Target, before: Automation?, value: Double, at time: Double) {
        (self.target, self.before) = (target, before)
        first = Automation.Point(time: time, value: before?.value(at: time) ?? value)
    }

    public var end: Double { points.last?.time ?? first.time }

    /// The song has to go on: after a jump back there has to be a new pass.
    public mutating func add(_ value: Double, at time: Double) {
        guard time >= end else { return }
        let last = points.last ?? first
        // It was held until now, and did not glide here. On a busy Mac a glide
        // is seen less often.
        if time - last.time > 4 * Self.step { points.append(Automation.Point(time: time - Self.step, value: last.value)) }
        points.append(Automation.Point(time: time, value: value))
    }

    /// With what was there before, if the hand lets go now.
    public func finished(at time: Double) -> Automation {
        let last = points.last ?? first, end = max(time, last.time)
        let written = Self.thinned([first] + points + [Automation.Point(time: end, value: last.value)])
        guard let before, let after = before.value(at: end + Self.back) else { return Automation(target: target, points: written) }
        return Automation(target: target, points: before.points.filter { $0.time < first.time } + written
            + [Automation.Point(time: end + Self.back, value: after)] + before.points.filter { $0.time > end + Self.back })
    }

    /// Only the points that a line through the others would miss.
    static func thinned(_ points: [Automation.Point]) -> [Automation.Point] {
        guard points.count > 2, let first = points.first, let last = points.last else {
            return points.count == 2 && points[0] == points[1] ? [points[0]] : points
        }
        let length = last.time - first.time
        func miss(_ point: Automation.Point) -> Double {
            abs(point.value - (length > 0 ? first.value + (point.time - first.time) / length * (last.value - first.value) : first.value))
        }
        let worst = points.indices.dropFirst().dropLast().max { miss(points[$0]) < miss(points[$1]) }!
        guard miss(points[worst]) > near else { return thinned([first, last]) }
        return thinned(Array(points[...worst])) + thinned(Array(points[worst...])).dropFirst()
    }
}
