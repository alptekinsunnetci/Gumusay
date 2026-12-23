// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Where a level is on a fader: near 0 dB, where most of the mixing happens,
/// a decibel is longer than far below it.
public enum FaderScale {
    private static let points: [(level: Double, position: Double)] = [
        (Project.silence, 0), (-40, 0.12), (-20, 0.36), (-10, 0.56), (0, 0.82), (Project.loudest, 1),
    ]

    /// From 0 to 1.
    public static func position(of level: Double) -> Double { convert(level, from: \.level, to: \.position) }
    public static func level(at position: Double) -> Double { convert(position, from: \.position, to: \.level) }

    private typealias Column = KeyPath<(level: Double, position: Double), Double>

    private static func convert(_ value: Double, from: Column, to: Column) -> Double {
        let upper = points.dropFirst().first { value <= $0[keyPath: from] } ?? points[points.count - 1]
        let lower = points.last { $0[keyPath: from] < upper[keyPath: from] } ?? points[0]
        let share = (value - lower[keyPath: from]) / (upper[keyPath: from] - lower[keyPath: from])
        return lower[keyPath: to] + min(max(0, share), 1) * (upper[keyPath: to] - lower[keyPath: to])
    }

    /// "+1.5", "-12.0", or "-∞" for a fader that is off.
    public static func text(_ level: Double) -> String {
        level <= Project.silence ? "-∞" : String(format: "%+.1f", level)
    }
}
