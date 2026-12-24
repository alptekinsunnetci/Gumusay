// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A setting that changes with time: straight from point to point, and
/// without a change before the first and after the last. Values are from 0,
/// the bottom of the lane, to 1, its top.
public struct Automation: Codable, Equatable, Sendable {
    public enum Target: Codable, Hashable, Sendable {
        /// The level is 20 ln(value) + 6 dB, so that a straight line is an
        /// even move of a fader.
        case volume
        /// The centre is at 0.5.
        case pan
        case effect(UUID, parameter: String)
    }

    public struct Point: Codable, Equatable, Sendable {
        public var time: Double
        public var value: Double

        public init(time: Double, value: Double) {
            (self.time, self.value) = (max(0, time), min(max(0, value), 1))
        }
    }

    public let target: Target
    /// In order.
    public private(set) var points: [Point]

    public init(target: Target, points: [Point] = []) {
        self.target = target
        self.points = points.sorted { $0.time < $1.time }
    }

    /// nil without points.
    public func value(at time: Double) -> Double? {
        guard let next = points.firstIndex(where: { $0.time > time }) else { return points.last?.value }
        guard next > 0 else { return points[0].value }
        let (a, b) = (points[next - 1], points[next])
        return a.value + (time - a.time) / (b.time - a.time) * (b.value - a.value)
    }

    /// Returns the index of the new point.
    public mutating func add(_ point: Point) -> Int {
        let index = points.firstIndex { $0.time > point.time } ?? points.count
        points.insert(point, at: index)
        return index
    }

    /// Moves a point, but not past its neighbours.
    public mutating func move(_ index: Int, to point: Point) {
        guard points.indices.contains(index) else { return }
        let first = index > 0 ? points[index - 1].time : 0
        let last = index + 1 < points.count ? points[index + 1].time : .infinity
        points[index] = Point(time: min(max(first, point.time), last), value: point.value)
    }

    public mutating func remove(_ index: Int) {
        if points.indices.contains(index) { points.remove(at: index) }
    }

    /// To another tempo.
    mutating func stretch(by ratio: Double, around time: Double = 0) {
        for index in points.indices { points[index].time = max(0, time + (points[index].time - time) * ratio) }
    }

    mutating func move(by seconds: Double) {
        for index in points.indices { points[index].time = max(0, points[index].time + seconds) }
    }

    /// The point near a place in a lane, if there is one within `reach`.
    public func point(near time: Double, _ value: Double, pointsPerSecond: Double, height: Double, reach: Double = 8) -> Int? {
        func distance(_ index: Int) -> Double {
            hypot((points[index].time - time) * pointsPerSecond, (points[index].value - value) * height)
        }
        guard let nearest = points.indices.min(by: { distance($0) < distance($1) }), distance(nearest) <= reach else { return nil }
        return nearest
    }

    // MARK: Volume and pan

    public static func value(ofLevel db: Double) -> Double { db <= Project.silence ? 0 : min(1, exp((db - 6) / 20)) }
    public static func level(_ value: Double) -> Double { value > 0 ? max(Project.silence, 20 * log(value) + 6) : Project.silence }
    public static func value(ofPan pan: Double) -> Double { (pan + 1) / 2 }
    public static func pan(_ value: Double) -> Double { value * 2 - 1 }

    /// "-6.0" for a level, "L 30" for a position, "45 %" for a setting.
    public func text(_ value: Double) -> String {
        switch target {
        case .volume: return FaderScale.text(Self.level(value))
        case .pan:
            let percent = Int((Self.pan(value) * 100).rounded())
            return percent == 0 ? "C" : percent < 0 ? "L \(-percent)" : "R \(percent)"
        case .effect: return "\(Int((value * 100).rounded())) %"
        }
    }
}
