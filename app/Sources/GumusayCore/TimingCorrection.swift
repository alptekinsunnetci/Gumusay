// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Where the hits of a recording are, and where they would be on the grid.
public struct TimingCorrection: Equatable, Sendable {
    /// The lines that the hits go to.
    public enum Grid: String, CaseIterable, Sendable {
        case quarter, eighth, triplet, sixteenth, sixteenthTriplet

        /// In quarter notes.
        public var step: Double {
            switch self {
            case .quarter: 1
            case .eighth: 1.0 / 2
            case .triplet: 1.0 / 3
            case .sixteenth: 1.0 / 4
            case .sixteenthTriplet: 1.0 / 6
            }
        }
    }

    /// In the time of the project, one after the other.
    public let hits: [PlayedHit]
    /// The time that is heard. The hits around it stay where they are, and
    /// none goes over its end, where it would be cut off or heard twice.
    public let heard: Range<Double>
    public let map: TempoMap
    public var grid: Grid
    /// How much of the way to the line, from 0 to 1.
    public var strength = 1.0

    /// `grid` is nil to choose the one that explains the hits best.
    public init(_ hits: [PlayedHit], map: TempoMap, heard: Range<Double> = -.infinity..<(.infinity), grid: Grid? = nil) {
        (self.hits, self.map, self.heard) = (hits, map, heard)
        self.grid = grid ?? Self.grid(for: hits.map(\.time).filter(heard.contains), in: map)
    }

    /// Those that are heard.
    public var count: Int { hits.count { heard.contains($0.time) } }

    private static func line(near time: Double, _ grid: Grid, in map: TempoMap) -> Double {
        map.seconds(at: map.line(nearQuarter: map.quarters(at: time), step: grid.step))
    }

    /// Every grid says how likely the hits are: near its lines very likely,
    /// but less so the more lines it has.
    private static func grid(for times: [Double], in map: TempoMap) -> Grid {
        let spread = 0.015
        func likely(_ grid: Grid) -> Double {
            times.reduce(0) { sum, time in
                let quarter = map.tempo(at: time).quarter, away = (time - line(near: time, grid, in: map)) / spread
                return sum + log(0.95 * grid.step * exp(-away * away / 2) / (spread * 2.507) + 0.05 / quarter)
            }
        }
        let all = Grid.allCases.map { ($0, likely($0)) }
        return all.max { $0.1 < $1.1 }?.0 ?? .sixteenth
    }

    /// The line that each hit belongs to. Nil for those that go along with
    /// the hits around them: between two lines, or before or after a stronger
    /// one on the same line, such as the first stroke of a flam.
    public var lines: [Double?] {
        var lines = [Double?](repeating: nil, count: hits.count), owner: (line: Double, index: Int, weight: Double)?
        for (index, hit) in hits.enumerated() where heard.contains(hit.time) {
            let line = Self.line(near: hit.time, grid, in: map), step = grid.step * map.tempo(at: hit.time).quarter
            let away = abs(hit.time - line) / step
            guard away < 0.4, line < heard.upperBound - 0.01 else { continue }
            let weight = hit.strength * (1 - away)
            if let last = owner, abs(last.line - line) < 1e-6 {
                guard weight > last.weight else { continue }
                lines[last.index] = nil
            }
            lines[index] = line
            owner = (line, index, weight)
        }
        return lines
    }

    /// Where each hit will be.
    public var targets: [Double] {
        let lines = lines
        // How far those on a line move, and the others as much as both around them.
        let known = hits.indices.compactMap { index -> (time: Double, by: Double)? in
            let time = hits[index].time
            return heard.contains(time) ? lines[index].map { (time, strength * ($0 - time)) } : (time, 0)
        }
        var next = 0
        var targets = hits.map { hit -> Double in
            while next < known.count, known[next].time < hit.time { next += 1 }
            let after = next < known.count ? known[next] : nil, before = next > 0 ? known[next - 1] : nil
            guard let after else { return hit.time + (before?.by ?? 0) }
            guard let before else { return hit.time + after.by }
            return hit.time + before.by + (after.by - before.by) * (hit.time - before.time) / (after.time - before.time)
        }
        // Never two at once.
        for index in targets.indices.dropFirst() { targets[index] = max(targets[index], targets[index - 1] + 0.02) }
        return targets
    }

    /// How far the hits are from their lines, on average and in seconds.
    public var unevenness: Double {
        let away = zip(hits, lines).compactMap { hit, line in line.map { abs($0 - hit.time) } }
        return away.isEmpty ? 0 : away.reduce(0, +) / Double(away.count)
    }

    /// Whether the hits are anywhere between the lines, as if the tempo were
    /// another one.
    public var fits: Bool { count == 0 || distance < 0.2 }

    /// On average, in steps of the grid; loud hits count more. Those that have
    /// nothing to do with the grid are a quarter of a step away.
    var distance: Double {
        var sum = 0.0, all = 1e-9
        for hit in hits where heard.contains(hit.time) {
            let away = abs(hit.time - Self.line(near: hit.time, grid, in: map)) / (grid.step * map.tempo(at: hit.time).quarter)
            (sum, all) = (sum + hit.strength * away, all + hit.strength)
        }
        return sum / all
    }

    /// Hits of several recordings of the same playing: what is heard in two of
    /// them at almost the same time is one.
    public static func together(_ all: [[PlayedHit]]) -> [PlayedHit] {
        var hits: [PlayedHit] = []
        for hit in all.joined().sorted(by: { $0.time < $1.time }) {
            if let last = hits.last, hit.time - last.time < 0.03 {
                // The nearer microphone hears it louder and first.
                if hit.strength > 2 * last.strength { hits[hits.count - 1] = hit }
            } else {
                hits.append(hit)
            }
        }
        return hits
    }
}
