// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The tempo that is heard in a song.
public struct HeardTempo: Equatable, Sendable {
    public var bpm: Double
    /// Where the first whole bar begins, in seconds from the beginning.
    public var firstBar: Double
    /// Whether the song keeps this tempo from beginning to end, as songs do
    /// that were recorded to a click.
    public var isSteady: Bool
    /// If it does not: where each bar begins, the first of them at `firstBar`.
    public var bars: [Double]

    public init(bpm: Double, firstBar: Double, isSteady: Bool, bars: [Double] = []) {
        (self.bpm, self.firstBar, self.isSteady, self.bars) = (bpm, firstBar, isSteady, bars)
    }
}

/// What is heard in a song. A song without a beat has no tempo, one without
/// tones no key.
public struct HeardSong: Equatable, Sendable {
    public var tempo: HeardTempo?
    public var key: Key?
    /// In order; empty if none is heard.
    public var chords: [HeardChord]

    public init(tempo: HeardTempo?, key: Key?, chords: [HeardChord] = []) { (self.tempo, self.key, self.chords) = (tempo, key, chords) }
}

/// Listens to a song for its tempo, its key and its chords.
///
/// The tempo comes from how suddenly the sound changes: how well these changes
/// repeat after a beat, and after several, says how long a beat is, and the
/// phase of that rhythm over the whole song makes it exact. The key comes from
/// how much of each of the twelve notes sounds, compared to how much of them
/// songs in each key have.
public struct SongListener {
    /// Moments per second at which the changes are measured.
    static let pace = 100.0
    static let bands = 36
    private static let changeSize = 1024, toneSize = 8192, toneStep = 2048
    /// Bins for each semitone, so that songs that are tuned otherwise fit.
    private static let fine = 3

    private let rate: Double
    private let factor: Int
    private let filter: [Float]
    /// What has not been used yet of the song, and of the song at the lower rate.
    private var input: [Float]
    private var sound: [Float]
    /// The place of `sound[0]` in the song at the lower rate.
    private var begin: Int
    private var moments = 0
    private var tones = 0
    private(set) var length = 0

    private let changeFFT = FFT(changeSize), toneFFT = FFT(toneSize)
    private let bandEdges: [Int]
    private let toneBins: [(bin: Int, note: Int)]
    private let bassBins: [(bin: Int, note: Int)]
    /// For each moment the strength of each band.
    private var spectra: [Float] = []
    /// For each step of the tones 36 of all, and 36 of the bass.
    private var chroma: [Float] = []
    private var bass: [Float] = []

    public init(rate: Double) {
        factor = max(1, Int(rate / 22050 + 0.01))
        let low = rate / Double(factor)
        self.rate = low
        // Without this low-pass, what is too high for the lower rate would
        // come back as other tones.
        let taps = factor == 1 ? 1 : 24 * factor + 1
        let cut = 0.45 / Double(factor)
        filter = (0..<taps).map { index in
            guard taps > 1 else { return 1 }
            let x = Double(index - taps / 2)
            let window = 0.5 + 0.5 * cos(2 * .pi * x / Double(taps + 1))
            return Float((x == 0 ? 2 * cut : sin(2 * .pi * cut * x) / (.pi * x)) * window)
        }
        input = [Float](repeating: 0, count: taps / 2)
        // The first moment is in the middle of its window.
        sound = [Float](repeating: 0, count: Self.toneSize / 2)
        begin = -Self.toneSize / 2
        let bin = low / Double(Self.changeSize), top = min(10_000, low / 2 - bin)
        var edges = (0...Self.bands).map { (band: Int) -> Int in
            let hertz: Double = 40 * pow(top / 40, Double(band) / Double(Self.bands))
            return Int((hertz / bin).rounded())
        }
        for index in 1..<edges.count { edges[index] = max(edges[index], edges[index - 1] + 1) }
        bandEdges = edges
        func bins(_ range: ClosedRange<Double>) -> [(bin: Int, note: Int)] {
            let width = low / Double(Self.toneSize)
            return (Int(range.lowerBound / width)...Int(range.upperBound / width)).map { (index: Int) -> (bin: Int, note: Int) in
                let hertz = Double(index) * width
                // From a C far below on.
                let semitones: Double = 12 * log2(hertz / 440) + 1209
                let note = Int((semitones * Double(Self.fine)).rounded()) % (12 * Self.fine)
                return (index, note)
            }
        }
        toneBins = bins(100...2000)
        bassBins = bins(40...220)
    }

