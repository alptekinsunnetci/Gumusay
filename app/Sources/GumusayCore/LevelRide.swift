// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Rides the fader as an engineer does while somebody sings or speaks: what is
/// too soft gets louder and what is too loud softer, phrase by phrase.
/// Nothing changes within a phrase, so that it keeps its expression.
public struct LevelRide: Sendable {
    public struct Phrase: Equatable, Sendable {
        /// In seconds from the beginning of the sound.
        public let part: Range<Double>
        /// To the ear, in dB.
        public let loudness: Double
    }

    /// In order. Without breaths and noises, which stay as loud as what is
    /// next to them.
    public let phrases: [Phrase]
    /// In dB, for each hundredth of a second, to draw it.
    public let levels: [Float]

    /// A fader is not moved further than this, in dB.
    public static let most = 10.0
    /// Phrases without a pause are not longer, in seconds.
    static let longest = 5.0
    /// What is softer than the others by more than this is no phrase, in dB.
    static let faint = 18.0

    public init(_ channels: [[Float]], rate: Double) {
        let finder = SoundFinder(channels, rate: rate), step = SoundFinder.step
        levels = finder.levels
        let powers = Self.powers(channels, rate: rate), length = Double(finder.levels.count) * step
        let parts = finder.guess.map { finder.sounds(above: $0, pause: 0.25, before: 0.03, after: 0.05) } ?? (length > 0 ? [0..<length] : [])
        let all = parts.flatMap { Self.pieces(of: $0, powers) }.compactMap { part -> Phrase? in
            let tenths = Self.tenths(powers, in: part)
            guard let loudest = tenths.max(), loudest > 1e-9 else { return nil }
            // Without its pauses, as loudness is measured.
            let heard = tenths.filter { $0 > loudest / 16 }
            return Phrase(part: part, loudness: 10 * log10(heard.reduce(0, +) / Double(heard.count)))
        }
        let middle = Self.middle(all)
        phrases = all.filter { $0.loudness > middle - Self.faint }
    }

    /// The loudness that half of what is sung is above.
    public static func middle(_ phrases: [Phrase]) -> Double {
        let sorted = phrases.sorted { $0.loudness < $1.loudness }
        var left = sorted.reduce(0) { $0 + $1.part.upperBound - $1.part.lowerBound } / 2
        for phrase in sorted {
            left -= phrase.part.upperBound - phrase.part.lowerBound
            if left <= 0 { return phrase.loudness }
        }
        return 0
    }

    /// How far the fader goes for a phrase, in dB. `target` is what all of them
    /// come near to; with an `amount` of 1 they are all as loud as that.
    public static func gain(for phrase: Phrase, target: Double, amount: Double) -> Double {
        min(max(-most, (target - phrase.loudness) * amount), most)
    }

    /// The mean squares of every hundredth of a second, as the ear weighs them.
    private static func powers(_ channels: [[Float]], rate: Double) -> [Double] {
        let count = channels.first?.count ?? 0, long = max(1, SoundFinder.step * rate)
        var powers = [Double](repeating: 0, count: Int((Double(count) / long).rounded(.up)))
        for channel in channels {
            var shelf = Biquad.highShelf(frequency: 1681.974450955533, gain: 3.999843853973347, q: 0.7071752369554196, rate: rate)
            var cut = Biquad.weightingCut(frequency: 38.13547087602444, q: 0.5003270373238773, rate: rate)
            for (index, sample) in channel.enumerated() {
                let value = cut.next(shelf.next(Double(sample)))
                powers[min(powers.count - 1, Int(Double(index) / long))] += value * value / long
            }
        }
        return powers
    }

    private static func tenths(_ powers: [Double], in part: Range<Double>) -> [Double] {
        let from = min(powers.count, Int((part.lowerBound / SoundFinder.step).rounded())), to = min(powers.count, max(from, Int((part.upperBound / SoundFinder.step).rounded())))
        return stride(from: from, to: to, by: 10).map { start in
            let end = min(start + 10, to)
            return powers[start..<end].reduce(0, +) / Double(end - start)
        }
    }

