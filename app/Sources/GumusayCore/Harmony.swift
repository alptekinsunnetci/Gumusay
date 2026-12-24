// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A second voice that is made from the one that was sung.
public enum HarmonyVoice: String, CaseIterable, Sendable {
    case thirdAbove, fifthAbove, thirdBelow, sixthBelow, double

    /// In steps of the scale, and how many semitones it may be instead.
    private var interval: (steps: Int, range: ClosedRange<Int>) {
        switch self {
        case .thirdAbove: (2, 3...5)
        case .fifthAbove: (4, 5...9)
        case .thirdBelow: (-2, -5 ... -3)
        case .sixthBelow: (-5, -9 ... -7)
        case .double: (0, 0...0)
        }
    }

    /// The note to sing with a note of the melody. Without a chord it is as
    /// many steps of the scale away. If the melody has a note of the chord,
    /// this voice gets one as well.
    public func note(with melody: Int, in key: Key, chord: Chord? = nil) -> Int {
        guard self != .double else { return melody }
        func wrapped(_ note: Int) -> Int { (note % 12 + 12) % 12 }
        let tones = Set(chord.map { chord in chord.kind.notes.map { wrapped(chord.root + $0) } } ?? [])
        var scale = (key.minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11]).map { wrapped(key.note + $0) }
        // The fifth chord of a minor key mostly has the seventh that leads to
        // its first note.
        let leading = wrapped(key.note - 1)
        if key.minor, tones.contains(leading) || wrapped(melody) == leading { scale[6] = leading }

        // As many steps up or down, also from a note between two of the scale.
        let step = interval.steps.signum()
        var note = melody
        if !scale.contains(wrapped(melody)) {
            // The next note of the scale on the other side is where to begin.
            repeat { note -= step } while !scale.contains(wrapped(note))
        }
        for _ in 0..<abs(interval.steps) {
            repeat { note += step } while !scale.contains(wrapped(note))
        }
        /// The nearest of these notes that is not too far from the melody.
        func nearest(_ notes: some Collection<Int>, to wanted: Int) -> Int? {
            interval.range.map { melody + $0 }.filter { notes.contains(wrapped($0)) }.min { abs($0 - wanted) < abs($1 - wanted) }
        }
        let plain = nearest(scale, to: note) ?? note
        return tones.contains(wrapped(melody)) ? nearest(tones, to: plain) ?? plain : plain
    }

    /// The melody with every note where this voice has it. `chord` says what
    /// is played at a place of the pitch.
    public func part(of melody: PitchCorrection, in key: Key, chord: (Int) -> Chord?) -> PitchCorrection {
        var part = melody
        for index in part.notes.indices {
            let note = part.notes[index]
            part.notes[index].chosen = self.note(with: melody.target(of: note), in: key, chord: chord((note.span.lowerBound + note.span.upperBound) / 2))
        }
        return part
    }
}

extension PitchCorrection {
    /// The key that the notes are in, by how long each is sung.
    public var likelyKey: Key? {
        var lengths = [Double](repeating: 0, count: 12)
        for note in notes { lengths[((target(of: note)) % 12 + 12) % 12] += Double(note.span.count) }
        guard lengths.contains(where: { $0 > 0 }) else { return nil }
        return Key.likely(for: lengths)
    }
}

extension VoiceShifter {
    /// Another voice. No one sings the same twice: it wanders a little around
    /// its notes and comes a moment later. Its breaths and its s are quieter,
    /// so that they are not heard several times.
    static func voice(_ channels: [[Float]], rate: Double, _ part: PitchCorrection, number: Int, progress: (Double) throws -> Void = { _ in }) throws -> [[Float]] {
        guard let count = channels.first?.count, count > 0 else { return channels }
        let start = 1.3 * Double(number + 1), shifts = part.shifts.enumerated().map { place, shift -> Double in
            let time = Double(place) * SungPitch.step
            return shift + 0.06 * sin(2 * .pi * (0.7 * time + start)) + 0.05 * sin(2 * .pi * (1.9 * time + 2.6 * start))
        }
        var voice = try shifted(channels, rate: rate, pitch: part.pitch, shifts: shifts, progress: progress)

        // How loud each place is, without steps.
        let sings = part.pitch.keys.map { $0 == nil ? 0.35 : 1 }, soft = 3
        let levels = sings.indices.map { place -> Double in
            let around = max(0, place - soft)...min(sings.count - 1, place + soft)
            return around.reduce(0) { $0 + sings[$1] } / Double(around.count)
        }
        let step = SungPitch.step * rate, late = min(count, Int((0.012 + 0.007 * Double(number % 3)) * rate))
        for channel in voice.indices {
            for index in 0..<count where !levels.isEmpty {
                let place = Double(index) / step, low = min(levels.count - 1, Int(place)), high = min(levels.count - 1, low + 1)
                voice[channel][index] *= Float(levels[low] + (levels[high] - levels[low]) * min(1, place - Double(low)))
            }
            voice[channel] = [Float](repeating: 0, count: late) + voice[channel].dropLast(late)
        }
        return voice
    }
}

extension Project {
    /// Puts second voices on tracks of their own below the first one. They
    /// have the same clips with other files, quieter and to both sides, and
    /// go through the same effects. `files` are those of each clip, `effects`
    /// those of the track with the settings they have now.
    public mutating func addVoices(_ voices: [(name: String, files: [UUID: (file: AudioFile, start: Double)])], below track: UUID, effects: [Effect]? = nil) -> [UUID] {
        guard let row = tracks.firstIndex(where: { $0.id == track }) else { return [] }
        let lead = tracks[row]
        let new = voices.enumerated().map { index, voice in
            var track = Track(name: voice.name)
            track.volume = max(lead.volume - 8, Project.silence)
            track.pan = min(max(-1, lead.pan + [-0.45, 0.45, -0.8, 0.8, 0][index % 5]), 1)
            track.sends = lead.sends
            track.effects = (effects ?? lead.effects).map { effect in
                var copy = Effect(plugin: effect.plugin, name: effect.name)
                (copy.state, copy.sample, copy.key, copy.on) = (effect.state, effect.sample, effect.key, effect.on)
                return copy
            }
            track.clips = lead.clips.compactMap { clip in
                guard let (file, start) = voice.files[clip.id] else { return nil }
                addFile(file)
                var copy = clip.copy(of: file.id)
                (copy.takes, copy.take) = ([], 0)
                copy.offset = clip.offset - start / clip.speed
                return copy
            }
            return track
        }
        tracks.insert(contentsOf: new, at: row + 1)
        return new.map(\.id)
    }
}
