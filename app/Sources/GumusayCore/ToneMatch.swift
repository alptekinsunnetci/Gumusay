// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How a song is balanced between lows and highs, on average over its length:
/// the level in each third of an octave, in dB beside the average of all.
public struct ToneCurve: Equatable, Sendable {
    /// The middle of each band, from 31.5 Hz to 16 kHz.
    public static let frequencies: [Double] = (-15...12).map { 1000 * pow(2, Double($0) / 3) }
    /// How much a band counts. Below and above these there is little that
    /// belongs to the music, or that a file with fewer bits keeps.
    static let weights: [Double] = frequencies.map { $0 < 45 || $0 > 13_000 ? 0.2 : 1 }

    public let levels: [Double]

    init(levels: [Double]) {
        let sum = zip(levels, Self.weights).reduce(0) { $0 + $1.0 * $1.1 }, mean = sum / Self.weights.reduce(0, +)
        self.levels = levels.map { $0 - mean }
    }

    /// Hears sound in turn, in blocks.
    public struct Listener {
        private let rate: Double
        private let fft = FFT(size), window: [Float]
        private var waiting: [[Float]] = [[], []]
        private var powers = [Double](repeating: 0, count: size / 2)
        private static let size = 8192

        public init(rate: Double) {
            self.rate = rate
            window = (0..<Self.size).map { Float(0.5 - 0.5 * cos(2 * Double.pi * (Double($0) + 0.5) / Double(Self.size))) }
        }

        /// One channel is as good as two that are alike.
        public mutating func add(_ left: [Float], _ right: [Float]) {
            waiting[0] += left
            waiting[1] += right
            let size = Self.size
            var start = 0
            while start + size <= min(waiting[0].count, waiting[1].count) {
                var re = [Float](repeating: 0, count: size), im = re
                for index in 0..<size { (re[index], im[index]) = (waiting[0][start + index] * window[index], waiting[1][start + index] * window[index]) }
                fft.transform(&re, &im)
                for bin in 1..<size / 2 {
                    let other = size - bin
                    powers[bin] += Double(re[bin] * re[bin] + im[bin] * im[bin] + re[other] * re[other] + im[other] * im[other])
                }
                start += size / 2
            }
            for side in 0..<2 { waiting[side].removeFirst(min(start, waiting[side].count)) }
        }

        /// nil if it was silent or shorter than a moment.
        public var curve: ToneCurve? {
            let step = rate / Double(Self.size), edge = pow(2, 1.0 / 6)
            let bands = ToneCurve.frequencies.map { middle -> Double in
                let from = middle / edge / step, to = middle * edge / step
                guard from < Double(powers.count - 1) else { return 0 }
                // The bins at the edges count in part, as the lowest bands are
                // hardly wider than one.
                var sum = 0.0
                for bin in max(1, Int(from.rounded()))...min(powers.count - 1, max(1, Int(from.rounded()), Int(to.rounded()))) {
                    sum += powers[bin] * max(0, min(to, Double(bin) + 0.5) - max(from, Double(bin) - 0.5))
                }
                return sum
            }
            guard let most = bands.max(), most > 1e-6 else { return nil }
            return ToneCurve(levels: bands.map { 10 * log10(max($0, most * 1e-7)) })
        }
    }
}

/// The equalizer that brings the tone of one song near that of another.
public struct ToneMatch: Equatable, Sendable {
    public let own, wanted: ToneCurve
    /// From 0 to 1. All of it is rarely good: the other song has other
    /// instruments.
    public var amount = 0.7
    private let bands: Bands

    private struct Bands: Equatable, Sendable {
        var frequencies = [120.0, 400, 2500, 8000]
        var widths = [1.0, 1]
        var gains = [0.0, 0, 0, 0]

        /// What all of them do at a frequency, in dB.
        func response(at frequency: Double, amount: Double = 1) -> Double {
            (0..<4).reduce(0) { $0 + EqualizerBand.response($1 == 0 ? .lowShelf : $1 == 3 ? .highShelf : .bell(width: widths[$1 - 1]),
                                                           frequencies[$1], gain: gains[$1] * amount, at: frequency) }
        }
    }

    /// No band does more than this, in dB.
    static let most = 9.0

    public init(own: ToneCurve, wanted: ToneCurve) {
        (self.own, self.wanted) = (own, wanted)
        let apart = zip(wanted.levels, own.levels).map { $0 - $1 }
        // Over an octave: single notes of a song are no tone.
        let smooth = apart.indices.map { index -> Double in
            let around = max(0, index - 1)...min(apart.count - 1, index + 1)
            return around.reduce(0) { $0 + apart[$1] } / Double(around.count)
        }
        bands = Self.fit(smooth.map { min(max(-12, $0), 12) })
    }

