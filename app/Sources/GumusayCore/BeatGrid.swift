// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of a drum track as a grid: a row for each drum and a cell for
/// each step of a bar. The cells only stand for the notes, so that what was
/// played freely stays as it was played.
public struct BeatGrid: Equatable, Sendable {
    /// How far apart the cells are.
    public enum Step: String, CaseIterable, Sendable {
        case eighth, eighthTriplet, sixteenth, sixteenthTriplet, thirtySecond

        /// In quarter notes.
        public var length: Double {
            switch self {
            case .eighth: 1.0 / 2
            case .eighthTriplet: 1.0 / 3
            case .sixteenth: 1.0 / 4
            case .sixteenthTriplet: 1.0 / 6
            case .thirtySecond: 1.0 / 8
            }
        }

        /// Three notes in the time of two swing already.
        public var canSwing: Bool { self == .eighth || self == .sixteenth }

        public var name: String {
            switch self {
            case .eighth: "1/8"
            case .eighthTriplet: L("1/8 üçleme")
            case .sixteenth: "1/16"
            case .sixteenthTriplet: L("1/16 üçleme")
            case .thirtySecond: "1/32"
            }
        }
    }

    public struct Cell: Equatable, Sendable {
        /// In the time of the notes of the clip.
        public let start: Double
        /// From 0 on in its bar.
        public let index: Int
        public let isBeat: Bool
        /// The number of the bar if it begins here, from 1 on.
        public let bar: Int?
        /// Whether swing lets it come later: every second one that has one
        /// before it.
        public var isOff: Bool { index % 2 == 1 }
    }

    public let step: Step
    public let cells: [Cell]
    /// Where the clip ends, in the time of its notes.
    let end: Double
    /// 0.5 is straight, 2/3 is that of a triplet.
    public var swing: Double
    public static let swings = 0.5...0.7

    /// The cells between two times of a clip whose notes begin at `origin` in
    /// the song.
    public init(_ map: TempoMap, origin: Double, first: Double, last: Double, step: Step, swing: Double = 0.5) {
        var cells: [Cell] = []
        for part in map.parts {
            let bar = part.tempo.bar / part.tempo.quarter, beat = part.tempo.beat / part.tempo.quarter
            let end = min(origin + last, map.end(of: part)?.quarter ?? .infinity) - 1e-6
            var number = max(0, Int(((origin + first - part.quarter) / bar + 1e-6).rounded(.down)))
            while part.quarter + Double(number) * bar < end {
                let begin = part.quarter + Double(number) * bar
                var index = 0
                while Double(index) * step.length < bar - 1e-6 {
                    let inBar = Double(index) * step.length, time = begin + inBar
                    if time >= end { break }
                    if time >= origin + first - 1e-6 {
                        cells.append(Cell(start: time - origin, index: index, isBeat: abs((inBar / beat).rounded() * beat - inBar) < 1e-6,
                                          bar: index == 0 ? part.bar + number + 1 : nil))
                    }
                    index += 1
                }
                number += 1
            }
        }
        (self.step, self.cells, self.end, self.swing) = (step, cells, last, step.canSwing ? min(max(Self.swings.lowerBound, swing), Self.swings.upperBound) : 0.5)
    }

    /// When a cell sounds.
    public func time(of cell: Int) -> Double {
        cells[cell].start + (cells[cell].isOff ? (2 * swing - 1) * step.length : 0)
    }

    /// The cell that shows a note; nil if it is outside of the clip.
    public func cell(at time: Double) -> Int? {
        guard let first = cells.first, let last = cells.last, time > first.start - step.length / 2, time < last.start + step.length else { return nil }
        var (low, high) = (0, cells.count)
        while high - low > 1 {
            let middle = (low + high) / 2
            if cells[middle].start <= time { low = middle } else { high = middle }
        }
        let next = low + 1 < cells.count ? cells[low + 1].start : .infinity
        return next - time < time - cells[low].start ? low + 1 : low
    }

    /// The notes of a cell.
    public func notes(_ notes: [Note], in cell: Int, pitch: Int) -> [Note] {
        notes.filter { $0.pitch == pitch && self.cell(at: $0.start) == cell }
    }

    /// Lets a drum sound in a cell or not. A cell that has a note already
    /// keeps it, with its own time.
    public func set(_ notes: [Note], cell: Int, pitch: Int, velocity: Int?) -> [Note] {
        guard cells.indices.contains(cell) else { return notes }
        let there = Set(self.notes(notes, in: cell, pitch: pitch).map(\.id))
        guard let velocity else { return notes.filter { !there.contains($0.id) } }
        if !there.isEmpty { return NoteEditing.changed(notes, there) { $0.velocity = min(max(1, velocity), 127) } }
        return notes + [Note(start: time(of: cell), length: step.length, pitch: pitch, velocity: velocity)]
    }

    /// How much every second step swings now: that of most of them. Nil if
    /// there are none.
    public static func swing(of notes: [Note], on grid: BeatGrid) -> Double? {
        guard grid.step.canSwing else { return nil }
        let late = notes.compactMap { note -> Double? in
            guard let cell = grid.cell(at: note.start), grid.cells[cell].isOff else { return nil }
            return note.start - grid.cells[cell].start
        }.sorted()
        guard !late.isEmpty else { return nil }
        let swing = 0.5 + late[late.count / 2] / grid.step.length / 2
        return min(max(swings.lowerBound, swing), swings.upperBound)
    }

