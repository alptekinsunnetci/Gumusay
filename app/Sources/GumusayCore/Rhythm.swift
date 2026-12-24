// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A rhythm to start from. Its bars are written as the drums play them, with a
/// sign for each step: `X` loud, `x` normal, `o` soft and `.` nothing.
public struct Rhythm: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    /// The signature that it is for.
    public let beats: Int
    public let unit: Int
    public let step: BeatGrid.Step
    public let swing: Double
    /// Which of our kits suits it.
    public let electronic: Bool
    /// These follow each other; each has a line for every key.
    let bars: [[Int: String]]
    /// Every fourth bar, if the rhythm has one. A cymbal comes after it.
    let fill: [Int: String]?

    public var signature: String { "\(beats)/\(unit)" }
    public func fits(_ tempo: Tempo) -> Bool { tempo.beats == beats && tempo.unit == unit }

    static let velocities: [Character: Int] = ["X": 120, "x": 96, "o": 58]
    private static let crash = 49

    /// The notes for a clip: from bar to bar, where the signature fits. `first`
    /// and `last` are in the time of its notes, which begins at `origin`.
    public func notes(_ map: TempoMap, origin: Double, first: Double, last: Double) -> [Note] {
        let grid = BeatGrid(map, origin: origin, first: first, last: last, step: step, swing: swing)
        var notes: [Note] = [], bar = -1, afterFill = false
        for index in grid.cells.indices {
            let cell = grid.cells[index]
            if cell.bar != nil || bar < 0 {
                afterFill = bar >= 0 && isFill(bar)
                bar += 1
            }
            guard fits(map.part(atQuarter: origin + cell.start + 1e-6).tempo) else { continue }
            let lines = isFill(bar) ? fill! : bars[bar % bars.count]
            var played: [Int: Int] = [:]
            for (key, line) in lines {
                played[key] = Self.velocities[line[line.index(line.startIndex, offsetBy: cell.index)]]
            }
            // The cymbal takes the place of the hi-hat.
            if afterFill, cell.index == 0 {
                played[Self.crash] = 110
                played[42] = nil
            }
            notes += played.sorted { $0.key < $1.key }.map { Note(start: grid.time(of: index), length: step.length, pitch: $0.key, velocity: $0.value) }
        }
        return notes
    }

    private func isFill(_ bar: Int) -> Bool { fill != nil && bar % 4 == 3 }

    private init(_ id: String, _ name: String, in signature: (beats: Int, unit: Int) = (4, 4), step: BeatGrid.Step = .sixteenth, swing: Double = 0.5,
                 electronic: Bool = false, _ bars: [[Int: String]], fill: [Int: String]? = nil) {
        (self.id, self.name, self.beats, self.unit, self.step, self.swing) = (id, name, signature.beats, signature.unit, step, swing)
        (self.electronic, self.bars, self.fill) = (electronic, bars, fill)
    }

    // The keys of General MIDI.
    private static let kick = 36, rim = 37, snare = 38, clap = 39, floor = 43, closed = 42, foot = 44, open = 46, middle = 47, high = 50, ride = 51, shaker = 70

    private static let rockFill = [
        kick: "X.....x.X.......", snare: "....X...xxxx....", closed: "X.x.X.x.........", high: "............xx..", floor: "..............XX",
    ]

    public static var all: [Rhythm] { [
        Rhythm("rock", L("Rock"), [
            [kick: "X.......X.......", snare: "....X.......X...", closed: "X.x.X.x.X.x.X.x."],
            [kick: "X......xX.x.....", snare: "....X.......X...", closed: "X.x.X.x.X.x.X.x."],
        ], fill: rockFill),
        Rhythm("pop", L("Pop"), [
            [kick: "X.....x.X.......", snare: "....X.......X...", closed: "x.o.x.o.x.o.x.o."],
            [kick: "X.....x.X.x.....", snare: "....X.......X...", closed: "x.o.x.o.x.o.x...", open: "..............x."],
        ], fill: [kick: "X.....x.X.......", snare: "....X.......xxXX", closed: "x.o.x.o.x.o....."]),
        Rhythm("ballad", L("Slow"), [
            [kick: "X.........x.....", snare: "....X.......X...", closed: "x.o.x.o.x.o.x.o."],
            [kick: "X......o..x.....", snare: "....X.......X...", closed: "x.o.x.o.x.o.x.o."],
        ], fill: [kick: "X.........x.....", snare: "....X...........", closed: "x.o.x.o.x.......", high: "............x...", middle: ".............x..", floor: "..............xX"]),
        Rhythm("funk", L("Funk"), [
            [kick: "X.x.......x..x..", snare: "....X..o.o..X..o", closed: "x.x.x.x.x.x.x.x."],
            [kick: "X.x....x..x.....", snare: "....X..o.o..X...", closed: "x.x.x.x.x.x.x...", open: "..............x."],
        ], fill: [kick: "X.x.......x.....", snare: "....X..o.o.oXxxX", closed: "x.x.x.x.x.x....."]),
        Rhythm("disco", L("Disko"), [
            [kick: "X...X...X...X...", snare: "....X.......X...", closed: "x...x...x...x...", open: "..x...x...x...x."],
        ], fill: [kick: "X...X...X...X...", snare: "....X.....xxXxXx", closed: "x...x...x.......", open: "..x...x........."]),
        Rhythm("house", L("House"), electronic: true, [
            [kick: "X...X...X...X...", clap: "....X.......X...", closed: "oo.ooo.ooo.ooo.o", open: "..x...x...x...x."],
        ]),
        Rhythm("hip-hop", L("Hip-hop"), swing: 0.58, [
            [kick: "X......x..X.....", snare: "....X.......X...", closed: "x.x.x.x.x.x.x.x."],
            [kick: "X.x....x..X..x..", snare: "....X.......X...", closed: "x.x.x.x.x.x.x.x."],
        ]),
        Rhythm("trap", L("Trap"), step: .thirtySecond, electronic: true, [
            [kick: "X.............x.....x...........", clap: "................X...............", closed: "x...x...x...x...x...x...xxxxx.x."],
            [kick: "X.....x.............x.......x...", clap: "................X...............", closed: "x...x...x.xxx...x...x...x...xxxx"],
        ]),
        Rhythm("lofi", L("Lo-fi"), swing: 0.62, electronic: true, [
            [kick: "X......o..x.....", snare: "....x.......x..o", closed: "x.o.x.o.x.o.x.o."],
            [kick: "X.....x...x.....", snare: "....x.......x...", closed: "x.o.x.o.x.o.x...", open: "..............o."],
        ]),
        Rhythm("reggae", L("Reggae"), swing: 0.58, [
            [kick: "........X.......", rim: "........X.......", closed: "x.xox.xox.xox.xo"],
        ], fill: [kick: "........X.......", rim: "........X.......", closed: "x.xox.xox.......", high: "............xx..", floor: "..............x."]),
        Rhythm("bossa-nova", L("Bossa nova"), [
            [kick: "X..xX..xX..xX..x", rim: "x..x..x...x..x..", closed: "xoxoxoxoxoxoxoxo"],
        ]),
        Rhythm("jazz", L("Caz (swing)"), step: .eighthTriplet, [
            [kick: "o..o..o..o..", foot: "...x.....x..", ride: "x..x.xx..x.x"],
            [kick: "o..o..o..o..", foot: "...x.....x..", ride: "x..x.xx..x.x", snare: ".....o......"],
        ]),
        Rhythm("shuffle", L("Blues (shuffle)"), step: .eighthTriplet, [
            [kick: "X....xX.....", snare: "...X.....X..", closed: "x.xx.xx.xx.x"],
        ], fill: [kick: "X....xX.....", snare: "...X..xxxX..", closed: "x.xx.x......", floor: "..........xX"]),
        Rhythm("duyek", L("Düyek"), [
            // Düm tek, tek düm, tek.
            [kick: "X.......X.......", floor: "x.......x.......", rim: "..X...X.....X...", shaker: "x.o.x.o.x.o.x.o."],
        ]),
        Rhythm("waltz", L("Vals"), in: (3, 4), [
            [kick: "X...........", snare: "....x...x...", closed: "x...x...x..."],
            [kick: "X.........o.", snare: "....x...x...", closed: "x...x...x.o."],
        ]),
        Rhythm("six-eight", L("Ağır 6/8"), in: (6, 8), [
            [kick: "X.........o.", snare: "......X.....", closed: "x.o.o.x.o.o."],
            [kick: "X...o.....x.", snare: "......X.....", closed: "x.o.o.x.o.o."],
        ], fill: [kick: "X...........", snare: "......X.xx..", closed: "x.o.o.......", floor: "..........XX"]),
        Rhythm("devr-i-hindi", L("Devr-i Hindî"), in: (7, 8), step: .eighth, [
            // 3 + 2 + 2: düm tek tek, düm, tek.
            [kick: "X..X...", floor: "x..x...", rim: ".xx..X.", shaker: "xooxoxo"],
        ]),
        Rhythm("aksak", L("Aksak (roman)"), in: (9, 8), step: .eighth, [
            // 2 + 2 + 2 + 3: düm, te ke, düm, tek tek.
            [kick: "X...X....", floor: "x...x....", rim: "..xx..X.X", shaker: "xoxoxoxoo"],
        ]),
        Rhythm("aksak-semai", L("Aksak Semai"), in: (10, 8), step: .eighth, [
            // 3 + 2 + 2 + 3: düm te, ke, düm, tek tek.
            [kick: "X....X....", floor: "x....x....", rim: "..xx...X.X", shaker: "xooxoxoxoo"],
        ]),
    ] }
}

extension Project {
    /// The notes of a rhythm take the place of those in a clip, where the
    /// signature fits.
    public mutating func fill(_ id: UUID, with rhythm: Rhythm) {
        guard let clip = clip(id), clip.hasNotes else { return }
        let heard = heardQuarters(of: clip)
        setNotes(rhythm.notes(tempoMap, origin: origin(of: clip), first: heard.lowerBound, last: heard.upperBound), of: id)
    }
}
