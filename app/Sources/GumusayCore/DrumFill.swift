// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What a drummer plays at the end of a bar to lead over to what comes next.
/// It is written like a `Rhythm`, in sixteenths, and ends with the bar.
public struct DrumFill: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// For darbuka and the like instead of a drum kit.
    public let isForHands: Bool
    let lines: [Int: String]

    /// How many sixteenths it has.
    var steps: Int { lines.values.map(\.count).max() ?? 0 }

    private static let kick = 36, snare = 38, floor = 43, foot = 44, open = 46, middle = 47, high = 50
    private static let dum = 36, ke = 37, tek = 38, bendir = 41
    static let crash = 49, closed = 42

    public static var all: [DrumFill] { [
        DrumFill(id: "short", name: L("Kısa"), isForHands: false, lines: [kick: "X...", snare: ".xxX"]),
        DrumFill(id: "snare", name: L("Trampet"), isForHands: false, lines: [kick: "X...X...", snare: "o.xxxxXX"]),
        DrumFill(id: "toms", name: L("Tomlar"), isForHands: false, lines: [kick: "X...X...X...", snare: "xxX.........", high: "....xxx.....", middle: ".......xx...", floor: ".........xXX"]),
        DrumFill(id: "rise", name: L("Yükselen"), isForHands: false, lines: [kick: "X...X...X...X...", snare: "o.o.o.o.xxxxXXXX"]),
        DrumFill(id: "stops", name: L("Kesik"), isForHands: false, lines: [kick: "X..X..X.....", snare: "X..X..X...xX", open: "x..x..x....."]),
        DrumFill(id: "tek", name: L("Tek ke"), isForHands: true, lines: [dum: "X.......", tek: "..x.x.xX", ke: "...x.x.."]),
        DrumFill(id: "dum", name: L("Düm tek"), isForHands: true, lines: [dum: "X..X..X.....", tek: ".x..x...x.XX", ke: "..x..x.x.x..", bendir: "X...........",]),
    ] }

    /// The one that suits a track: long before a part in which all play.
    public static func suited(to instrument: Project.Effect, isLong: Bool) -> DrumFill {
        let fits = all.filter { $0.suits(instrument) }
        return fits.first { $0.id == (isLong ? "toms" : "snare") } ?? fits[isLong ? fits.count - 1 : 0]
    }

    public func suits(_ instrument: Project.Effect) -> Bool { instrument.plugin.hasSuffix(Rhythm.Kit.hands.rawValue) == isForHands }
}

extension Project {
    /// The bar that a fill for a clip goes into: the one at a time if the clip
    /// is heard there, or else its last.
    public func barForFill(in id: UUID, near time: Double) -> Range<Double>? {
        guard let clip = clip(id), clip.hasNotes else { return nil }
        let map = tempoMap, inside = time > clip.start - 0.001 && time < clip.end - 0.001
        var bar = map.bar(at: inside ? time : clip.end - 0.002)
        // A clip often ends a little behind its last bar.
        if !inside, bar > 0, map.start(ofBar: bar) > clip.start + 0.001, clip.end - map.start(ofBar: bar) < (map.start(ofBar: bar + 1) - map.start(ofBar: bar)) / 4 { bar -= 1 }
        return map.start(ofBar: bar)..<map.start(ofBar: bar + 1)
    }

    /// The clips of drums that play up to a section, with the bar before it.
    public func placesForFill(into section: UUID) -> [(clip: UUID, instrument: Effect, bar: Range<Double>)] {
        guard var start = self.section(section)?.start, start > 0.1 else { return [] }
        // It can begin a little behind the bar line.
        let line = tempoMap.barStart(at: start - 0.01)
        if line > 0.1, start - line < (tempoMap.barEnd(at: line + 0.01) - line) / 4 { start = line }
        let bar = tempoMap.barStart(at: start - 0.01)..<start
        return tracks.compactMap { track in
            guard let instrument = track.instrument, instrument.isDrums,
                  let clip = track.clips.first(where: { $0.hasNotes && !$0.mute && $0.start < start - 0.01 && $0.end > start - 0.01 }) else { return nil }
            return (clip.id, instrument, bar)
        }
    }

    public mutating func fill(into section: UUID) {
        for place in placesForFill(into: section) { add(.suited(to: place.instrument, isLong: true), to: place.clip, bar: place.bar) }
    }

    /// Lets the drums of a clip play a fill at the end of a bar, in the place
    /// of what they played there, and begin the next bar with a cymbal if they
    /// go on. Returns whether there was room for it.
    @discardableResult
    public mutating func add(_ fill: DrumFill, to id: UUID, bar: Range<Double>) -> Bool {
        guard let clip = clip(id), clip.hasNotes, let row = trackIndex(ofClip: id) else { return false }
        let map = tempoMap, origin = origin(of: clip)
        let end = map.quarters(at: min(bar.upperBound, clip.end)), first = max(map.quarters(at: max(bar.lowerBound, clip.start)), end - Double(fill.steps) / 4)
        guard end - first > 0.24 else { return false }
        // Nobody plays exactly on the beat: a hit a little before belongs to it.
        let hair = 1e-4, early = 0.06
        var new = clip.notes.filter { origin + $0.start < first - early || origin + $0.start >= end - early }
        for (key, line) in fill.lines.sorted(by: { $0.key < $1.key }) {
            for (step, sign) in line.enumerated() {
                let place = end - Double(line.count - step) / 4
                guard place > first - hair, let velocity = Rhythm.velocities[sign] else { continue }
                new.append(Note(start: place - origin, length: 0.25, pitch: key, velocity: velocity))
            }
        }
        setNotes(new.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }, of: id)

        // The bar after it, where the drums go on.
        guard !fill.isForHands, let next = tracks[row].clips.first(where: { $0.hasNotes && $0.start < bar.upperBound + 0.001 && $0.end > bar.upperBound + 0.01 }) else { return true }
        let one = map.quarters(at: bar.upperBound) - self.origin(of: next)
        func isThere(_ note: Note) -> Bool { abs(note.start - one) < early }
        guard next.notes.contains(where: isThere), !next.notes.contains(where: { isThere($0) && $0.pitch == DrumFill.crash }) else { return true }
        setNotes(next.notes.filter { !(isThere($0) && $0.pitch == DrumFill.closed) } + [Note(start: one, length: 0.25, pitch: DrumFill.crash, velocity: 110)], of: next.id)
        return true
    }
}
