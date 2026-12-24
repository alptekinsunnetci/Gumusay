// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// From one clip to the next with the arrow keys.
public enum ClipStep: CaseIterable, Sendable { case earlier, later, above, below }

extension Project {
    /// The clip that comes next to the chosen ones: before or after them on the
    /// same track, or at the same time on another one. Tracks in closed folders
    /// are left out. If nothing is chosen, it is the clip at `time`, or the
    /// next one. Nil if there is none.
    public func clip(_ step: ClipStep, from chosen: Set<UUID>, at time: Double) -> UUID? {
        let rows = tracks.filter { !$0.clips.isEmpty && !(folder(ofTrack: $0.id)?.isClosed ?? false) }.map { $0.clips.sorted { $0.start < $1.start } }
        let own = rows.indices.flatMap { row in rows[row].indices.filter { chosen.contains(rows[row][$0].id) }.map { (row: row, place: $0) } }
        guard let first = own.first, let last = own.last else {
            // The nearest one that is still to be heard, or else the last.
            let all = rows.flatMap(\.self)
            return (all.filter { $0.end > time }.min { max(time, $0.start) < max(time, $1.start) } ?? all.max { $0.end < $1.end })?.id
        }
        switch step {
        case .earlier: return first.place > 0 ? rows[first.row][first.place - 1].id : nil
        case .later: return last.place + 1 < rows[last.row].count ? rows[last.row][last.place + 1].id : nil
        case .above, .below:
            let from = step == .above ? first : last, row = from.row + (step == .above ? -1 : 1), start = rows[from.row][from.place].start
            guard rows.indices.contains(row) else { return nil }
            func distance(_ clip: Clip) -> Double { max(0, clip.start - start, start - clip.end) }
            // Of those that touch, the one that plays there and not the one that ends.
            return rows[row].min { (distance($0), -$0.start) < (distance($1), -$1.start) }?.id
        }
    }
}
