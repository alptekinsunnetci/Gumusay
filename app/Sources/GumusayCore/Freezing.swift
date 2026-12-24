// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Frozen tracks: the engine plays a recording of what the instrument and the
/// effects make of the clips, and neither has to run. The project keeps all of
/// them, so that a track can thaw at any time.
extension Project {
    /// The file begins with the song and has the track as loud as it comes to
    /// its fader (`soundOnly`).
    public mutating func freeze(_ track: UUID, into file: AudioFile) {
        guard file.length >= Self.shortestClip else { return }
        addFile(file)
        update(track: track) { $0.frozen = file.id }
    }

    public mutating func thaw(_ track: UUID) { update(track: track) { $0.frozen = nil } }

    /// What the engine gets.
    public var withFrozen: Project {
        var project = self
        for row in project.tracks.indices {
            guard let id = tracks[row].frozen, let file = file(id) else { continue }
            // The same clip each time, so that the engine sees nothing new.
            project.tracks[row].clips = [Clip(id: tracks[row].id, file: id, start: 0, length: file.length)]
            for effect in tracks[row].chain { project.tracks[row].removeAutomation(of: effect.id) }
            (project.tracks[row].instrument, project.tracks[row].effects) = (nil, [])
        }
        return project
    }

    /// Frozen tracks whose notes, clips or effects are not those of before any
    /// more thaw, since they would sound different. So do those that make room
    /// for a track that changed.
    public mutating func thawChanged(since old: Project) {
        guard tracks.contains(where: { $0.frozen != nil }) else { return }
        let before = Dictionary(old.tracks.map { ($0.id, $0) }) { first, _ in first }, now = Dictionary(tracks.map { ($0.id, $0) }) { first, _ in first }
        let isTimed = tempo == old.tempo && tempoChanges == old.tempoChanges, isTuned = intonation == old.intonation
        /// Up to its fader, or behind it for those that follow it.
        func isSame(_ id: UUID, withFader: Bool, _ seen: Set<UUID>) -> Bool {
            guard let a = before[id], let b = now[id] else { return before[id] == nil && now[id] == nil }
            guard a.clips == b.clips, a.chain == b.chain, a.effectAutomation == b.effectAutomation else { return false }
            // Echoes and tremolos can go with the tempo, as notes do.
            guard isTimed || b.chain.isEmpty, isTuned || b.instrument == nil else { return false }
            if withFader, a.volume != b.volume || a.pan != b.pan || a.automation != b.automation { return false }
            return Set(b.effects.compactMap(\.key)).subtracting(seen).allSatisfy { isSame($0, withFader: true, seen.union([$0])) }
        }
        for row in tracks.indices where tracks[row].frozen != nil {
            guard before[tracks[row].id]?.frozen == tracks[row].frozen else { continue }
            if !isSame(tracks[row].id, withFader: false, [tracks[row].id]) { tracks[row].frozen = nil }
        }
    }
}

private extension Project.Track {
    var effectAutomation: [Automation] { automation.filter { if case .effect = $0.target { true } else { false } } }
}
