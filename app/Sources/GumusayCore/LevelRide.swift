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
    static let faint = 15.0
    /// Something shorter, in seconds, that is softer by so much is a breath.
    static let breath = (seconds: 0.7, softer: 6.0)

    public init(_ channels: [[Float]], rate: Double) {
        let finder = SoundFinder(channels, rate: rate), step = SoundFinder.step
        levels = finder.levels
        let powers = Self.powers(channels, rate: rate), length = Double(finder.levels.count) * step
        let parts = (finder.guess ?? Self.limit(finder.levels)).map { finder.sounds(above: $0, pause: 0.25, before: 0.03, after: 0.05) } ?? (length > 0 ? [0..<length] : [])
        let all = parts.flatMap { Self.pieces(of: $0, powers) }.compactMap { part -> Phrase? in
            let tenths = Self.tenths(powers, in: part)
            guard let loudest = tenths.max(), loudest > 1e-9 else { return nil }
            // Without its pauses, as loudness is measured.
            let heard = tenths.filter { $0 > loudest / 16 }
            return Phrase(part: part, loudness: 10 * log10(heard.reduce(0, +) / Double(heard.count)))
        }
        let middle = Self.middle(all)
        phrases = all.filter { phrase in
            let isShort = phrase.part.upperBound - phrase.part.lowerBound < Self.breath.seconds
            return phrase.loudness > middle - (isShort ? Self.breath.softer : Self.faint)
        }
    }

    private init(phrases: [Phrase], levels: [Float]) { (self.phrases, self.levels) = (phrases, levels) }

    /// The same sound at another level.
    func louder(by db: Double) -> LevelRide {
        guard db != 0 else { return self }
        return LevelRide(phrases: phrases.map { Phrase(part: $0.part, loudness: $0.loudness + db) }, levels: levels.map { $0 + Float(db) })
    }

    /// Between a noisy room and a voice in it; nil if there is no difference
    /// to speak of.
    private static func limit(_ levels: [Float]) -> Double? {
        let sorted = levels.sorted()
        guard sorted.count > 20 else { return nil }
        let quiet = Double(sorted[sorted.count / 20]), loud = Double(sorted[sorted.count * 19 / 20])
        return loud - quiet > 12 ? loud - 0.45 * (loud - quiet) : nil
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
    /// The way of the faders for what was heard in some clips.
    public struct Ride: Sendable {
        public struct Part: Sendable {
            public let clip: Clip
            /// As loud as the clip plays it.
            public let sound: LevelRide
            /// What all phrases of the track come near to, in dB.
            let target: Double
            /// Where the fader is without this, in dB.
            let base: Double

            /// Where a place in the sound is in the song.
            func time(_ seconds: Double) -> Double { min(max(clip.start, clip.start + seconds / clip.speed), clip.end) }
        }

        /// In order, for each track.
        public fileprivate(set) var tracks: [(id: UUID, parts: [Part])] = []
        /// How much of the way to the target the fader goes, from 0 to 1.
        public var amount = 0.7

        public var count: Int { tracks.reduce(0) { $0 + $1.parts.reduce(0) { $0 + $1.sound.phrases.count } } }

        /// How far the fader goes for a phrase, in dB: not beyond its end.
        public func gain(for phrase: LevelRide.Phrase, in part: Part) -> Double {
            min(max(-LevelRide.most, (part.target - phrase.loudness) * amount), LevelRide.most, max(0, Project.loudest - part.base))
        }

        /// From the softest phrase of the first track to its loudest one, in
        /// dB: before and after.
        public var spread: (before: Double, after: Double) {
            let all = (tracks.first?.parts ?? []).flatMap { part in part.sound.phrases.map { (before: $0.loudness, after: $0.loudness + gain(for: $0, in: part)) } }
            func spread(_ values: [Double]) -> Double { (values.max() ?? 0) - (values.min() ?? 0) }
            return (spread(all.map(\.before)), spread(all.map(\.after)))
        }
    }

    private static let hair = 0.01

    /// Plans it for clips and how loud their files are. nil if there are no
    /// two phrases.
    public func ride(_ heard: [(clip: Clip, sound: LevelRide)]) -> Ride? {
        var ride = Ride()
        for track in tracks {
            // Not if a clip was changed in the meantime.
            let parts = heard.filter { track.clips.contains($0.clip) && !$0.sound.phrases.isEmpty }.sorted { $0.clip.start < $1.clip.start }
                .map { (clip: $0.clip, sound: $0.sound.louder(by: $0.clip.gain)) }
            guard !parts.isEmpty else { continue }
            let target = LevelRide.middle(parts.flatMap(\.sound.phrases)), line = track.automation(of: .volume)
            /// Clips without a gap between them have the same.
            var base = track.volume
            ride.tracks.append((track.id, parts.indices.map { index in
                let clip = parts[index].clip
                if let line, index == 0 || parts[index - 1].clip.end < clip.start - 2 * Self.hair {
                    var last = index
                    while last + 1 < parts.count, parts[last].clip.end >= parts[last + 1].clip.start - 2 * Self.hair { last += 1 }
                    // What was drawn before them, or after them at the beginning of the song.
                    let place = clip.start > Self.hair ? clip.start - Self.hair : parts[last].clip.end + Self.hair
                    base = line.value(at: place).map(Automation.level) ?? track.volume
                }
                return Ride.Part(clip: clip, sound: parts[index].sound, target: target, base: base)
            }))
        }
        return ride.count > 1 ? ride : nil
    }

    /// Lets the faders follow, as automation that can be changed like any
    /// other. Outside of the clips it stays as it was. Doing it again changes
    /// nothing.
    public mutating func apply(_ ride: Ride) {
        let hair = Self.hair, way = 0.15
        for (id, parts) in ride.tracks {
            guard let row = tracks.firstIndex(where: { $0.id == id }), parts.allSatisfy({ tracks[row].clips.contains($0.clip) }) else { continue }
            let before = tracks[row].automation(of: .volume)
            var points = before?.points.filter { point in !parts.contains { $0.clip.start - hair <= point.time && point.time <= $0.clip.end + hair } } ?? []
            for part in parts {
                // The fader stands still in a phrase and moves in the pauses.
                var own: [Automation.Point] = []
                for phrase in part.sound.phrases {
                    let level = Automation.value(ofLevel: part.base + ride.gain(for: phrase, in: part))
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
                let clip = part.clip, base = Automation.value(ofLevel: part.base)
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
