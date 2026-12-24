// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only
//
// The notes are found as in Basic Pitch, basic_pitch/note_creation.py
// (https://github.com/spotify/basic-pitch, commit fa5997a),
// Copyright 2022 Spotify AB, Apache License 2.0; see
// LICENSES/basic-pitch.txt. Written anew in Swift, with sorted candidates in
// place of a search through everything for each note.

import Foundation

/// What the model hears in a song: for each moment and each of the 88 keys of
/// a piano how likely it is that a note sounds, and that one begins.
public struct PitchActivity: Sendable {
    public static let keys = 88
    public static let lowestPitch = 21
    public let frames: Int
    let sounds: [Float]
    let begins: [Float]

    init(frames: Int, sounds: [Float], begins: [Float]) {
        (self.frames, self.sounds, self.begins) = (frames, sounds, begins)
    }

    /// Reads the file of the AI service: 32-bit floats, first how likely the
    /// notes sound, moment by moment, then how likely they begin.
    public init?(data: Data) {
        let size = 2 * Self.keys * MemoryLayout<Float>.size
        guard data.count % size == 0 else { return nil }
        let half = data.count / 2
        func floats(_ part: Data) -> [Float] {
            part.withUnsafeBytes { bytes in
                (0..<bytes.count / 4).map { Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 4 * $0, as: UInt32.self))) }
            }
        }
        self.init(frames: data.count / size, sounds: floats(data.prefix(half)), begins: floats(data.dropFirst(half)))
    }

    /// When a frame begins, in seconds. The model listens to windows that
    /// overlap; 142 frames of each are kept, and the next one begins 36164
    /// samples later.
    static func time(_ frame: Int) -> Double {
        let (window, rest) = frame.quotientAndRemainder(dividingBy: 142)
        return Double(window * 36164 + rest * 256) / 22050
    }
}

/// A note in a recording; times in seconds from the beginning of the file.
public struct HeardNote: Equatable, Sendable {
    public var start, end: Double
    public var pitch: Int
    /// 0 to 1.
    public var strength: Double

    public init(start: Double, end: Double, pitch: Int, strength: Double) {
        (self.start, self.end, self.pitch, self.strength) = (start, end, pitch, strength)
    }
}

extension PitchActivity {
    /// The notes, by their beginnings. A higher sensitivity, from 0 to 1,
    /// finds quieter ones, and more that are not there.
    public func notes(sensitivity: Double = 0.5) -> [HeardNote] {
        let change = min(max(0, sensitivity), 1) - 0.5
        return notes(beginning: Float(0.5 - 0.6 * change), sounding: Float(0.3 - 0.4 * change))
            .map { HeardNote(start: Self.time($0.start), end: Self.time($0.end), pitch: $0.key + Self.lowestPitch, strength: Double($0.strength)) }
            .sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
    }

    struct Found: Equatable {
        var start, end, key: Int
        var strength: Float
    }

    private static let shortest = 11
    /// How many quiet frames end a note.
    private static let patience = 11

    func notes(beginning threshold: Float, sounding: Float) -> [Found] {
        let keys = Self.keys
        guard frames > 2 else { return [] }
        let begins = strongerBeginnings()
        var left = sounds
        var found: [Found] = []

        func strength(_ key: Int, _ range: Range<Int>) -> Float {
            Float(range.reduce(0.0) { $0 + Double(sounds[$1 * keys + key]) } / Double(range.count))
        }
        func clear(_ frame: Int, _ key: Int) {
            for near in max(0, key - 1)...min(keys - 1, key + 1) { left[frame * keys + near] = 0 }
        }

        // Backwards in time from each peak of the beginnings, so that a note
        // ends where the next one of its key begins.
        for frame in (1..<frames - 1).reversed() {
            for key in (0..<keys).reversed() {
                let value = begins[frame * keys + key]
                guard value >= threshold, value > begins[(frame - 1) * keys + key], value > begins[(frame + 1) * keys + key] else { continue }
                var end = frame + 1, quiet = 0
                while end < frames - 1, quiet < Self.patience {
                    quiet = left[end * keys + key] < sounding ? quiet + 1 : 0
                    end += 1
                }
                end -= quiet
                guard end - frame > Self.shortest else { continue }
                for index in frame..<end { clear(index, key) }
                found.append(Found(start: frame, end: end, key: key, strength: strength(key, frame..<end)))
            }
        }

        // What still sounds are notes whose beginning was not heard: from the
        // loudest moment in both directions.
        let candidates = left.indices.filter { left[$0] > sounding }.sorted { (left[$0], $1) > (left[$1], $0) }
        for candidate in candidates where left[candidate] > sounding {
            let (middle, key) = candidate.quotientAndRemainder(dividingBy: keys)
            left[candidate] = 0
            var index = middle + 1, quiet = 0
            while index < frames - 1, quiet < Self.patience {
                quiet = left[index * keys + key] < sounding ? quiet + 1 : 0
                clear(index, key)
                index += 1
            }
            let end = index - 1 - quiet
            (index, quiet) = (middle - 1, 0)
            while index > 0, quiet < Self.patience {
                quiet = left[index * keys + key] < sounding ? quiet + 1 : 0
                clear(index, key)
                index -= 1
            }
            let start = index + 1 + quiet
            if end - start > Self.shortest { found.append(Found(start: start, end: end, key: key, strength: strength(key, start..<end))) }
        }
        return found
    }

    /// The beginnings that the model hears, and where a note suddenly gets
    /// louder.
    private func strongerBeginnings() -> [Float] {
        let keys = Self.keys
        var rise = [Float](repeating: 0, count: sounds.count)
        for index in 2 * keys..<max(2 * keys, sounds.count) {
            rise[index] = max(0, min(sounds[index] - sounds[index - keys], sounds[index] - sounds[index - 2 * keys]))
        }
        guard let highest = rise.max(), highest > 0, let loudest = begins.max() else { return begins }
        return zip(begins, rise).map { max($0, loudest * $1 / highest) }
    }
}

extension Project {
    /// Adds a track below another one that plays the notes heard in its
    /// clips. `notes` are those of each file. Returns the new track, or nil if
    /// there is not a single note.
    public mutating func addTrack(name: String, instrument: Effect, below track: UUID, notes: [UUID: [HeardNote]]) -> UUID? {
        guard let row = tracks.firstIndex(where: { $0.id == track }) else { return nil }
        let map = tempoMap
        let clips = tracks[row].clips.compactMap { clip -> Clip? in
            guard let heard = clip.file.flatMap({ notes[$0] }) else { return nil }
            let inside = heard.compactMap { note -> Note? in
                // One that begins a hair before the cut still belongs to it.
                let start = note.start / clip.speed - clip.offset, end = min(note.end / clip.speed - clip.offset, clip.length)
                guard start > -0.05, end - max(0, start) > 0.03 else { return nil }
                return Note(start: quarters(max(0, start), after: clip.start, map), length: quarters(end - max(0, start), after: clip.start + max(0, start), map),
                            pitch: min(max(0, note.pitch + Int(clip.pitch.rounded())), 127),
                            velocity: Int((note.strength * 127).rounded()))
            }
            guard !inside.isEmpty else { return nil }
            var new = Clip(notes: inside, start: clip.start, length: clip.length)
            new.mute = clip.mute
            return new
        }
        guard !clips.isEmpty else { return nil }
        var new = Track(name: name)
        new.instrument = instrument
        new.clips = clips
        tracks.insert(new, at: row + 1)
        return new.id
    }
}
