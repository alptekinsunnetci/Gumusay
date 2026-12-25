// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A beat that somebody sang, said or tapped, as notes for drums. Nobody makes
/// the same sound for a snare, so sounds that are alike are put together first.
/// Which drum a group is meant to be is only a guess that can be changed.
public struct HeardBeat: Sendable {
    public struct Group: Identifiable, Equatable, Sendable {
        public let id: Int
        /// The places of its hits in `hits`, in time.
        public let hits: [Int]
        /// The hit that is most like the others.
        public let example: Int
        /// The key of General MIDI; nil if it is to be left out.
        public var drum: Int?
    }

    public let hits: [PlayedHit]
    public var groups: [Group]
    /// How loud each hit is, in dB.
    let levels: [Double]

    /// The drums of the model, in its order.
    public static let drums = [36, 38, 42, 46]
    private static let bandCount = 24, places = [0, 0.01, 0.03, 0.06, 0.11]
    private static let mostGroups = 5, alike = 1.2

    init(hits: [PlayedHit], groups: [Group], levels: [Double]) { (self.hits, self.groups, self.levels) = (hits, groups, levels) }

    public init(_ sound: [Float], rate: Double, progress: (Double) throws -> Void = { _ in }) throws {
        let hits = try PlayedHit.all(in: sound, rate: rate) { try progress(0.8 * $0) }
        self.init(sound, rate: rate, hits: hits)
        try progress(1)
    }

    /// `found` is everything that begins suddenly: also a breath, or the end of
    /// a sound.
    init(_ sound: [Float], rate: Double, hits found: [PlayedHit]) {
        let hits = Self.real(found, Self.features(sound, rate: rate, hits: found))
        // Once more, because each hit now has more time until the next.
        let (features, levels) = Self.features(sound, rate: rate, hits: hits)
        self.init(hits: hits, groups: Self.groups(features, features.map { HeardBeatModel.drum($0) }), levels: levels)
    }

    /// Those that somebody meant.
    private static func real(_ found: [PlayedHit], _ heard: (features: [[Float]], levels: [Double])) -> [PlayedHit] {
        /// Louder than nine of ten.
        func high(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted.isEmpty ? 0 : sorted[sorted.count - 1 - (sorted.count > 10 ? sorted.count / 10 : 0)]
        }
        let levels = heard.levels, loud = high(levels), strong = max(high(found.map(\.strength)), 1e-9)
        return found.indices.filter { index in
            let time = found[index].time, isFirst = index == 0, isLast = index == found.count - 1
            let before = min(1, isFirst ? time + 1 : time - found[index - 1].time), after = min(1, isLast ? 1 : found[index + 1].time - time)
            let more = [
                min(1, max(-3, (levels[index] - loud) / 20)),
                min(1, max(-3, log10(max(found[index].strength, 1e-9) / strong))),
                log10(before + 0.01), log10(after + 0.01),
                min(2, max(-2, isFirst ? 0 : (levels[index] - levels[index - 1]) / 20)),
                min(2, max(-2, isLast ? 0 : (levels[index + 1] - levels[index]) / 20)),
            ]
            return exp(HeardBeatModel.isHit(heard.features[index] + more.map(Float.init))[1]) > 0.35
        }.map { found[$0] }
    }

