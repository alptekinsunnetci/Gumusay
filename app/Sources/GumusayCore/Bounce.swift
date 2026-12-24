// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A track with its instrument and its effects as one recording.
extension Project {
    /// What has to be mixed for it: only this track, even if it is muted, as
    /// loud as it comes to its fader.
    public func soundOnly(of track: UUID) -> Project {
        var project = self
        project.update(track: track) { $0.mute = false }
        return project.beforeFader(track)
    }

    /// Puts that recording on a track of its own below, with the same fader,
    /// pan and sends, and mutes the first one, so that the song sounds as
    /// before. The file begins with the song; its last sound is at `end`.
    /// Returns the new clip.
    public mutating func bounce(_ track: UUID, into file: AudioFile, end: Double, name: String) -> UUID? {
        guard let row = tracks.firstIndex(where: { $0.id == track }),
              let begin = tracks[row].clips.filter({ !$0.mute }).map(\.start).min() else { return nil }
        let old = tracks[row]
        // A little more, so that the last sound is not cut off.
        let length = min(file.length, end + 0.05) - begin
        guard length > 0 else { return nil }
        addFile(file)
        let clip = Clip(file: file.id, start: begin, offset: begin, length: length)
        var new = Track(name: name, clips: [clip])
        (new.volume, new.pan, new.mute, new.solo, new.sends) = (old.volume, old.pan, old.mute, old.solo, old.sends)
        for target in [Automation.Target.volume, .pan] { if let line = old.automation(of: target) { new.set(line) } }
        (tracks[row].mute, tracks[row].solo) = (true, false)
        tracks.insert(new, at: row + 1)
        return clip.id
    }
}