    /// Somebody who does not breathe sings in phrases nevertheless: a long part
    /// is cut where it is softest.
    private static func pieces(of part: Range<Double>, _ powers: [Double]) -> [Range<Double>] {
        guard part.upperBound - part.lowerBound > longest else { return [part] }
        let tenths = tenths(powers, in: part)
        // Not near to its ends.
        let inside = 15..<(tenths.count - 15)
        guard let place = inside.min(by: { tenths[$0 - 1] + tenths[$0] < tenths[$1 - 1] + tenths[$1] }) else { return [part] }
        let cut = part.lowerBound + Double(place) * 10 * SoundFinder.step
        return pieces(of: part.lowerBound..<cut, powers) + pieces(of: cut..<part.upperBound, powers)
    }
}

extension Project {
    /// What was heard in one clip.
    public struct HeardPhrases: Sendable {
        public let clip: Clip
        public let ride: LevelRide

        public init(clip: Clip, ride: LevelRide) { (self.clip, self.ride) = (clip, ride) }

        /// Where a place in the sound is in the song.
        func time(_ seconds: Double) -> Double { min(max(clip.start, clip.start + seconds / clip.speed), clip.end) }
    }

    /// Lets the fader of each track follow what was heard in its clips, as
    /// automation that can be changed like any other. Outside of the clips it
    /// stays as it was. Doing it again begins anew from the fader.
    public mutating func ride(_ heard: [HeardPhrases], amount: Double) {
        for row in tracks.indices {
            // Not if a clip was changed in the meantime.
            let parts = heard.filter { part in tracks[row].clips.contains(part.clip) && !part.ride.phrases.isEmpty }.sorted { $0.clip.start < $1.clip.start }
            guard !parts.isEmpty else { continue }
            let target = LevelRide.middle(parts.flatMap(\.ride.phrases))
            let before = tracks[row].automation(of: .volume), fader = tracks[row].volume
            let base = Automation.value(ofLevel: fader), hair = 0.01, way = 0.15
            var points = before?.points.filter { point in !parts.contains { $0.clip.start - hair <= point.time && point.time <= $0.clip.end + hair } } ?? []
            for part in parts {
                // The fader stands still in a phrase and moves in the pauses.
                var own: [Automation.Point] = []
                for phrase in part.ride.phrases {
                    let level = Automation.value(ofLevel: fader + LevelRide.gain(for: phrase, target: target, amount: amount))
                    var (from, to) = (part.time(phrase.part.lowerBound), part.time(phrase.part.upperBound))
                    if let last = own.last, from - last.time < way {
                        // No pause: a short way around the place where they meet.
                        let half = min(way / 2, (to - from) / 3, (last.time - own[own.count - 2].time) / 3), middle = (from + last.time) / 2
                        own[own.count - 1].time = middle - half
                        from = middle + half
                    } else if let last = own.last, from - last.time > 2 * way {
                        own.append(.init(time: from - way, value: last.value))
                    }
                    to = max(to, from)
                    own += [.init(time: from, value: level), .init(time: to, value: level)]
                }
                guard let first = own.first, let last = own.last else { continue }
                let clip = part.clip
                /// Another clip that is ridden begins or ends there.
                func meets(_ time: Double) -> Bool { parts.contains { $0.clip.id != clip.id && $0.clip.start - 2 * hair < time && time < $0.clip.end + 2 * hair } }
                if clip.start > hair, !meets(clip.start) { points.append(.init(time: clip.start - hair, value: before?.value(at: clip.start - hair) ?? base)) }
                points += [.init(time: clip.start, value: first.value)] + own + [.init(time: clip.end, value: last.value)]
                if !meets(clip.end) { points.append(.init(time: clip.end + hair, value: before?.value(at: clip.end + hair) ?? base)) }
            }
            tracks[row].set(Automation(target: .volume, points: Self.tidy(points)))
        }
    }

    /// Without the points that a straight line has anyway.
    private static func tidy(_ points: [Automation.Point]) -> [Automation.Point] {
        var tidy: [Automation.Point] = []
        for point in points.sorted(by: { $0.time < $1.time }) {
            if tidy.count > 1, tidy[tidy.count - 1].value == point.value, tidy[tidy.count - 2].value == point.value { tidy.removeLast() }
            if tidy.last == point { continue }
            tidy.append(point)
        }
        return tidy
    }
}