    /// The next samples, of one channel.
    public mutating func hear(_ samples: some Collection<Float>) {
        input.append(contentsOf: samples)
        length += samples.count
        reduce()
    }

    private mutating func reduce() {
        let taps = filter.count
        var at = 0
        input.withUnsafeBufferPointer { input in
            filter.withUnsafeBufferPointer { filter in
                while at + taps <= input.count {
                    var sum: Float = 0
                    for index in 0..<taps { sum += input[at + index] * filter[index] }
                    sound.append(sum)
                    at += factor
                }
            }
        }
        input.removeFirst(min(at, input.count))
        listen()
    }

    /// The beginning of a window around a moment, at the lower rate.
    private func window(_ moment: Int) -> Int { Int((Double(moment) * rate / Self.pace).rounded()) - Self.changeSize / 2 }

    private mutating func listen() {
        let end = begin + sound.count
        while window(moments + 1) + Self.changeSize <= end {
            // Two at a time: one is the real, the other the imaginary part.
            let (a, b) = (window(moments) - begin, window(moments + 1) - begin)
            let (first, second) = sound.withUnsafeBufferPointer { changeFFT.magnitudes($0, a, b) }
            for spectrum in [first, second] {
                for band in 0..<Self.bands {
                    var sum: Float = 0
                    for bin in bandEdges[band]..<bandEdges[band + 1] { sum += spectrum[bin] * spectrum[bin] }
                    spectra.append((sum / Float(bandEdges[band + 1] - bandEdges[band])).squareRoot())
                }
            }
            moments += 2
        }
        while (tones + 1) * Self.toneStep + Self.toneSize / 2 <= end {
            let a = tones * Self.toneStep - Self.toneSize / 2 - begin
            let (first, second) = sound.withUnsafeBufferPointer { toneFFT.magnitudes($0, a, a + Self.toneStep) }
            for spectrum in [first, second] {
                chroma += fold(spectrum, toneBins)
                bass += fold(spectrum, bassBins)
            }
            tones += 2
        }
        let used = min(window(moments), tones * Self.toneStep - Self.toneSize / 2) - begin
        if used > 0 {
            sound.removeFirst(min(used, sound.count))
            begin += used
        }
    }

    /// Only the peaks of a spectrum are tones. They count more the more they
    /// rise above what is around them, which noise and drums do little.
    private func fold(_ spectrum: [Float], _ bins: [(bin: Int, note: Int)]) -> [Float] {
        var notes = [Float](repeating: 0, count: 12 * Self.fine)
        var sums: [Float] = [0]
        sums.reserveCapacity(spectrum.count + 1)
        for value in spectrum { sums.append(sums[sums.count - 1] + value) }
        for (bin, note) in bins where spectrum[bin] > spectrum[bin - 1] && spectrum[bin] >= spectrum[bin + 1] {
            let reach = max(8, bin / 5), from = max(0, bin - reach), to = min(spectrum.count, bin + reach + 1)
            let around = (sums[to] - sums[from]) / Float(to - from) + 1e-6
            if spectrum[bin] > 1.5 * around { notes[note] += spectrum[bin] / around.squareRoot() }
        }
        return notes
    }

    // MARK: - The result

    /// `beats` is how many of them a bar has. With a `grid` that is known the
    /// chords change on its beats, and not on those that are heard.
    public mutating func result(beats: Int = 4, grid: HeardTempo? = nil) -> HeardSong {
        // What the windows need after the end.
        let seconds = Double(length) / (rate * Double(factor))
        input.append(contentsOf: [Float](repeating: 0, count: (Self.toneSize + Self.toneStep) * factor))
        reduce()
        moments = min(moments, Int(seconds * Self.pace) + 1)
        let tempo = tempo(beats: max(1, beats), seconds: seconds)
        let key = key()
        return HeardSong(tempo: tempo, key: key, chords: chords(grid ?? tempo, key, beats: max(1, beats), seconds: seconds))
    }

