// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Project.Track {
    /// Whether what it plays has no pitch that could be another: a drum kit, or
    /// a recording that is called one.
    public var isDrums: Bool { MixBalance.namedRole(of: self) == .drums }

    /// Whether another key is another drum on it.
    var playsDrumKeys: Bool { instrument.map { $0.isDrums || $0.sample?.pads != nil } ?? false }

    /// Whether everything on it can be so many semitones higher.
    func canMove(by semitones: Int) -> Bool {
        clips.allSatisfy { clip in
            guard clip.hasNotes else { return Stretch.pitches.contains(clip.pitch + Double(semitones)) }
            return ([clip.notes] + clip.takes.map(\.notes)).joined().allSatisfy { 0...127 ~= $0.pitch + semitones }
        }
    }
}

extension Project {
    /// What a song in another key changes: everything but the drums.
    public var pitchedTracks: [UUID] { tracks.filter { !$0.clips.isEmpty && !$0.isDrums }.map(\.id) }

    public func canTranspose(_ ids: [UUID], by semitones: Int) -> Bool {
        let moved = tracks.filter { ids.contains($0.id) && !$0.clips.isEmpty }
        return !moved.isEmpty && moved.allSatisfy { $0.canMove(by: semitones) }
    }

    /// Plays tracks higher or lower, as fast as before: recordings by
    /// stretching, notes on other keys. If nothing with a pitch stays behind,
    /// the key, the chords and the makam of the song go along.
    public mutating func transpose(_ ids: [UUID], by semitones: Int) {
        guard semitones != 0, canTranspose(ids, by: semitones) else { return }
        let isWhole = Set(pitchedTracks).isSubset(of: ids)
        for track in tracks where ids.contains(track.id) {
            updateClips(Set(track.clips.map(\.id))) { clip in
                func moved(_ notes: [Note]) -> [Note] { NoteEditing.changed(notes, Set(notes.map(\.id))) { $0.pitch += semitones } }
                guard clip.hasNotes else { return clip.pitch += Double(semitones) }
                clip.notes = moved(clip.notes)
                for take in clip.takes.indices { clip.takes[take].notes = moved(clip.takes[take].notes) }
            }
        }
        guard isWhole else { return }
        key = key?.transposed(by: semitones)
        for index in chords.indices { chords[index].chord = chords[index].chord?.transposed(by: semitones) }
        intonation = intonation?.transposed(by: semitones)
    }
}

extension Intonation {
    /// The same scale on another last note, with every note as far from the
    /// piano as before.
    public func transposed(by semitones: Int) -> Intonation {
        func moved(_ note: Int) -> Int { ((note + semitones) % 12 + 12) % 12 }
        return Intonation(self, tonic: moved(tonic), cents: (0..<12).map { cents[((($0 - semitones) % 12) + 12) % 12] }, notes: Set(notes.map(moved)))
    }
}
