// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How fast music is and how its beats are counted. Its bars begin at 0; where
/// they are in a song whose tempo changes says TempoMap.
public struct Tempo: Codable, Hashable, Sendable {
    public static let range = 20.0...300.0
    public static let units = [2, 4, 8, 16]

    /// Quarter notes per minute.
    public var bpm: Double { didSet { bpm = Self.valid(bpm) } }
    /// The signature: a bar has `beats` notes of the length 1/`unit`.
    public var beats: Int
    public var unit: Int

    public init(bpm: Double = 120, beats: Int = 4, unit: Int = 4) {
        self.bpm = Self.valid(bpm)
        self.beats = min(max(1, beats), 32)
        self.unit = Self.units.contains(unit) ? unit : 4
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(bpm: try values.decode(Double.self, forKey: .bpm), beats: try values.decode(Int.self, forKey: .beats),
                  unit: try values.decode(Int.self, forKey: .unit))
    }

    /// The same music faster or slower, also beyond what can be set.
    func played(at speed: Double) -> Tempo { Tempo(unchecked: bpm * speed, beats: beats, unit: unit) }

    private init(unchecked bpm: Double, beats: Int, unit: Int) { (self.bpm, self.beats, self.unit) = (bpm, beats, unit) }

    private static func valid(_ bpm: Double) -> Double { min(max(range.lowerBound, bpm), range.upperBound) }

    /// In seconds.
    public var quarter: Double { 60 / bpm }
    public var beat: Double { quarter * 4 / Double(unit) }
    public var bar: Double { beat * Double(beats) }

    /// Bar, beat and sixteenth, all counted from 1. The bars of a count-in
    /// are 0 and -1.
    public func position(_ seconds: Double, firstBar: Int = 0) -> String {
        let sixteenth = quarter / 4
        // What is a hair before a line because of rounding belongs to it.
        let time = seconds + 0.000_01
        let bars = (time / bar).rounded(.down)
        let inBar = time - bars * bar
        let beats = (inBar / beat).rounded(.down)
        return "\(firstBar + Int(bars) + 1).\(Int(beats) + 1).\(Int((inBar - beats * beat) / sixteenth) + 1)"
    }

    /// The distance in seconds between two marks of a ruler that are at
    /// least `spacing` points apart: a beat, or 1, 2, 4… bars.
    public func rulerStep(pointsPerSecond: Double, spacing: Double = 60) -> Double {
        beat * pointsPerSecond >= spacing ? beat : SnapGrid.bar.step(self, pointsPerSecond: pointsPerSecond, spacing: spacing) ?? bar
    }

    /// "3" where the third bar begins, "3.2" at its second beat.
    public func rulerText(_ seconds: Double, firstBar: Int = 0) -> String {
        let beatsSoFar = Int((seconds / beat).rounded())
        let (bar, beat) = beatsSoFar.quotientAndRemainder(dividingBy: beats)
        return beat == 0 ? "\(firstBar + bar + 1)" : "\(firstBar + bar + 1).\(beat + 1)"
    }
}

/// The lines that dragged things snap to.
public enum SnapGrid: String, CaseIterable, Sendable {
    case off, bar, beat, eighth, triplet, sixteenth

    /// The distance of the lines in seconds. If they would be too close to
    /// each other on the screen it is a larger one.
    public func step(_ tempo: Tempo, pointsPerSecond: Double, spacing: Double = 10) -> Double? {
        let quarter = tempo.quarter
        let steps: [Double]
        switch self {
        case .off: return nil
        case .bar: steps = []
        case .beat: steps = [tempo.beat]
        case .eighth: steps = [quarter / 2, tempo.beat]
        case .triplet: steps = [quarter / 3, tempo.beat]
        case .sixteenth: steps = [quarter / 4, quarter / 2, tempo.beat]
        }
        if let step = steps.first(where: { $0 * pointsPerSecond >= spacing }) { return step }
        var step = tempo.bar
        while step * pointsPerSecond < spacing { step *= 2 }
        return step
    }
}

/// The part of a song that is repeated.
public struct Loop: Codable, Hashable, Sendable {
    public static let shortest = 0.1
    /// The engine does not record round after round in a shorter one.
    public static let shortestRecorded = 2.0

    public var start: Double
    public var end: Double
    public var on: Bool

    public init(start: Double, end: Double, on: Bool = true) {
        (self.start, self.end, self.on) = (max(0, start), max(0, end), on)
    }

    public var isValid: Bool { start >= 0 && end - start >= Self.shortest && end.isFinite }

    public enum Part: Equatable, Sendable { case new, start, end, whole }

    /// What the mouse takes hold of at a time; `reach` is how near it has to
    /// be to an end.
    public func part(at time: Double, reach: Double) -> Part {
        if abs(time - end) <= reach { return .end }
        if abs(time - start) <= reach { return .start }
        return start < time && time < end ? .whole : .new
    }

    /// The loop after a drag of one of its parts. `line` is the grid line
    /// nearest to a time.
    public static func dragged(_ old: Loop?, _ part: Part, from: Double, to: Double, line: (Double) -> Double) -> Loop? {
        var new: Loop
        switch part {
        case .new:
            let (a, b) = (line(from), line(to))
            new = Loop(start: min(a, b), end: max(a, b))
        case .start:
            guard let old else { return nil }
            new = Loop(start: min(line(to), old.end - shortest), end: old.end, on: old.on)
        case .end:
            guard let old else { return nil }
            new = Loop(start: old.start, end: max(line(to), old.start + shortest), on: old.on)
        case .whole:
            guard let old else { return nil }
            let start = max(0, line(old.start + to - from))
            new = Loop(start: start, end: start + old.end - old.start, on: old.on)
        }
        return new.isValid ? new : nil
    }
}

/// Finds the tempo from taps on a key.
public struct TapTempo: Sendable {
    private var taps: [Double] = []

    public init() {}

    /// Returns the tempo so far, from the second tap on. After a pause it
    /// starts again.
    public mutating func tap(at time: Double) -> Double? {
        if let last = taps.last, time - last > 2 { taps = [] }
        taps.append(time)
        taps = taps.suffix(9)
        guard let first = taps.first, taps.count > 1, time > first else { return nil }
        return (Double(taps.count - 1) * 60 / (time - first)).rounded()
    }
}