    struct Rhythm {
        /// How suddenly the sound changes at each moment, and its lows.
        var all: [Double], low: [Double]
    }

    func rhythm() -> Rhythm? {
        let bands = Self.bands
        guard moments > 400, let peak = spectra.max(), peak > 1e-4 else { return nil }
        let levels = spectra.prefix(moments * bands).map { log10(1 + 300 * $0 / peak) }
        var all = [Double](repeating: 0, count: moments), low = all
        let bassBands = bandEdges.firstIndex { Double($0) * rate / Double(Self.changeSize) > 160 } ?? 1
        for moment in 1..<moments - 1 {
            var sum: Float = 0, sumLow: Float = 0
            for band in 0..<bands {
                let change = max(0, levels[(moment + 1) * bands + band] - levels[(moment - 1) * bands + band])
                sum += change
                if band < bassBands { sumLow += change }
            }
            all[moment] = Double(sum) / Double(bands)
            low[moment] = Double(sumLow) / Double(bassBands)
        }
        return Rhythm(all: Self.flattened(all), low: Self.flattened(low))
    }

    /// What rises above its surroundings, as strong in quiet parts of the song
    /// as in loud ones.
    private static func flattened(_ values: [Double]) -> [Double] {
        func mean(_ values: [Double], _ reach: Int) -> [Double] {
            var sums = [0.0]
            for value in values { sums.append(sums.last! + value) }
            return values.indices.map { index in
                let (from, to) = (max(0, index - reach), min(values.count, index + reach + 1))
                return (sums[to] - sums[from]) / Double(to - from)
            }
        }
        let peaks = zip(values, mean(values, 40)).map { max(0, $0 - $1) }
        let power = mean(peaks.map { $0 * $0 }, 400)
        let floor = (power.reduce(0, +) / Double(max(1, power.count))).squareRoot() * 0.3 + 1e-9
        return zip(peaks, power).map { $0 / max(floor, $1.squareRoot()) }
    }

    /// How well the rhythm repeats after each number of moments.
    static func repeats(_ values: [Double], upTo longest: Int) -> [Double] {
        let mean = values.reduce(0, +) / Double(max(1, values.count))
        let centered = values.map { Float($0 - mean) }
        let all = centered.reduce(0) { $0 + Double($1 * $1) } + 1e-9
        return centered.withUnsafeBufferPointer { values in
            (0...longest).map { lag in
                guard lag < values.count else { return 0 }
                var sum: Float = 0
                for index in 0..<values.count - lag { sum += values[index] * values[index + lag] }
                return Double(sum) / all * Double(values.count) / Double(values.count - lag)
            }
        }
    }

    /// A window notices a beat before its middle gets there; measured with
    /// drums whose place is known.
    private static let early = 0.012
    static let slowest = 50.0, fastest = 215.0
    /// So many beats on, the rhythm is to be the same.
    private static let farthest = 6

    /// The length of a beat in moments, about. Whether a song has 70 or 140
    /// beats is often a matter of taste; most have about 120.
    static func beat(_ repeats: [Double]) -> Double? {
        func value(_ lag: Double) -> Double {
            let index = Int(lag)
            guard index + 1 < repeats.count else { return 0 }
            return repeats[index] + (lag - Double(index)) * (repeats[index + 1] - repeats[index])
        }
        var best: (Double, Double)?, bpm = slowest
        while bpm <= fastest {
            let beat = 60 * pace / bpm
            var sum = 0.0, weights = 0.0
            for number in 1...farthest {
                let weight = 1 / Double(number).squareRoot()
                // The further away, the less exact.
                var top = 0.0
                for shift in -1...1 { top = max(top, value(Double(number) * beat + Double(shift) * 0.5 * Double(number))) }
                sum += weight * top
                weights += weight
            }
            let distance = log2(bpm / 122) / 0.75
            let score = (sum / weights + 0.25 * value(beat / 2)) * exp(-0.5 * distance * distance)
            if score > best?.1 ?? 0 { best = (beat, score) }
            bpm *= 1.004
        }
        return best?.0
    }

