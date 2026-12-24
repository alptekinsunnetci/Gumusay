// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Clips on the clipboard. They carry everything along that another project
/// needs to play them.
public struct ClipCopy: Codable, Equatable, Sendable {
    struct Row: Codable, Equatable, Sendable {
        let track: UUID
        /// How many tracks below the first one.
        let place: Int
        let name: String
        let instrument: Project.Effect?
        let clips: [Project.Clip]
    }

    let rows: [Row]
    let files: [Project.AudioFile]
    let tempo: Tempo
}

extension Project {
    /// nil if there are no such clips.
    public func copy(of ids: Set<UUID>) -> ClipCopy? {
        let chosen = tracks.indices.filter { row in tracks[row].clips.contains { ids.contains($0.id) } }
        guard let top = chosen.first else { return nil }
        let rows = chosen.map { row in
            ClipCopy.Row(track: tracks[row].id, place: row - top, name: tracks[row].name, instrument: tracks[row].instrument,
                         clips: tracks[row].clips.filter { ids.contains($0.id) })
        }
        let used = Set(rows.flatMap(\.clips).compactMap(\.file))
        return ClipCopy(rows: rows, files: files.filter { used.contains($0.id) }, tempo: tempo)
    }

    /// Puts clips where the first of them is to begin: on the tracks from
    /// `track` on, or else where they come from. Where there is no track of
    /// their kind they get a new one. Returns the new clips.
    public mutating func paste(_ copy: ClipCopy, at time: Double, onto track: UUID? = nil) -> Set<UUID> {
        guard let begin = copy.rows.flatMap(\.clips).map(\.start).min() else { return [] }
        for file in copy.files { addFile(file) }
        let top = track.flatMap { id in tracks.firstIndex { $0.id == id } }
        let ratio = copy.tempo.bpm / tempo.bpm
        var new: Set<UUID> = []
        for row in copy.rows {
            var target = top.map { $0 + row.place } ?? tracks.firstIndex { $0.id == row.track }
            if let index = target, !tracks.indices.contains(index) || (tracks[index].instrument == nil) != (row.instrument == nil) { target = nil }
            if target == nil {
                var track = Track(name: row.name)
                if let instrument = row.instrument {
                    track.instrument = Effect(plugin: instrument.plugin, name: instrument.name)
                    track.instrument?.state = instrument.state
                }
                tracks.append(track)
            }
            for original in row.clips {
                var clip = original.copy()
                clip.start = time + original.start - begin
                // What is in beats stays in beats.
                if clip.hasNotes {
                    (clip.start, clip.offset, clip.length) = (time + (original.start - begin) * ratio, clip.offset * ratio, clip.length * ratio)
                } else if let own = clip.tempo {
                    clip.start = time + (original.start - begin) * ratio
                    clip.change(speed: speed(following: own))
                }
                place(clip, on: target ?? tracks.count - 1)
                new.insert(clip.id)
            }
        }
        return new
    }

    /// The tracks that are heard, for files of each of them.
    public var heardTracks: [Track] {
        let solo = tracks.contains(where: \.solo) || buses.contains(where: \.solo)
        return tracks.filter { !$0.clips.isEmpty && !$0.mute && (!solo || $0.solo) }
    }

    /// Only one track, as it is in the mix: with its effects, its fader and
    /// what it sends to the buses. Not through the master, so that the files
    /// of all tracks together are the song before the master.
    public func alone(_ track: UUID) -> Project {
        var project = self
        for row in project.tracks.indices {
            project.tracks[row].solo = false
            if project.tracks[row].id != track { project.tracks[row].mute = true }
        }
        for bus in project.buses { project.update(track: bus.id) { $0.solo = false } }
        project.update(track: Self.masterID) { $0.open() }
        return project
    }
}

extension Project.Track {
    /// Lets everything through as it comes. No effect is removed, so that no
    /// plug-in has to be loaded again.
    mutating func open() {
        (volume, pan, mute, solo) = (0, 0, false, false)
        sends = []
        removeAllAutomation()
        for index in effects.indices { effects[index].on = false }
    }

    /// For a file: "01 Drums".
    public func fileName(number: Int) -> String {
        let plain = name.map { "/:\\".contains($0) || $0.isNewline ? "-" : String($0) }.joined()
        return String(format: "%02d ", number) + plain.prefix(80)
    }
}

extension NoteEditing {
    /// Adds copies of notes, of which the first begins at a time. Returns all
    /// notes and the ids of the new ones.
    public static func pasted(_ notes: [Note], _ copied: [Note], at time: Double) -> (notes: [Note], new: Set<UUID>) {
        guard let begin = copied.map(\.start).min() else { return (notes, []) }
        let new = copied.map { Note(start: $0.start - begin + time, length: $0.length, pitch: $0.pitch, velocity: $0.velocity) }
        return (notes + new, Set(new.map(\.id)))
    }
}
