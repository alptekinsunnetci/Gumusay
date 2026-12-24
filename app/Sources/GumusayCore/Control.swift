// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What a pedal or a wheel of a keyboard does while the notes of a clip play.
/// It has its value until the next one of its kind.
public struct Control: Codable, Hashable, Sendable {
    /// A controller of MIDI, by its number, or the pitch wheel.
    public struct Kind: RawRepresentable, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let modulation = Kind(rawValue: 1), expression = Kind(rawValue: 11), sustain = Kind(rawValue: 64)
        public static let bend = Kind(rawValue: 128)
        /// Those that belong to the notes. The others are for the levels of a
        /// mixer and the settings of an instrument, which are elsewhere here.
        static let kept: Set<Int> = [1, 2, 4, 11, 64, 66, 67, 71, 74, 128]

        public var isKept: Bool { Self.kept.contains(rawValue) }
        public var isPedal: Bool { (64...69).contains(rawValue) }
        public var highest: Int { self == .bend ? 16383 : 127 }
        /// As if nobody touched it.
        public var neutral: Int { self == .bend ? 8192 : self == .expression ? 127 : 0 }
        /// Pedals are down or up.
        func isNeutral(_ value: Int) -> Bool { isPedal ? value < 64 : value == neutral }
        func isSame(_ one: Int, _ other: Int) -> Bool { isPedal ? isNeutral(one) == isNeutral(other) : one == other }
    }

    public var kind: Kind
    /// Like the start of a note.
    public var time: Double
    public var value: Int

    public init(_ kind: Kind, at time: Double, _ value: Int) {
        (self.kind, self.time, self.value) = (kind, time, min(max(0, value), kind.highest))
    }
}

/// Works on controls in the order of their times.
public enum ControlEditing {
    private static let hair = 0.000_1

    public static func value(of kind: Control.Kind, in controls: [Control], at time: Double) -> Int {
        controls.last { $0.kind == kind && $0.time <= time + hair }?.value ?? kind.neutral
    }

    /// What happens between two times. A pedal that was down before is down
    /// from the beginning on, and at the end everything is let go.
    static func cut(_ controls: [Control], from: Double, to: Double) -> [Control] {
        var result: [Control] = []
        for kind in Set(controls.map(\.kind)).sorted(by: { $0.rawValue < $1.rawValue }) {
            let before = value(of: kind, in: controls, at: from)
            if !kind.isNeutral(before) { result.append(Control(kind, at: from, before)) }
            let inside = controls.filter { $0.kind == kind && $0.time > from + hair && $0.time < to - hair }
            result += inside
            if !kind.isNeutral(inside.last?.value ?? before) { result.append(Control(kind, at: to, kind.neutral)) }
        }
        return sorted(result)
    }

    static func sorted(_ controls: [Control]) -> [Control] {
        controls.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
    }

    /// Where something is pressed or turned; the last one can go on for ever.
    public static func spans(of kind: Control.Kind, in controls: [Control]) -> [Range<Double>] {
        var spans: [Range<Double>] = [], begin: Double?
        for control in controls where control.kind == kind {
            if kind.isNeutral(control.value) {
                if let start = begin, control.time > start { spans.append(start..<control.time) }
                begin = nil
            } else if begin == nil { begin = control.time }
        }
        return spans + (begin.map { [$0..<Double.infinity] } ?? [])
    }

    /// Gives a kind one value for a while. Afterwards it is as it was.
    public static func set(_ kind: Control.Kind, _ value: Int, from: Double, to: Double, in controls: [Control]) -> [Control] {
        guard to > from else { return controls }
        let before = controls.last { $0.kind == kind && $0.time < from - hair }?.value ?? kind.neutral
        let after = to.isFinite ? self.value(of: kind, in: controls, at: to) : value
        var result = controls.filter { $0.kind != kind || $0.time < from - hair || $0.time > to + hair }
        if !kind.isSame(before, value) { result.append(Control(kind, at: from, value)) }
        if !kind.isSame(after, value) { result.append(Control(kind, at: to, after)) }
        return sorted(result)
    }

    /// Lets go what is pressed or turned at a time.
    public static func removed(_ kind: Control.Kind, at time: Double, in controls: [Control]) -> [Control] {
        guard let span = spans(of: kind, in: controls).first(where: { $0.contains(time) }) else { return controls }
        return set(kind, kind.neutral, from: span.lowerBound, to: span.upperBound, in: controls)
    }

    /// Draws a line between two points, in steps.
    public static func drawn(_ kind: Control.Kind, from: (time: Double, value: Int), to: (time: Double, value: Int), step: Double, in controls: [Control]) -> [Control] {
        let (first, last) = from.time <= to.time ? (from, to) : (to, from)
        var result = controls.filter { $0.kind != kind || $0.time < first.time - hair || $0.time > last.time + hair }
        var now = result.last { $0.kind == kind && $0.time < first.time }?.value ?? kind.neutral
        let count = max(1, Int(((last.time - first.time) / max(step, hair)).rounded(.up)))
        for index in 0...count {
            let share = Double(index) / Double(count), value = Int((Double(first.value) + share * Double(last.value - first.value)).rounded())
            if value != now { result.append(Control(kind, at: first.time + share * (last.time - first.time), value)) }
            now = value
        }
        return sorted(result)
    }
}

extension Project.Clip {
    /// What the pedals and wheels do in the part that is heard, in seconds
    /// from the beginning of the clip.
    public func heardControls(_ map: TempoMap) -> [Control] {
        if controls.isEmpty { return [] }
        let origin = map.quarters(at: start - offset), quarter = map.parts[0].tempo.quarter
        return ControlEditing.cut(controls.map { control in
            var control = control
            control.time = map.isConstant ? control.time * quarter - offset : map.seconds(at: origin + control.time) - start
            return control
        }, from: 0, to: length)
    }
}

extension Project {
    public mutating func setControls(_ controls: [Control], of clip: UUID) {
        updateClips([clip]) { if $0.hasNotes { $0.controls = ControlEditing.sorted(controls) } }
    }
}