    private func tempo(beats: Int, seconds: Double) -> HeardTempo? {
        guard let rhythm = rhythm() else { return nil }
        let sum = zip(rhythm.all, rhythm.low).map { $0 + 0.5 * $1 }
        let longest = Double(Self.farthest) * 60 * Self.pace / Self.slowest
        guard let rough = Self.beat(Self.repeats(sum, upTo: Int(longest) + 10)) else { return nil }
        let (beat, steadiness) = Self.exact(sum, beat: rough)
        let steady = steadiness > 0.65
        var bpm = 60 * Self.pace / (steady ? beat : rough)
        // Most songs have a whole number, and it is that one if the last beat
        // of the song is hardly moved by it.
        let whole = bpm.rounded()
        if abs(whole - bpm) / bpm * seconds < 0.03 { bpm = whole }
        let heard = (bpm * 100).rounded() / 100
        if !steady {
            let places = BeatFollower.beats(sum, beat: rough)
            if places.count > 2 * beats {
                let bar = beats > 1 ? barBeat(rhythm, places, beats: beats) : 0
                let bars = stride(from: bar, to: places.count, by: beats).map { max(0, places[$0] / Self.pace + Self.early) }
                return HeardTempo(bpm: heard, firstBar: bars[0], isSteady: false, bars: bars)
            }
        }
        return HeardTempo(bpm: heard, firstBar: firstBar(rhythm, sum, beat: 60 * Self.pace / bpm, beats: beats), isSteady: steady)
    }

    /// The same beat, measured over the whole song, and how well its beats are
    /// where they belong all the time, from 0 to 1.
    static func exact(_ values: [Double], beat: Double) -> (Double, Double) {
        let piece = 200, frequency = 1 / beat
        let pieces = max(1, values.count / piece)
        var sums: [[(re: Double, im: Double)]] = []
        for harmonic in [1.0, 2, 4] {
            sums.append((0..<pieces).map { number in
                var re = 0.0, im = 0.0
                for index in number * piece..<min(values.count, (number + 1) * piece) {
                    let angle = -2 * .pi * harmonic * frequency * Double(index)
                    re += values[index] * cos(angle)
                    im += values[index] * sin(angle)
                }
                return (re, im)
            })
        }
        func strength(_ shift: Double) -> Double {
            var total = 0.0
            for (order, harmonic) in [1.0, 2, 4].enumerated() {
                var re = 0.0, im = 0.0
                for number in 0..<pieces {
                    let angle = -2 * .pi * harmonic * shift * Double(number * piece + piece / 2), (c, s) = (cos(angle), sin(angle))
                    re += sums[order][number].re * c - sums[order][number].im * s
                    im += sums[order][number].re * s + sums[order][number].im * c
                }
                total += (re * re + im * im).squareRoot()
            }
            return total
        }
        let step = 1 / (40 * Double(values.count)), count = Int(0.025 * frequency / step)
        var best = (shift: 0.0, strength: 0.0)
        for number in -count...count {
            let shift = Double(number) * step, strength = strength(shift)
            if strength > best.strength { best = (shift, strength) }
        }
        let most = sums.reduce(0) { $0 + $1.reduce(0) { $0 + ($1.re * $1.re + $1.im * $1.im).squareRoot() } }
        return (1 / (frequency + best.shift), best.strength / max(most, 1e-9))
    }

