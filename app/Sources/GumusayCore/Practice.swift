// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How fast a song is played to practise it. It sounds as high as before, and
/// the project does not change.
public enum PracticeSpeed {
    public static let all = [0.5, 0.6, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95, 1, 1.05, 1.1, 1.2]

    /// The next one that is slower or faster; the same at the end.
    public static func next(to speed: Double, faster: Bool) -> Double {
        (faster ? all.first { $0 > speed + 0.001 } : all.last { $0 < speed - 0.001 }) ?? speed
    }

    public static func nearest(to speed: Double) -> Double { all.min { abs($0 - speed) < abs($1 - speed) }! }
}

extension Project {
    /// The whole song in more or less time: at 0.5 everything is twice as far
    /// from the beginning. Audio clips have to be stretched for it.
    public func slowed(to speed: Double) -> Project {
        guard speed > 0, speed != 1 else { return self }
        let ratio = 1 / speed
        var song = self
        song.tempo = tempo.played(at: speed)
        for index in song.tempoChanges.indices { song.tempoChanges[index].tempo = song.tempoChanges[index].tempo.played(at: speed) }
        song.loop = loop.map { Loop(start: $0.start * ratio, end: $0.end * ratio, on: $0.on) }
        for row in song.tracks.indices {
            for index in song.tracks[row].clips.indices {
                var clip = song.tracks[row].clips[index]
                clip.start *= ratio
                if clip.hasNotes { (clip.offset, clip.length) = (clip.offset * ratio, clip.length * ratio) } else { clip.change(speed: clip.speed * speed) }
                (clip.fadeIn, clip.fadeOut) = (tracks[row].clips[index].fadeIn * ratio, tracks[row].clips[index].fadeOut * ratio)
                song.tracks[row].clips[index] = clip
            }
        }
        for strip in strips { song.update(track: strip.id) { $0.stretchAutomation(by: ratio) } }
        return song
    }
}
