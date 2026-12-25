// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Recording over a part of a track, from one place to another, while what is
/// before and behind it stays.
extension Project {
    /// The project as it is heard meanwhile: the tracks are silent in the
    /// part, and nothing goes round.
    public func open(_ part: Range<Double>, on wanted: Set<UUID>) -> Project {
        var project = self
        project.loop?.on = false
        for row in project.tracks.indices where wanted.contains(tracks[row].id) {
            project.clear(part, on: row)
            // Without a click where they stop and go on.
            for index in project.tracks[row].clips.indices where !project.tracks[row].clips[index].hasNotes {
                if project.tracks[row].clips[index].end == part.lowerBound { project.tracks[row].clips[index].fadeOut = 0.005 }
                if project.tracks[row].clips[index].start == part.upperBound { project.tracks[row].clips[index].fadeIn = 0.005 }
                project.tracks[row].clips[index].fitFades()
            }
        }
        return project
    }

    /// Where to begin so that one can play along for some bars.
    public func leadIn(to time: Double, bars: Int) -> Double {
        guard bars > 0 else { return max(0, time) }
        let map = tempoMap
        return map.start(ofBar: max(0, map.bar(at: time + 0.001) - bars))
    }

    /// Puts what was recorded into the part, and nothing beside it. A clip
    /// that was there goes on around it, and what it played is the first take
    /// of the new one. A recording that ended early fills only what it has.
    /// Returns the clip; nil if the recording ended before the part began.
    public mutating func punch(_ recorded: Recorded, on track: UUID, into part: Range<Double>) -> UUID? {
        let start = max(part.lowerBound, recorded.start), end = min(part.upperBound, recorded.start + recorded.length)
        guard end - start >= Loop.shortest, let row = tracks.firstIndex(where: { $0.id == track }) else { return nil }
        // It ends a few milliseconds late or early, depending on the device.
        let filled = start..<(part.upperBound - end < 0.05 ? part.upperBound : end)
        if let old = tracks[row].clips.first(where: { $0.start <= filled.lowerBound + 0.01 && $0.end >= filled.upperBound - 0.01 }), !old.isStretched {
            splitClips([old.id], at: filled.lowerBound)
            splitClips(Set(tracks[row].clips.filter { $0.start < filled.upperBound }.map(\.id)), at: filled.upperBound)
        }
        return addTakes([Recorded(recorded, until: end)], on: track, loop: filled, once: true)
    }
}