    private func firstBar(_ rhythm: Rhythm, _ sum: [Double], beat: Double, beats: Int) -> Double {
        // Where in a beat the changes are.
        let parts = 96
        var folded = [Double](repeating: 0, count: parts)
        for index in sum.indices where sum[index] > 0 {
            let place = (Double(index) / beat).truncatingRemainder(dividingBy: 1) * Double(parts)
            let part = Int(place), rest = place - Double(part), strength = rhythm.all[index] + rhythm.low[index]
            folded[part % parts] += strength * (1 - rest)
            folded[(part + 1) % parts] += strength * rest
        }
        // Over about 20 ms.
        let reach = max(1, Int((2 * Double(parts) / beat).rounded()))
        let smooth = folded.indices.map { (part: Int) -> Double in
            var sum = 0.0
            for shift in -reach...reach { sum += folded[(part + shift + parts) % parts] * Double(reach + 1 - abs(shift)) }
            return sum
        }
        let top = smooth.indices.max { smooth[$0] < smooth[$1] }!
        let (left, right) = (smooth[(top + parts - 1) % parts], smooth[(top + 1) % parts])
        let bend = left - 2 * smooth[top] + right
        let between = bend < 0 ? min(max(-0.5, 0.5 * (left - right) / bend), 0.5) : 0
        let phase = (Double(top) + between) / Double(parts) * beat

        let count = Int((Double(sum.count) - phase) / beat)
        guard beats > 1, count >= 2 * beats else { return phase / Self.pace + Self.early }
        let bar = barBeat(rhythm, (0..<count).map { phase + Double($0) * beat }, beats: beats)
        let time = (phase + Double(bar) * beat) / Self.pace + Self.early, whole = Double(beats) * beat / Self.pace
        // Right at the beginning, and measured a hair before it.
        return max(0, time > whole - 0.03 ? time - whole : time)
    }

    /// Which of the beats begins the first whole bar: there the lows and the
    /// chords change.
    private func barBeat(_ rhythm: Rhythm, _ places: [Double], beats: Int) -> Int {
        let count = places.count
        var kicks: [Double] = [], changes: [Double?] = []
        for (number, at) in places.enumerated() {
            let moment = min(Int(at.rounded()), rhythm.low.count - 1)
            let beat = number + 1 < count ? places[number + 1] - at : at - places[number - 1]
            kicks.append((max(0, moment - 3)...min(rhythm.low.count - 1, moment + 3)).map { rhythm.low[$0] }.max() ?? 0)
            changes.append(chordChange(at: at / Self.pace, reach: Double(beats) / 2 * beat / Self.pace))
        }
        func normal(_ values: [Double]) -> [Double] {
            let mean = values.reduce(0, +) / Double(values.count)
            let deviation = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
            return values.map { ($0 - mean) / (deviation + 1e-9) }
        }
        // A beat that nothing can be said about is like the others.
        let known = changes.compactMap { $0 }, usual = known.reduce(0, +) / Double(max(1, known.count))
        let scores = zip(normal(kicks), normal(changes.map { $0 ?? usual })).map { 0.25 * $0 + $1 }
        return (0..<beats).max { a, b in
            func mean(_ first: Int) -> Double {
                let own = stride(from: first, to: count, by: beats).map { scores[$0] }
                return own.reduce(0, +) / Double(own.count)
            }
            return mean(a) < mean(b)
        }!
    }

    /// How different the notes are before and after a time; nil if too little
    /// is heard of either.
    private func chordChange(at time: Double, reach: Double) -> Double? {
        let size = 12 * Self.fine, step = Double(Self.toneStep) / rate, frames = chroma.count / size
        guard time >= reach / 2, time + reach / 2 <= Double(frames) * step else { return nil }
        func notes(_ range: Range<Double>) -> [Double] {
            var sum = [Double](repeating: 0, count: size)
            let from = max(0, Int((range.lowerBound / step).rounded(.up))), to = min(frames - 1, Int(range.upperBound / step))
            guard from <= to else { return sum }
            for frame in from...to {
                for note in 0..<size { sum[note] += Double(chroma[frame * size + note]).squareRoot() + Double(bass[frame * size + note]).squareRoot() }
            }
            let length = sum.reduce(0) { $0 + $1 * $1 }.squareRoot() + 1e-9
            return sum.map { $0 / length }
        }
        let before = notes(time - reach..<time - 0.05), after = notes(time + 0.05..<time + reach)
        return 1 - zip(before, after).reduce(0) { $0 + $1.0 * $1.1 }
    }

    // MARK: - Key

    /// How much of each note, from the tonic on, songs have; from Albrecht and
    /// Shanahan, "The Use of Large Corpora to Train a New Type of Key-Finding
    /// Algorithm", Music Perception 31 (2013).
    static let major = [0.238, 0.006, 0.111, 0.006, 0.137, 0.094, 0.016, 0.214, 0.009, 0.080, 0.008, 0.081]
    static let minor = [0.220, 0.006, 0.104, 0.123, 0.019, 0.103, 0.012, 0.214, 0.062, 0.022, 0.061, 0.052]