    /// How strong each band is at five moments of each hit, compared with the
    /// strongest moment.
    private static func features(_ sound: [Float], rate: Double, hits: [PlayedHit]) -> (features: [[Float]], levels: [Double]) {
        let size = 1 << max(8, Int(log2(rate * 0.021).rounded())), fft = FFT(size)
        let edges = (0...bandCount).map { index -> Int in
            let hertz = 40 * pow(min(16_000, rate * 0.45) / 40, Double(index) / Double(bandCount))
            return min(max(1, Int((hertz * Double(size) / rate).rounded())), size / 2 - 1)
        }
        // With silence at both ends.
        let padded = [Float](repeating: 0, count: size) + sound + [Float](repeating: 0, count: 2 * size + Int(0.2 * rate))
        var features: [[Float]] = [], levels: [Double] = []
        padded.withUnsafeBufferPointer { sound in
            for (index, hit) in hits.enumerated() {
                let next = index + 1 < hits.count ? hits[index + 1].time : .infinity
                var powers: [[Float]] = []
                for (number, place) in places.enumerated() {
                    // What begins later than that belongs to the next hit.
                    let begin = Int(((hit.time + place) * rate).rounded()) + size
                    guard number == 0 || hit.time + place + 0.5 * Double(size) / rate <= next, begin >= 0, begin + size <= sound.count else {
                        powers.append([Float](repeating: 0, count: bandCount))
                        continue
                    }
                    let strengths = fft.magnitudes(sound, begin, begin).0
                    powers.append((0..<bandCount).map { band in
                        strengths[edges[band]...max(edges[band], edges[band + 1] - 1)].reduce(0) { $0 + $1 * $1 }
                    })
                }
                let most = powers.map { $0.reduce(0, +) }.max() ?? 0
                features.append(powers.joined().map { Float(log10(Double($0 / (most + 1e-20)) + 1e-5)) / 2 + 1 })
                levels.append(10 * log10(Double(most) + 1e-12))
            }
        }
        return (features, levels)
    }

    /// The hits that sound alike, and the most likely drum for each group.
    private static func groups(_ features: [[Float]], _ logs: [[Double]]) -> [Group] {
        guard !features.isEmpty else { return [] }
        /// Around their middle, and as long as the others on average.
        func evened(_ vectors: [[Double]]) -> [[Double]] {
            let middle = mean(vectors), moved = vectors.map { zip($0, middle).map { $0 - $1 } }
            let length = (moved.reduce(0) { $0 + square($1) } / Double(moved.count)).squareRoot() + 1e-6
            return moved.map { $0.map { $0 / length } }
        }
        func mean(_ vectors: [[Double]]) -> [Double] {
            var sum = [Double](repeating: 0, count: vectors[0].count)
            for vector in vectors { for place in sum.indices { sum[place] += vector[place] } }
            return sum.map { $0 / Double(vectors.count) }
        }
        func square(_ vector: [Double]) -> Double { vector.reduce(0) { $0 + $1 * $1 } }
        func distance(_ a: [Double], _ b: [Double]) -> Double {
            var sum = 0.0
            for place in a.indices { sum += (a[place] - b[place]) * (a[place] - b[place]) }
            return sum
        }
        let points = zip(evened(features.map { $0.map(Double.init) }), evened(logs.map { $0.map { max(-6, $0) } })).map { $0 + $1 }

        // Each new middle is the point that is farthest from those before.
        var middles = [points.max { square($0) < square($1) }!]
        while middles.count < min(mostGroups, points.count) {
            let far = points.map { point in middles.map { distance(point, $0) }.min()! }
            guard let place = far.indices.max(by: { far[$0] < far[$1] }), far[place] > 1e-9 else { break }
            middles.append(points[place])
        }
        var nearest: [Int] = []
        for _ in 0..<50 {
            let now = points.map { point in middles.indices.min { distance(point, middles[$0]) < distance(point, middles[$1]) }! }
            if now == nearest { break }
            nearest = now
            for index in middles.indices {
                let own = points.indices.filter { nearest[$0] == index }.map { points[$0] }
                if !own.isEmpty { middles[index] = mean(own) }
            }
        }
        var groups = middles.indices.map { index in points.indices.filter { nearest[$0] == index } }.filter { !$0.isEmpty }

        /// Open and closed hi-hats count as one drum at first.
        func drum(_ group: [Int]) -> Int {
            let sum = mean(group.map { logs[$0] }), hats = mean(group.map { [log(exp(logs[$0][2]) + exp(logs[$0][3]))] })[0]
            return hats > max(sum[0], sum[1]) ? sum[2] >= sum[3] ? 2 : 3 : sum[0] >= sum[1] ? 0 : 1
        }
        // Groups that mean the same drum and are near to each other are one.
        while groups.count > 1 {
            var best: (distance: Double, a: Int, b: Int)?
            for a in groups.indices {
                for b in groups.indices.prefix(a) where min(drum(groups[a]), 2) == min(drum(groups[b]), 2) {
                    let apart = distance(mean(groups[a].map { points[$0] }), mean(groups[b].map { points[$0] })).squareRoot()
                    if apart < best?.distance ?? alike { best = (apart, a, b) }
                }
            }
            guard let best else { break }
            groups[best.b] = (groups[best.b] + groups[best.a]).sorted()
            groups.remove(at: best.a)
        }
        // In the order of the drums, and what is heard more often first.
        return groups.map { (drum: drum($0), hits: $0) }.sorted { ($0.drum, -$0.hits.count, $0.hits[0]) < ($1.drum, -$1.hits.count, $1.hits[0]) }.enumerated().map { index, group in
            let middle = mean(group.hits.map { points[$0] })
            return Group(id: index, hits: group.hits, example: group.hits.min { distance(points[$0], middle) < distance(points[$1], middle) }!, drum: drums[group.drum])
        }
    }