    /// Moves every second step to where this grid has it. The others stay.
    public func swung(_ notes: [Note]) -> [Note] {
        guard step.canSwing else { return notes }
        return notes.map { note in
            guard let cell = cell(at: note.start), cells[cell].isOff else { return note }
            var note = note
            note.start = time(of: cell)
            return note
        }
    }

    /// The steps that notes fit best, for a clip that is opened.
    public static func likelyStep(of notes: [Note]) -> Step {
        guard !notes.isEmpty else { return .sixteenth }
        func share(_ step: Step) -> Double {
            Double(notes.count { note in
                let steps = note.start / step.length
                return abs(steps - steps.rounded()) * step.length < 0.02
            }) / Double(notes.count)
        }
        // The first that nearly all of them fit; swung notes stay with 1/16.
        return [Step.sixteenth, .eighthTriplet, .thirtySecond, .sixteenthTriplet].first { share($0) > 0.95 } ?? .sixteenth
    }
}

/// The drums of a kit, as General MIDI has them.
public enum Drum {
    /// From the top of the grid to its bottom.
    private static let usual = [49, 51, 46, 42, 50, 47, 43, 39, 37, 38, 36]
    /// Of the hand drums; those that a rhythm needs first come first.
    private static let hands = [39, 37, 38, 36, 43, 41, 47, 45, 54, 42, 46, 76, 77, 53, 40, 60, 61, 62, 63, 64, 70, 75, 56, 49]

    public struct Row: Equatable, Identifiable, Sendable {
        public let pitch: Int
        public let name: String
        public var id: Int { pitch }
    }

    /// The rows for an instrument, and one for each other key that notes
    /// already use; nil if it does not play drums.
    public static func rows(of instrument: Project.Effect, notes: [Note]) -> [Row]? {
        let used = Set(notes.map(\.pitch))
        if let pads = instrument.sample?.pads {
            let keys = Project.firstPad..<Project.firstPad + pads.count
            return keys.map { Row(pitch: $0, name: L("%ld. vuruş", $0 - Project.firstPad + 1)) }
                + used.subtracting(keys).sorted().map { Row(pitch: $0, name: Note.name(of: $0)) }
        }
        guard instrument.isDrums else { return nil }
        if instrument.plugin == "Gumusay:hand-drums" {
            return (hands + used.subtracting(hands).sorted()).map { Row(pitch: $0, name: handDrum($0) ?? name(of: $0) ?? Note.name(of: $0)) }
        }
        let others = used.subtracting(usual).sorted(by: >)
        return (others + usual).map { Row(pitch: $0, name: name(of: $0) ?? Note.name(of: $0)) }
    }

    /// What the hand drums have instead of the drum of General MIDI.
    private static func handDrum(_ pitch: Int) -> String? {
        switch pitch {
        case 36: L("Darbuka: düm")
        case 37: L("Darbuka: ke")
        case 38: L("Darbuka: tek")
        case 39: L("Darbuka: şak")
        case 40: L("Darbuka: uzun tek")
        case 41: L("Bendir: düm")
        case 43: L("Bendir: tek")
        case 45: L("Asma davul: düm")
        case 47: L("Asma davul: çubuk")
        case 42: L("Kapalı parmak zili")
        case 46: L("Parmak zili")
        case 53: L("Tef: vuruş")
        case 54: L("Tef: şıngırtı")
        default: nil
        }
    }

    public static func name(of pitch: Int) -> String? {
        switch pitch {
        case 35: L("Kick 2")
        case 36: L("Kick")
        case 37: L("Trampet kasnağı")
        case 38: L("Trampet")
        case 39: L("El çırpma")
        case 40: L("Trampet 2")
        case 41: L("Yer tomu 2")
        case 42: L("Kapalı hi-hat")
        case 43: L("Yer tomu")
        case 44: L("Ayakla hi-hat")
        case 45: L("Kalın tom")
        case 46: L("Açık hi-hat")
        case 47: L("Orta tom")
        case 48: L("İnce tom 2")
        case 49: L("Crash zili")
        case 50: L("İnce tom")
        case 51: L("Ride zili")
        case 52: L("Çin zili")
        case 53: L("Ride çanı")
        case 54: L("Tef")
        case 55: L("Splash zili")
        case 56: L("Çan")
        case 57: L("Crash zili 2")
        case 59: L("Ride zili 2")
        case 60: L("İnce bongo")
        case 61: L("Kalın bongo")
        case 62: L("Kapalı konga")
        case 63: L("Açık konga")
        case 64: L("Kalın konga")
        case 69: L("Kabasa")
        case 70: L("Marakas")
        case 75: L("Klaves")
        case 76: L("İnce kaşık")
        case 77: L("Kalın kaşık")
        default: nil
        }
    }
}

extension Project {
    /// The cells of what is heard of a clip.
    public func beatGrid(for clip: Clip, step: BeatGrid.Step, swing: Double) -> BeatGrid {
        let heard = heardQuarters(of: clip)
        return BeatGrid(tempoMap, origin: origin(of: clip), first: heard.lowerBound, last: heard.upperBound, step: step, swing: swing)
    }
}
