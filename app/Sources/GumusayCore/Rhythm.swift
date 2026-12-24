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
    public let kit: Kit
    public enum Kit: String, Sendable {
        case drums, electronic = "deep-drums", hands = "hand-drums"
        public var plugin: String { "Gumusay:" + rawValue }
    }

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
                 kit: Kit = .drums, _ bars: [[Int: String]], fill: [Int: String]? = nil) {
        (self.id, self.name, self.beats, self.unit, self.step, self.swing) = (id, name, signature.beats, signature.unit, step, swing)
        (self.kit, self.bars, self.fill) = (kit, bars, fill)
    }

    // The keys of General MIDI.
    private static let kick = 36, rim = 37, snare = 38, clap = 39, floor = 43, closed = 42, foot = 44, open = 46, middle = 47, high = 50, ride = 51
    // On the hand drums düm, ke and tek are where a kit has the kick, the rim
    // and the snare, so that either can play a usul.
    private static let dum = 36, ke = 37, tek = 38, bendir = 41, bell = 42, tambourine = 54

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
        Rhythm("house", L("House"), kit: .electronic, [
            [kick: "X...X...X...X...", clap: "....X.......X...", closed: "oo.ooo.ooo.ooo.o", open: "..x...x...x...x."],
        ]),
        Rhythm("hip-hop", L("Hip-hop"), swing: 0.58, [
            [kick: "X......x..X.....", snare: "....X.......X...", closed: "x.x.x.x.x.x.x.x."],
            [kick: "X.x....x..X..x..", snare: "....X.......X...", closed: "x.x.x.x.x.x.x.x."],
        ]),
        Rhythm("trap", L("Trap"), step: .thirtySecond, kit: .electronic, [
            [kick: "X.............x.....x...........", clap: "................X...............", closed: "x...x...x...x...x...x...xxxxx.x."],
            [kick: "X.....x.............x.......x...", clap: "................X...............", closed: "x...x...x.xxx...x...x...x...xxxx"],
        ]),
        Rhythm("lofi", L("Lo-fi"), swing: 0.62, kit: .electronic, [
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
        // The usuls of Turkish music and two rhythms of its neighbours, with
        // the strokes in the gaps that a darbuka player adds.
        Rhythm("duyek", L("Düyek"), kit: .hands, [
            // Düm tek, tek düm, tek.
            [dum: "X.......X.......", tek: "..X...X.....X...", ke: "....o.o...o...oo", bendir: "x.......x.......", tambourine: "x.o.x.o.x.o.x.o."],
            [dum: "X.......X.......", tek: "..X...X.....X.o.", ke: "....ooo...oo...o", bendir: "x.......x.......", tambourine: "x.o.x.o.x.o.x.o."],
        ]),
        Rhythm("sofyan", L("Sofyan"), kit: .hands, [
            // Düm, te ke.
            [dum: "X...............", tek: "........X...o...", ke: "......o.....X.o.", bendir: "x...............", tambourine: "x...o...x...o..."],
        ]),
        Rhythm("beledi", L("Beledi"), kit: .hands, [
            // Düm düm, tek düm, tek.
            [dum: "X.X.....X.......", tek: "......X.....X...", ke: "....oo....oo..oo", bendir: "x.x.....x.......", bell: "x.......x......."],
        ]),
        Rhythm("waltz", L("Vals"), in: (3, 4), [
            [kick: "X...........", snare: "....x...x...", closed: "x...x...x..."],
            [kick: "X.........o.", snare: "....x...x...", closed: "x...x...x.o."],
        ]),
        Rhythm("six-eight", L("Ağır 6/8"), in: (6, 8), [
            [kick: "X.........o.", snare: "......X.....", closed: "x.o.o.x.o.o."],
            [kick: "X...o.....x.", snare: "......X.....", closed: "x.o.o.x.o.o."],
        ], fill: [kick: "X...........", snare: "......X.xx..", closed: "x.o.o.......", floor: "..........XX"]),
        Rhythm("semai", L("Semai"), in: (3, 4), kit: .hands, [
            // Düm tek tek.
            [dum: "X...........", tek: "....X...X...", ke: "..o...o...oo", bendir: "x...........", tambourine: "x.o.x.o.x.o."],
        ]),
        Rhythm("yuruk-semai", L("Yürük Semai"), in: (6, 8), kit: .hands, [
            // Düm tek tek, düm tek.
            [dum: "X.....X.....", tek: "..X.X...X...", ke: "..........oo", bendir: "x.....x.....", tambourine: "x.o.o.x.o.o."],
        ]),
        Rhythm("turk-aksagi", L("Türk Aksağı"), in: (5, 8), kit: .hands, [
            // 2 + 3: düm, te ke.
            [dum: "X.........", tek: "....X.....", ke: "..o...o.X.", bendir: "x.........", tambourine: "x.o.x.o.o."],
        ]),
        Rhythm("devr-i-hindi", L("Devr-i Hindî"), in: (7, 8), kit: .hands, [
            // 3 + 2 + 2: düm tek tek, düm, tek.
            [dum: "X.....X.......", tek: "..X.X.....X...", ke: "........o...oo", bendir: "x.....x.......", tambourine: "x.o.o.x.o.x.o."],
        ]),
        Rhythm("aksak", L("Aksak (roman)"), in: (9, 8), kit: .hands, [
            // 2 + 2 + 2 + 3: düm, te ke, düm, tek tek.
            [dum: "X.......X.........", tek: "....X.......X...X.", ke: "..o...X...oo..oo..", bendir: "x.......x.........", bell: "x...x...x...x...x."],
        ]),
        Rhythm("aksak-semai", L("Aksak Semai"), in: (10, 8), kit: .hands, [
            // 3 + 2 + 2 + 3: düm te, ke, düm, tek tek.
            [dum: "X.........X.........", tek: "....X.........X...X.", ke: "......X.o...o...oo..", bendir: "x.........x.........", tambourine: "x.o.o.x.o.x.o.x.o.o."],
        ]),
    ] }
}

extension Project {
    /// The notes of a rhythm take the place of those in a clip, where the
    /// signature fits.
    public mutating func fill(_ id: UUID, with rhythm: Rhythm) {
        guard let clip = clip(id), clip.hasNotes else { return }
        countLike(rhythm)
        let heard = heardQuarters(of: clip)
        setNotes(rhythm.notes(tempoMap, origin: origin(of: clip), first: heard.lowerBound, last: heard.upperBound), of: id)
    }
}
