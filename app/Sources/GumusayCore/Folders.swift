// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Folders keep the tracks together that belong together, such as the stems of
/// a song. They change nothing about the sound.
extension Project {
    public struct Folder: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        /// Only its own row is shown.
        public var isClosed = false

        public init(id: UUID = UUID(), name: String) { (self.id, self.name) = (id, name) }
    }

    public func folder(_ id: UUID) -> Folder? { folders.first { $0.id == id } }
    public func folder(ofTrack id: UUID) -> Folder? { tracks.first { $0.id == id }?.folder.flatMap { self.folder($0) } }

    /// The tracks in it, which are always next to each other.
    public func tracks(in folder: UUID) -> Range<Int> {
        guard let first = tracks.firstIndex(where: { $0.folder == folder }) else { return 0..<0 }
        return first..<(tracks[first...].firstIndex { $0.folder != folder } ?? tracks.count)
    }

    /// Puts new tracks below another one, into its folder too.
    mutating func insert(_ new: [Track], below row: Int) {
        var new = new
        for index in new.indices { new[index].folder = tracks[row].folder }
        tracks.insert(contentsOf: new, at: row + 1)
    }

    /// Puts tracks into a new folder, where the first of them is. Returns it.
    @discardableResult
    public mutating func addFolder(named name: String, of wanted: Set<UUID>) -> UUID? {
        guard tracks.contains(where: { wanted.contains($0.id) }) else { return nil }
        let folder = Folder(name: name)
        // Not within the one that the first is in now: there is only one level.
        let first = tracks.firstIndex { wanted.contains($0.id) } ?? 0
        let place = tracks[first].folder.map { tracks(in: $0).lowerBound } ?? first
        var moved = tracks.filter { wanted.contains($0.id) }
        for index in moved.indices { moved[index].folder = folder.id }
        tracks.removeAll { wanted.contains($0.id) }
        tracks.insert(contentsOf: moved, at: place)
        folders.append(folder)
        tidyFolders()
        return folder.id
    }

    /// Puts a track at the end of a folder, or with nil behind the one it is in.
    public mutating func put(track id: UUID, into folder: UUID?) {
        guard let index = tracks.firstIndex(where: { $0.id == id }), tracks[index].folder != folder, folder == nil || self.folder(folder!) != nil else { return }
        let old = tracks[index].folder
        var track = tracks.remove(at: index)
        track.folder = folder
        let block = (folder ?? old).map { tracks(in: $0) } ?? index..<index
        tracks.insert(track, at: block.isEmpty ? index : block.upperBound)
        tidyFolders()
    }

    /// Which folders are closed is only how the window looks: going back to an
    /// older state does not change it.
    public mutating func close(as other: Project) {
        for index in folders.indices { folders[index].isClosed = other.folder(folders[index].id)?.isClosed ?? folders[index].isClosed }
    }

    /// The tracks stay.
    public mutating func removeFolder(_ id: UUID) {
        for index in tracks.indices where tracks[index].folder == id { tracks[index].folder = nil }
        folders.removeAll { $0.id == id }
    }

    public mutating func update(folder id: UUID, _ change: (inout Folder) -> Void) {
        if let index = folders.firstIndex(where: { $0.id == id }) { change(&folders[index]) }
    }

    /// All of them, or none if all are.
    public mutating func toggleMute(ofFolder id: UUID) {
        let block = tracks(in: id), all = tracks[block].allSatisfy(\.mute)
        for index in block { tracks[index].mute = !all }
    }

    public mutating func toggleSolo(ofFolder id: UUID) {
        let block = tracks(in: id), all = tracks[block].allSatisfy(\.solo)
        for index in block { tracks[index].solo = !all }
    }

    /// After a change: the tracks of a folder come together where the first of
    /// them is, and a folder without tracks goes.
    public mutating func tidyFolders() {
        guard !folders.isEmpty || tracks.contains(where: { $0.folder != nil }) else { return }
        let known = Set(folders.map(\.id))
        for index in tracks.indices where tracks[index].folder.map({ !known.contains($0) }) ?? false { tracks[index].folder = nil }
        let inside = Dictionary(grouping: tracks.filter { $0.folder != nil }) { $0.folder! }
        var done: Set<UUID> = [], sorted: [Track] = []
        for track in tracks {
            guard let folder = track.folder else {
                sorted.append(track)
                continue
            }
            if done.insert(folder).inserted { sorted += inside[folder] ?? [] }
        }
        if sorted.map(\.id) != tracks.map(\.id) { tracks = sorted }
        if done.count != folders.count { folders.removeAll { !done.contains($0.id) } }
    }

    /// Moves a row between two others: a track, also into or out of a folder,
    /// or a folder with all that is in it. `gap` 0 is above the first row.
    public mutating func moveRow(_ from: Int, to gap: Int) {
        let rows = TrackRows(self).rows
        guard rows.indices.contains(from), (0...rows.count).contains(gap), gap != from, gap != from + 1 else { return }
        let before = gap > 0 ? rows[gap - 1] : nil, after = gap < rows.count ? rows[gap] : nil
        func folder(_ row: TrackRows.Row?) -> UUID? {
            switch row {
            case .track(let index): tracks[index].folder
            case .folder(let id, _): self.folder(id)?.isClosed == false ? id : nil
            case nil: nil
            }
        }
        var place = switch after {
        case .track(let index): index
        case .folder(let id, _): tracks(in: id).lowerBound
        case nil: tracks.count
        }
        // Between a folder and its tracks, or between two of them.
        let around: UUID? = if case .track(let index)? = after, let id = tracks[index].folder, folder(before) == id { id } else { nil }
        switch rows[from] {
        case .track(let index):
            var track = tracks[index]
            // Behind the last one of its own folder it is still in there.
            track.folder = around ?? (track.folder != nil && folder(before) == track.folder ? track.folder : nil)
            tracks.remove(at: index)
            tracks.insert(track, at: place > index ? place - 1 : place)
        case .folder(let id, _):
            if around == id { return }
            if let around { place = tracks(in: around).upperBound }
            let block = tracks(in: id), moved = Array(tracks[block])
            tracks.removeSubrange(block)
            tracks.insert(contentsOf: moved, at: place >= block.upperBound ? place - block.count : place)
        }
        tidyFolders()
    }
}

