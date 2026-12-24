// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How a clip plays its file: faster or slower, higher or lower. Neither
/// changes the other.
public struct Stretch: Hashable, Sendable {
    /// 2 is twice as fast.
    public let speed: Double
    /// In semitones; may be between two.
    public let pitch: Double

    /// What can be chosen. A clip that follows the tempo may go further.
    public static let speeds = 0.25...4.0
    public static let pitches = -24.0...24.0
    static let possible = 0.1...10.0

    public init(speed: Double = 1, pitch: Double = 0) { (self.speed, self.pitch) = (speed, pitch) }

    /// Whether the file plays as it is.
    public var isNone: Bool { abs(speed - 1) < 0.000_001 && abs(pitch) < 0.000_1 }

    /// "112 %  +2 st"; empty if there is nothing to say.
    public var text: String {
        var parts: [String] = []
        if abs(speed - 1) >= 0.000_5 { parts.append("\((speed * 100).formatted(.number.precision(.fractionLength(0...1)))) %") }
        if abs(pitch) >= 0.005 { parts.append(pitch.formatted(.number.precision(.fractionLength(0...2)).sign(strategy: .always())) + " st") }
        return parts.joined(separator: "  ")
    }
}

/// A file in the way that a clip needs it.
public struct StretchedFile: Hashable, Sendable {
    public let file: UUID
    public let stretch: Stretch

    public init(file: UUID, stretch: Stretch) { (self.file, self.stretch) = (file, stretch) }
}

extension Project.Clip {
    public var stretch: Stretch { Stretch(speed: speed, pitch: pitch) }
    /// nil if it plays a file as it is, or notes.
    public var stretched: StretchedFile? { stretch.isNone ? nil : file.map { StretchedFile(file: $0, stretch: stretch) } }
    /// Whether versions before 0.8 would play it wrongly.
    var isStretched: Bool { stretched != nil || tempo != nil }

    /// The same sound in more or less time, from the same beginning.
    mutating func change(speed new: Double) {
        let ratio = speed / new
        (offset, length, speed) = (offset * ratio, length * ratio, new)
        fitFades()
    }

    /// The part of the file that is heard, in its own seconds.
    public var heardPart: Range<Double> { offset * speed..<max(offset, offset + length) * speed }
}

extension Project {
    /// The files that have to be made before everything can be heard.
    public var stretchedFiles: Set<StretchedFile> { Set(clips.compactMap(\.stretched)) }

    /// The project with ordinary clips instead of stretched ones, for
    /// everything that only plays files as they are. `made` gives the file in
    /// which one is stretched already; clips without one are left out.
    public func baked(_ made: (StretchedFile) -> AudioFile?) -> Project {
        guard clips.contains(where: \.isStretched) else { return self }
        var copy = self
        for row in copy.tracks.indices {
            copy.tracks[row].clips = copy.tracks[row].clips.compactMap { clip in
                var plain = clip
                (plain.speed, plain.pitch, plain.tempo) = (1, 0, nil)
                (plain.takes, plain.take) = ([], 0)
                guard let wanted = clip.stretched else { return plain }
                guard let file = made(wanted) else { return nil }
                copy.addFile(file)
                plain.file = file.id
                return plain
            }
        }
        return copy
    }

    /// How fast a clip plays that is `bpm` beats per minute fast by itself. It
    /// follows the tempo that there is where it begins.
    func speed(following bpm: Double, at time: Double) -> Double {
        min(max(Stretch.possible.lowerBound, tempo(at: time).bpm / bpm), Stretch.possible.upperBound)
    }

