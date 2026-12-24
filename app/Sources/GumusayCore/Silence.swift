// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Where something is sung or played in a recording, and where there is only
/// the room.
public struct SoundFinder: Equatable, Sendable {
    /// How long one of the levels is, in seconds.
    public static let step = 0.01
    /// In dB, of the louder channel.
    public let levels: [Float]
    /// What is louder is sound, in dB. The first one is a guess; nil if there
    /// is no silence to speak of.
    public let guess: Double?
    public static let range = -80.0...(-10)

    public init(_ channels: [[Float]], rate: Double) {
        let count = channels.first?.count ?? 0, long = max(1, Self.step * rate)
        self.init(levels: (0..<Int((Double(count) / long).rounded(.up))).map { place in
            let from = min(count, Int(Double(place) * long)), to = min(count, max(from + 1, Int(Double(place + 1) * long)))
            var loudest: Float = 0
            for channel in channels {
                var sum: Float = 0
                for index in from..<to { sum += channel[index] * channel[index] }
                loudest = max(loudest, sum / Float(max(1, to - from)))
            }
            return 10 * log10(max(loudest, 1e-12))
        })
    }

    public init(levels: [Float]) {
        self.levels = levels
        let sorted = levels.sorted()
        guard sorted.count > 20 else {
            guess = nil
            return
        }
        // Between the quiet moments and the loud ones, nearer to the quiet.
        let quiet = max(Self.range.lowerBound, Double(sorted[sorted.count / 20])), loud = Double(sorted[sorted.count * 19 / 20])
        guess = loud - quiet < 18 ? nil : min(max(Self.range.lowerBound, quiet + 0.35 * (loud - quiet)), Self.range.upperBound)
    }

    /// In seconds from the beginning, with a little before and after each. A
    /// shorter pause than `pause` is part of the music.
    public func sounds(above threshold: Double, pause: Double = 0.3, before: Double = 0.05, after: Double = 0.1) -> [Range<Double>] {
        let limit = Float(threshold), length = Double(levels.count) * Self.step
        var found: [Range<Int>] = [], begin: Int?
        for (place, level) in levels.enumerated() {
            // Something that fades is heard for longer than it takes to begin.
            if level > limit { begin = begin ?? place } else if level < limit - 6, let start = begin {
                found.append(start..<place)
                begin = nil
            }
        }
        if let begin { found.append(begin..<levels.count) }
        var sounds: [Range<Double>] = []
        // A single click is no sound.
        for one in found where one.count > 2 {
            let from = max(0, Double(one.lowerBound) * Self.step - before), to = min(length, Double(one.upperBound) * Self.step + after)
            if let last = sounds.last, from - last.upperBound < pause { sounds[sounds.count - 1] = last.lowerBound..<to } else { sounds.append(from..<to) }
        }
        return sounds
    }
}

extension Project {
    /// Takes out of a clip what is outside of `parts`, which are in order and
    /// in seconds of the song. Returns the clips that stay.
    public mutating func keep(_ parts: [Range<Double>], of id: UUID) -> Set<UUID> {
        guard let row = trackIndex(ofClip: id), let clip = clip(id), let index = tracks[row].clips.firstIndex(where: { $0.id == id }) else { return [] }
        let inside = parts.map { $0.clamped(to: clip.start..<clip.end) }.filter { $0.upperBound - $0.lowerBound >= Self.shortestClip }
        let pieces = inside.enumerated().map { number, part in
            var piece = number == 0 ? clip : clip.copy() // one of them keeps its name
            (piece.start, piece.offset, piece.length) = (part.lowerBound, clip.offset + part.lowerBound - clip.start, part.upperBound - part.lowerBound)
            // So short that no one hears it, but there is no click.
            if part.lowerBound > clip.start { piece.fadeIn = 0.005 }
            if part.upperBound < clip.end { piece.fadeOut = 0.02 }
            piece.fitFades()
            return piece
        }
        tracks[row].clips.replaceSubrange(index...index, with: pieces)
        return Set(pieces.map(\.id))
    }

    /// The part of the file that a clip needs to play backwards: what is heard,
    /// and as much before as after it, so that it stays in its place.
    public func mirror(of id: UUID) -> Range<Double>? {
        guard let clip = clip(id), let file = clip.file.flatMap(file) else { return nil }
        let heard = clip.heardPart, room = max(0, min(1, heard.lowerBound, file.length - heard.upperBound))
        return heard.lowerBound - room..<heard.upperBound + room
    }
}