    /// Tries where the bands can be; how loud each has to be follows from
    /// that.
    private static func fit(_ target: [Double]) -> Bands {
        let weights = ToneCurve.weights, count = target.count, all = weights.reduce(0, +)
        /// What a band does with 6 dB, for each dB, and without its average.
        func shape(_ kind: EqualizerBand, _ frequency: Double) -> [Double] {
            let raw = ToneCurve.frequencies.map { EqualizerBand.response(kind, frequency, gain: 6, at: $0) / 6 }
            var sum = 0.0
            for index in 0..<count { sum += raw[index] * weights[index] }
            return raw.map { $0 - sum / all }
        }
        func product(_ a: [Double], _ b: [Double]) -> Double {
            var sum = 0.0
            for index in 0..<count { sum += a[index] * b[index] * weights[index] }
            return sum
        }
        let lows = [70.0, 110, 170, 260].map { ($0, shape(.lowShelf, $0)) }
        let highs = [3000.0, 5000, 8000, 11_000].map { ($0, shape(.highShelf, $0)) }
        var bells: [(frequency: Double, width: Double, shape: [Double])] = []
        for frequency in [140.0, 220, 350, 550, 850, 1300, 2100, 3300, 5200, 8000] {
            for width in [0.5, 0.9, 1.6] { bells.append((frequency, width, shape(.bell(width: width), frequency))) }
        }
        // Everything that is needed of them, so that trying is quick.
        let shapes = lows.map(\.1) + bells.map(\.shape) + highs.map(\.1), aims = shapes.map { product($0, target) }
        let pairs = shapes.map { a in shapes.map { product(a, $0) } }
        var best = Bands(), least = Double.infinity
        for low in lows.indices {
            for first in bells.indices {
                for second in bells.indices where bells[second].frequency > bells[first].frequency && bells[second].frequency >= 300 {
                    for high in highs.indices {
                        let used = [low, lows.count + first, lows.count + second, lows.count + bells.count + high]
                        guard let gains = solve(used, pairs, aims)?.map({ min(max(-most, $0), most) }) else { continue }
                        // The squared error, without what is the same for all.
                        var error = 0.0
                        for row in 0..<4 {
                            error += gains[row] * (0.05 * gains[row] - 2 * aims[used[row]])
                            for column in 0..<4 { error += gains[row] * gains[column] * pairs[used[row]][used[column]] }
                        }
                        if error < least {
                            least = error
                            best = Bands(frequencies: [lows[low].0, bells[first].frequency, bells[second].frequency, highs[high].0],
                                         widths: [bells[first].width, bells[second].width], gains: gains)
                        }
                    }
                }
            }
        }
        return best
    }

    /// The gains of four bands with the least error; large ones cost a little.
    private static func solve(_ used: [Int], _ pairs: [[Double]], _ aims: [Double]) -> [Double]? {
        var rows = used.map { a in used.map { pairs[a][$0] + (a == $0 ? 0.05 : 0) } + [aims[a]] }
        for column in 0..<4 {
            guard rows[column][column] > 1e-9 else { return nil }
            for row in column + 1..<4 {
                let share = rows[row][column] / rows[column][column]
                for place in column..<5 { rows[row][place] -= share * rows[column][place] }
            }
        }
        var gains = [0.0, 0, 0, 0]
        for row in (0..<4).reversed() {
            var rest = rows[row][4]
            for place in row + 1..<5 where place < 4 { rest -= rows[row][place] * gains[place] }
            gains[row] = rest / rows[row][row]
        }
        return gains
    }

    /// For "Gumusay:eq".
    public var settings: EffectSettings {
        var settings = EffectSettings("")
        for (index, name) in ["low", "first", "second", "high"].enumerated() {
            settings[name + "Frequency"] = bands.frequencies[index]
            settings[name + "Gain"] = (bands.gains[index] * amount * 10).rounded() / 10
            if index == 1 || index == 2 { settings[name + "Width"] = bands.widths[index - 1] }
        }
        return settings
    }

    /// What the song will be like.
    public var result: ToneCurve {
        ToneCurve(levels: zip(ToneCurve.frequencies, own.levels).map { $1 + bands.response(at: $0, amount: amount) })
    }

    /// How far a tone is from the wanted one, in dB on average.
    public func distance(of curve: ToneCurve) -> Double {
        var sum = 0.0
        for index in curve.levels.indices { sum += pow(curve.levels[index] - wanted.levels[index], 2) * ToneCurve.weights[index] }
        return (sum / ToneCurve.weights.reduce(0, +)).squareRoot()
    }
}

/// What the bands of the equalizer of the app do, with the same formulas as in
/// engine/src/effects.cpp.
enum EqualizerBand {
    case lowShelf, highShelf, bell(width: Double)

    static func response(_ kind: EqualizerBand, _ middle: Double, gain: Double, at frequency: Double, rate: Double = 48_000) -> Double {
        let w = 2 * Double.pi * middle / rate, c = cos(w), a = pow(10, gain / 40)
        var width = 0.5.squareRoot()
        if case .bell(let own) = kind { width = own }
        let alpha = sin(w) / (2 * width), root = 2 * a.squareRoot() * alpha
        let b: (Double, Double, Double), d: (Double, Double, Double)
        switch kind {
        case .bell:
            b = (1 + alpha * a, -2 * c, 1 - alpha * a)
            d = (1 + alpha / a, -2 * c, 1 - alpha / a)
        case .lowShelf:
            b = (a * ((a + 1) - (a - 1) * c + root), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - root))
            d = ((a + 1) + (a - 1) * c + root, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - root)
        case .highShelf:
            b = (a * ((a + 1) + (a - 1) * c + root), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - root))
            d = ((a + 1) - (a - 1) * c + root, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - root)
        }
        let angle = 2 * Double.pi * frequency / rate, one = cos(angle), two = cos(2 * angle), sine = sin(angle), twice = sin(2 * angle)
        func power(_ k: (Double, Double, Double)) -> Double {
            let real = k.0 + k.1 * one + k.2 * two, other = k.1 * sine + k.2 * twice
            return real * real + other * other
        }
        return 10 * log10(power(b) / power(d))
    }
}