    /// From 30 to 127, compared with the other hits of its group.
    private func velocity(of hit: Int, usual: Double) -> Int {
        min(127, max(30, Int((100 + 2.5 * (levels[hit] - usual)).rounded())))
    }

    /// Every hit that has a drum, in time.
    public var played: [(time: Double, drum: Int, velocity: Int)] {
        groups.flatMap { group -> [(time: Double, drum: Int, velocity: Int)] in
            guard let drum = group.drum else { return [] }
            let usual = group.hits.map { levels[$0] }.sorted()[group.hits.count / 2]
            return group.hits.map { (hits[$0].time, drum, velocity(of: $0, usual: usual)) }
        }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
    }
}

extension Project {
    /// The notes of a beat that was heard in a clip, as they are played there.
    /// Times of the beat are from the beginning of what is heard of its file.
    /// `grid` is the length of a step in quarter notes to put them on.
    public func notes(of beat: HeardBeat, in clip: UUID, grid: Double?) -> [Note] {
        guard let source = self.clip(clip) else { return [] }
        let map = tempoMap, begin = map.quarters(at: source.start), end = map.quarters(at: source.end)
        var all: [(start: Double, drum: Int, velocity: Int)] = []
        for hit in beat.played {
            let time = source.start + hit.time / source.speed
            var place = map.quarters(at: time)
            if let grid {
                // Every bar begins with a step, also one that is not a whole number of them.
                let bar = map.bar(at: time), first = map.quarters(at: map.start(ofBar: bar))
                place = min(first + ((place - first) / grid).rounded() * grid, map.quarters(at: map.start(ofBar: bar + 1)))
            }
            guard place < end - 1e-6 else { continue }
            place = max(begin, place)
            // Two of them on one step are one note.
            if let same = all.lastIndex(where: { abs($0.start - place) < 1e-6 && $0.drum == hit.drum }) {
                all[same].velocity = max(all[same].velocity, hit.velocity)
            } else {
                all.append((place, hit.drum, hit.velocity))
            }
        }
        return all.map { Note(start: $0.start - begin, length: min(0.25, end - $0.start), pitch: $0.drum, velocity: $0.velocity) }
    }

    /// Whether the hits meet the sixteenths of the project. Without a click
    /// they are a quarter of a sixteenth away from them on average.
    public func isInTime(_ beat: HeardBeat, in clip: UUID) -> Bool {
        guard let source = self.clip(clip), beat.hits.count >= 4 else { return false }
        let map = tempoMap
        let away = beat.hits.map { hit -> Double in
            let place = 4 * map.quarters(at: source.start + hit.time / source.speed)
            return abs(place - place.rounded())
        }
        return away.reduce(0, +) / Double(away.count) < 0.17
    }

    /// A new drum track below the one of the clip, which is muted. Returns it.
    public mutating func addBeat(_ beat: HeardBeat, from clip: UUID, name: String, instrument: Effect, grid: Double?) -> UUID? {
        let notes = notes(of: beat, in: clip, grid: grid)
        guard let row = trackIndex(ofClip: clip), let source = self.clip(clip), !notes.isEmpty else { return nil }
        var track = Track(name: name)
        track.instrument = instrument
        track.clips = [Clip(notes: notes, start: source.start, length: source.length)]
        insert([track], below: row)
        updateClips([clip]) { $0.mute = true }
        return track.id
    }
}