/// The rows of the window, one below the other: the tracks, and the folders
/// above theirs. The tracks of a closed folder have none.
public struct TrackRows: Equatable, Sendable {
    public enum Row: Equatable, Sendable {
        case track(Int)
        case folder(UUID, tracks: Range<Int>)
    }

    public private(set) var rows: [Row] = []
    /// Where each begins; one more for the end.
    public private(set) var tops: [Double] = [0]
    /// By the tracks: their row, or that of their closed folder.
    private var places: [Int] = []
    public var height: Double { tops[rows.count] }

    public init(_ project: Project, track: Double = 96, folder: Double = 32) {
        var index = 0
        func add(_ row: Row, _ height: Double, to rows: inout Self) {
            rows.rows.append(row)
            rows.tops.append(rows.tops.last! + height)
        }
        while index < project.tracks.count {
            if let id = project.tracks[index].folder, let own = project.folder(id) {
                let block = project.tracks(in: id)
                // Never so in a tidy project.
                guard block.lowerBound == index else {
                    add(.track(index), track, to: &self)
                    places.append(rows.count - 1)
                    index += 1
                    continue
                }
                add(.folder(id, tracks: block), folder, to: &self)
                for inside in block {
                    if !own.isClosed { add(.track(inside), track, to: &self) }
                    places.append(rows.count - 1)
                }
                index = block.upperBound
            } else {
                add(.track(index), track, to: &self)
                places.append(rows.count - 1)
                index += 1
            }
        }
    }

    public func height(of row: Int) -> Double { tops[row + 1] - tops[row] }
    /// Where a track begins, or the closed folder that it is in.
    public func top(ofTrack index: Int) -> Double { places.indices.contains(index) ? tops[places[index]] : 0 }
    public func isShown(track index: Int) -> Bool { places.indices.contains(index) && rows[places[index]] == .track(index) }

    /// How many tracks lower something is that was dragged down this far.
    public func tracks(from index: Int, by distance: Double) -> Int {
        guard isShown(track: index) else { return 0 }
        let wanted = top(ofTrack: index) + distance
        let shown = places.indices.filter { isShown(track: $0) }
        return (shown.min { abs(top(ofTrack: $0) - wanted) < abs(top(ofTrack: $1) - wanted) } ?? index) - index
    }

    /// Between which rows a row goes that was dragged down this far.
    public func gap(for row: Int, by distance: Double) -> Int {
        let middle = tops[row] + distance + height(of: row) / 2
        let gap = tops.indices.min { abs(tops[$0] - middle) < abs(tops[$1] - middle) } ?? row
        // The nearest line is one of its own as long as it is about there.
        return abs(distance) < height(of: row) / 2 ? row : gap
    }
}