    /// The twelve notes of the whole song.
    func notes() -> [Double]? {
        bins().map { bins in Self.twelve(bins.map(Float.init), tuning: Self.tuning(bins)) }
    }

    private func bins() -> [Double]? {
        let size = 12 * Self.fine, frames = chroma.count / size
        var sum = [Double](repeating: 0, count: size)
        for frame in 0..<frames {
            // Of the bass less, because of the drums.
            for (values, weight) in [(chroma, 1.0), (bass, 0.25)] {
                let own = values[frame * size..<(frame + 1) * size]
                let all = Double(own.reduce(0, +))
                if all > 1e-3 { for (note, value) in own.enumerated() { sum[note] += weight * Double(value) / all } }
            }
        }
        guard sum.contains(where: { $0 > 0 }) else { return nil }
        return sum
    }

    /// Where between the bins most of the tones are.
    private static func tuning(_ bins: [Double]) -> Int {
        (-1...1).max { a, b in
            func inTune(_ shift: Int) -> Double { stride(from: 0, to: bins.count, by: fine).reduce(0) { $0 + bins[($1 + shift + bins.count) % bins.count] } }
            return inTune(a) < inTune(b)
        }!
    }

    private static func twelve(_ bins: some RandomAccessCollection<Float>, tuning: Int) -> [Double] {
        let bins = Array(bins), size = bins.count
        return (0..<12).map { (note: Int) -> Double in
            let middle = note * fine + tuning + size
            return Double(bins[(middle - 1) % size]) + Double(bins[middle % size]) + Double(bins[(middle + 1) % size])
        }
    }

    // MARK: - Chords

    /// One for each beat, or for each half a second in a song without a beat.
    private func chords(_ tempo: HeardTempo?, _ key: Key?, beats: Int, seconds: Double) -> [HeardChord] {
        guard let bins = bins() else { return [] }
        let tuning = Self.tuning(bins), size = 12 * Self.fine, step = Double(Self.toneStep) / rate
        let frames = min(chroma.count / size, Int(seconds / step) + 1)
        // Loud tones count more, but not as much as they are louder.
        func notes(_ values: [Float]) -> [[Double]] {
            (0..<frames).map { Self.twelve(values[$0 * size..<($0 + 1) * size], tuning: tuning).map { $0.squareRoot() } }
        }
        let (all, low) = (notes(chroma), notes(bass))
        let grid = tempo ?? HeardTempo(bpm: 120, firstBar: 0, isSteady: true)
        func place(_ number: Int) -> Double { grid.place(ofBeat: number, perBar: beats) }
        var numbers = 0...0
        while place(numbers.lowerBound - 1) >= 0 { numbers = numbers.lowerBound - 1...numbers.upperBound }
        while 0.9 * place(numbers.upperBound + 1) + 0.1 * place(numbers.upperBound + 2) <= seconds { numbers = numbers.lowerBound...numbers.upperBound + 1 }
        // What is before the first beat belongs to it.
        let times = numbers.map { $0 == numbers.lowerBound ? 0 : place($0) }
        let parts = zip(numbers, times).map { number, time -> ChordFinder.Beat in
            let end = place(number + 1)
            let from = Int(((time + 0.03) / step).rounded(.up)), to = min(frames, Int((end / step).rounded(.up)))
            let own = from < to ? from..<to : { $0..<$0 + 1 }(min(frames - 1, Int(((time + end) / 2 / step).rounded())))
            func sum(_ values: [[Double]]) -> [Double] { (0..<12).map { note in own.reduce(0) { $0 + values[$1][note] } / Double(own.count) } }
            return .init(all: sum(all), bass: sum(low), beginsBar: tempo != nil && number % beats == 0)
        }
        return ChordFinder.changes(ChordFinder.chords(of: parts, key: key), at: times)
    }

    // MARK: - The key from the notes

    private func key() -> Key? { notes().map { Key.likely(for: $0) } }
}

