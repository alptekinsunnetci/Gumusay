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
    /// more thaw, since they would sound different.
    public mutating func thawChanged(since old: Project) {
        let before = Dictionary(old.tracks.map { ($0.id, $0) }) { first, _ in first }
        let isTuned = intonation == old.intonation && tempo == old.tempo && tempoChanges == old.tempoChanges
        for row in tracks.indices where tracks[row].frozen != nil {
            guard let track = before[tracks[row].id], track.frozen == tracks[row].frozen else { continue }
            let same = track.clips == tracks[row].clips && track.chain == tracks[row].chain
                && track.effectAutomation == tracks[row].effectAutomation && (isTuned || track.instrument == nil)
            if !same { tracks[row].frozen = nil }
        }
    }
}

private extension Project.Track {
    var effectAutomation: [Automation] { automation.filter { if case .effect = $0.target { true } else { false } } }
}