    /// Lets audio clips play faster or slower, and higher or lower. With `own`,
    /// their own tempo, they follow the project instead. Clips keep their
    /// places relative to the first one, so that a song that was cut, or its
    /// stems, stay together.
    public mutating func stretchClips(_ ids: Set<UUID>, speed: Double, pitch: Double, following own: Double? = nil) {
        guard let first = clips.filter({ ids.contains($0.id) && !$0.hasNotes }).map(\.start).min() else { return }
        let new = own.map { self.speed(following: $0, at: first) } ?? min(max(Stretch.speeds.lowerBound, speed), Stretch.speeds.upperBound)
        for row in tracks.indices where tracks[row].instrument == nil {
            let chosen = tracks[row].clips.filter { ids.contains($0.id) }
            guard !chosen.isEmpty else { continue }
            let isAll = chosen.count == tracks[row].clips.count
            tracks[row].clips.removeAll { ids.contains($0.id) }
            for var clip in chosen {
                clip.start = first + (clip.start - first) * clip.speed / new
                clip.change(speed: new)
                clip.pitch = min(max(Stretch.pitches.lowerBound, pitch), Stretch.pitches.upperBound)
                clip.tempo = own
                place(clip, on: row)
            }
            // What happens to the sound of a track goes with it.
            if isAll, let old = chosen.first?.speed, chosen.allSatisfy({ $0.speed == old }), old != new {
                tracks[row].stretchAutomation(by: old / new, around: first)
            }
        }
    }

    /// Lets a song follow the tempo of the project: all clips of its file on
    /// that track. `bpm` is how fast it sounds now, and `bar` is where in the
    /// clip a bar begins now; it goes to the nearest one of the project.
    public mutating func fit(_ id: UUID, bpm: Double, bar: Double?, semitones: Double = 0) {
        guard let row = trackIndex(ofClip: id), let clip = clip(id), let file = clip.file, bpm > 0 else { return }
        let ids = Set(tracks[row].clips.filter { $0.file == file }.map(\.id))
        stretchClips(ids, speed: 1, pitch: clip.pitch + semitones, following: bpm / clip.speed)
        guard let bar, let new = self.clip(id) else { return }
        let time = new.start + bar * clip.speed / new.speed
        let map = tempoMap
        var shift = map.nearestBar(to: time) - time
        // Nothing can begin before the beginning.
        let first = clips.filter { ids.contains($0.id) }.map(\.start).min() ?? 0
        if first + shift < -0.000_1 { shift = map.start(ofBar: map.bar(at: time + shift) + 1) - time }
        moveClips(ids, by: shift, tracks: 0)
    }

    /// Those that were heard in a clip when it had another speed.
    public mutating func setChords(_ heard: HeardSong, ofClip id: UUID, atSpeed speed: Double, semitones: Double) {
        guard let clip = clip(id), speed > 0 else { return }
        setChords(heard.stretched(Stretch(speed: clip.speed / speed, pitch: semitones)).chords, ofClip: id)
    }

    /// A clip as it is when its end is pulled to a time without cutting
    /// anything: the same sound in more or less time.
    public func stretched(_ clip: Clip, toEnd time: Double) -> Clip {
        var clip = clip
        guard !clip.hasNotes else { return clip }
        let sound = clip.length * clip.speed
        let new = min(max(Stretch.speeds.lowerBound, sound / max(Self.shortestClip, time - clip.start)), Stretch.speeds.upperBound)
        clip.change(speed: new)
        return clip
    }

    public mutating func stretchClip(_ id: UUID, toEnd time: Double) {
        guard let clip = clip(id), !clip.hasNotes else { return }
        let speed = stretched(clip, toEnd: time).speed
        // One that follows the tempo goes on doing so, from its new length on.
        stretchClips([id], speed: speed, pitch: clip.pitch, following: clip.tempo.map { _ in tempo(at: clip.start).bpm / speed })
    }
}

extension HeardSong {
    /// How a clip sounds that plays this file faster or higher.
    public func stretched(_ stretch: Stretch) -> HeardSong {
        var song = self
        song.tempo?.bpm *= stretch.speed
        song.tempo?.firstBar /= stretch.speed
        song.tempo?.bars = tempo?.bars.map { $0 / stretch.speed } ?? []
        song.key = key?.transposed(by: Int(stretch.pitch.rounded()))
        song.chords = chords.map { HeardChord(time: $0.time / stretch.speed, chord: $0.chord?.transposed(by: Int(stretch.pitch.rounded()))) }
        return song
    }
}

extension Key {
    public func transposed(by semitones: Int) -> Key { Key(note: ((note + semitones) % 12 + 12) % 12, minor: minor) }

    /// The shortest way to the notes of another key. A minor key has those of
    /// the major key three semitones above it.
    public func semitones(to other: Key) -> Int {
        func major(_ key: Key) -> Int { key.note + (key.minor ? 3 : 0) }
        let up = ((major(other) - major(self)) % 12 + 12) % 12
        return up > 6 ? up - 12 : up
    }
}