extension Key {
    /// The key that these amounts of the twelve notes, from C on, fit best.
    static func likely(for notes: [Double]) -> Key {
        func alike(_ profile: [Double], _ tonic: Int) -> Double {
            let own = (0..<12).map { notes[($0 + tonic) % 12] }
            let (a, b) = (own.reduce(0, +) / 12, profile.reduce(0, +) / 12)
            var both = 0.0, one = 0.0, other = 0.0
            for (x, y) in zip(own, profile) {
                both += (x - a) * (y - b)
                one += (x - a) * (x - a)
                other += (y - b) * (y - b)
            }
            return both / (one * other).squareRoot()
        }
        return all.max { a, b in
            // Of two keys that fit alike the minor one is more often right.
            func score(_ key: Key) -> Double { key.minor ? alike(SongListener.minor, key.note) + 0.08 : alike(SongListener.major, key.note) }
            return score(a) < score(b)
        } ?? Key(note: 0, minor: false)
    }
}

/// The Fourier transform of windows of a power of two.
struct FFT {
    let size: Int
    private let window: [Float], cosines: [Float], sines: [Float]
    private let order: [Int]

    init(_ size: Int) {
        self.size = size
        window = (0..<size).map { (index: Int) -> Float in
            let angle = 2 * Double.pi * Double(index) / Double(size)
            return Float((2 - 2 * cos(angle)) / Double(size))
        }
        let angles = (0..<size / 2).map { 2 * Double.pi * Double($0) / Double(size) }
        cosines = angles.map { Float(cos($0)) }
        sines = angles.map { Float(-sin($0)) }
        let bits = size.trailingZeroBitCount
        order = (0..<size).map { (index: Int) -> Int in
            var turned = 0
            for bit in 0..<bits where index & (1 << bit) != 0 { turned |= 1 << (bits - 1 - bit) }
            return turned
        }
    }

    /// Of values that are already in the order of `order`.
    private func turn(_ re: UnsafeMutableBufferPointer<Float>, _ im: UnsafeMutableBufferPointer<Float>) {
        var half = 1
        while half < size {
            let step = size / (2 * half)
            for start in stride(from: 0, to: size, by: 2 * half) {
                for index in 0..<half {
                    let (i, j) = (start + index, start + index + half)
                    let (c, s) = (cosines[index * step], sines[index * step])
                    let (x, y) = (re[j] * c - im[j] * s, re[j] * s + im[j] * c)
                    (re[j], im[j]) = (re[i] - x, im[i] - y)
                    (re[i], im[i]) = (re[i] + x, im[i] + y)
                }
            }
            half *= 2
        }
    }

    /// The transform of complex numbers, as it is and without a window. With
    /// `im` and `re` exchanged it is the way back, `size` times as large.
    func transform(_ re: inout [Float], _ im: inout [Float]) {
        for index in 0..<size where index < order[index] {
            re.swapAt(index, order[index])
            im.swapAt(index, order[index])
        }
        re.withUnsafeMutableBufferPointer { re in im.withUnsafeMutableBufferPointer { im in turn(re, im) } }
    }

    /// The strength of each frequency in the windows that begin at `a` and `b`.
    func magnitudes(_ sound: UnsafeBufferPointer<Float>, _ a: Int, _ b: Int) -> ([Float], [Float]) {
        var re = [Float](repeating: 0, count: size), im = re
        re.withUnsafeMutableBufferPointer { re in
            im.withUnsafeMutableBufferPointer { im in
                for index in 0..<size {
                    let place = order[index]
                    re[place] = sound[a + index] * window[index]
                    im[place] = sound[b + index] * window[index]
                }
                turn(re, im)
            }
        }
        var first = [Float](repeating: 0, count: size / 2), second = first
        for bin in 1..<size / 2 {
            let (x, y, u, v) = (re[bin], im[bin], re[size - bin], im[size - bin])
            first[bin] = 0.5 * ((x + u) * (x + u) + (y - v) * (y - v)).squareRoot()
            second[bin] = 0.5 * ((y + v) * (y + v) + (u - x) * (u - x)).squareRoot()
        }
        return (first, second)
    }
}
