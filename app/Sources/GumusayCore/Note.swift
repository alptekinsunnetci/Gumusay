// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A note of a clip. Its times are in quarter notes, so that it stays on its
/// beat when the tempo changes.
public struct Note: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    /// From where the clip begins, if nothing was trimmed from it.
    public var start: Double
    public var length: Double
    /// As in MIDI: 60 is the C in the middle, C3 here as in Logic.
    public var pitch: Int
    /// 1 to 127.
    public var velocity: Int

    public init(id: UUID = UUID(), start: Double, length: Double, pitch: Int, velocity: Int = 100) {
        (self.id, self.start, self.length) = (id, start, length)
        self.pitch = min(max(0, pitch), 127)
        self.velocity = min(max(1, velocity), 127)
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(UUID.self, forKey: .id), start: try values.decode(Double.self, forKey: .start),
                  length: try values.decode(Double.self, forKey: .length), pitch: try values.decode(Int.self, forKey: .pitch),
                  velocity: try values.decode(Int.self, forKey: .velocity))
    }

    public var end: Double { start + length }

    public static let shortest = 1.0 / 32

    public static func name(of pitch: Int) -> String {
        ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"][pitch % 12] + String(pitch / 12 - 2)
    }

    public static func isBlack(_ pitch: Int) -> Bool { [1, 3, 6, 8, 10].contains(pitch % 12) }
}

/// What the piano roll does with notes. `ids` are the selected ones; the
/// others stay as they are.
public enum NoteEditing {
    /// Moves notes together: none before `first` or beyond the highest and
    /// the lowest pitch.
    public static func moved(_ notes: [Note], _ ids: Set<UUID>, by quarters: Double, semitones: Int, first: Double) -> [Note] {
        let selected = notes.filter { ids.contains($0.id) }
        guard let start = selected.map(\.start).min(), let low = selected.map(\.pitch).min(), let high = selected.map(\.pitch).max() else { return notes }
        let quarters = max(quarters, min(0, first - start))
        let semitones = min(max(semitones, -low), 127 - high)
        return changed(notes, ids) {
            $0.start += quarters
            $0.pitch += semitones
        }
    }

    public static func lengthened(_ notes: [Note], _ ids: Set<UUID>, by quarters: Double) -> [Note] {
        changed(notes, ids) { $0.length = max(Note.shortest, $0.length + quarters) }
    }

    public static func changed(_ notes: [Note], _ ids: Set<UUID>, _ change: (inout Note) -> Void) -> [Note] {
        notes.map { note in
            guard ids.contains(note.id) else { return note }
            var note = note
            change(&note)
            return note
        }
    }

    public static func louder(_ notes: [Note], _ ids: Set<UUID>, by steps: Int) -> [Note] {
        changed(notes, ids) { $0.velocity = min(max(1, $0.velocity + steps), 127) }
    }

    /// Moves the beginnings to the nearest lines of a grid. The ends move
    /// with them. `origin` is where a line of the grid is.
    public static func quantized(_ notes: [Note], _ ids: Set<UUID>, step: Double, origin: Double = 0) -> [Note] {
        guard step > 0 else { return notes }
        return quantized(notes, ids) { origin + (($0 - origin) / step).rounded() * step }
    }

    /// `line` is the line nearest to a time.
    public static func quantized(_ notes: [Note], _ ids: Set<UUID>, line: (Double) -> Double) -> [Note] {
        changed(notes, ids) { $0.start = line($0.start) }
    }

    /// Repeats notes right behind them, from the next line of the grid on.
    /// Returns all notes and the ids of the new ones.
    public static func duplicated(_ notes: [Note], _ ids: Set<UUID>, step: Double) -> (notes: [Note], new: Set<UUID>) {
        let selected = notes.filter { ids.contains($0.id) }
        guard step > 0, let start = selected.map(\.start).min(), let end = selected.map(\.end).max() else { return (notes, []) }
        let distance = max(step, ((end - start) / step - 0.001).rounded(.up) * step)
        let copies = selected.map { Note(start: $0.start + distance, length: $0.length, pitch: $0.pitch, velocity: $0.velocity) }
        return (notes + copies, Set(copies.map(\.id)))
    }
}

/// Where the piano roll draws notes, and what is under the mouse: both ask
/// here, so that they always agree. x and y are from the corner where the
/// clip begins and the highest key is.
public struct PianoRollLayout: Equatable, Sendable {
    public var pointsPerQuarter: Double
    public var rowHeight: Double
    /// The time at x = 0, in the quarter notes of the clip.
    public var first: Double
    public static let handle = 6.0

    public init(pointsPerQuarter: Double, rowHeight: Double, first: Double) {
        (self.pointsPerQuarter, self.rowHeight, self.first) = (pointsPerQuarter, rowHeight, first)
    }

    public var height: Double { 128 * rowHeight }
    public func x(_ time: Double) -> Double { (time - first) * pointsPerQuarter }
    public func time(_ x: Double) -> Double { first + x / pointsPerQuarter }
    public func y(_ pitch: Int) -> Double { Double(127 - pitch) * rowHeight }
    public func pitch(_ y: Double) -> Int { min(max(0, 127 - Int((y / rowHeight).rounded(.down))), 127) }

    public func frame(_ note: Note) -> CGRect {
        CGRect(x: x(note.start), y: y(note.pitch), width: max(2, note.length * pointsPerQuarter), height: rowHeight)
    }

    public enum Part: Equatable, Sendable { case note, end }

    /// The note at a point; the last one is on top.
    public func hit(_ notes: [Note], _ point: CGPoint) -> (note: Note, part: Part)? {
        for note in notes.reversed() {
            let frame = frame(note)
            let handle = min(Self.handle, frame.width / 3)
            // The end can also be taken from outside, for very short notes.
            guard frame.insetBy(dx: 0, dy: 0).union(CGRect(x: frame.maxX, y: frame.minY, width: 2, height: frame.height)).contains(point) else { continue }
            return (note, point.x >= frame.maxX - handle ? .end : .note)
        }
        return nil
    }

    public func notes(_ notes: [Note], in area: CGRect) -> Set<UUID> {
        Set(notes.filter { frame($0).intersects(area) }.map(\.id))
    }
}
