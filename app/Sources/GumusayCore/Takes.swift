// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Project.Clip {
    /// One of several recordings of the same passage. A clip that is cut has
    /// all of them in each piece, so that every piece can play another one.
    public struct Take: Codable, Equatable, Sendable {
        /// nil if it has notes.
        let file: UUID?
        /// Those of the take that is heard are in the clip.
        var notes: [Note] = []
        var controls: [Control] = []
        /// Where the passage begins in the file, in its own seconds.
        var origin = 0.0

        init(file: UUID?, notes: [Note] = [], controls: [Control] = [], origin: Double = 0) {
            (self.file, self.notes, self.controls, self.origin) = (file, notes, controls, origin)
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            file = try values.decodeIfPresent(UUID.self, forKey: .file)
            notes = try values.decode([Note].self, forKey: .notes)
            controls = try values.decodeIfPresent([Control].self, forKey: .controls) ?? [] // new in version 0.45
            origin = try values.decode(Double.self, forKey: .origin)
        }
    }

    /// Lets another take be heard at the same place, with the same fades.
    mutating func choose(take index: Int) {
        guard takes.indices.contains(index), index != take else { return }
        (takes[take].notes, takes[take].controls) = (notes, controls) // with what was changed in them
        let new = takes[index]
        offset += (new.origin - takes[take].origin) / speed
        (file, notes, controls, take) = (new.file, new.notes, new.controls, index)
        (takes[index].notes, takes[index].controls) = ([], [])
        // The clip can begin before the passage, where this take has nothing.
        if !hasNotes, offset < 0 {
            (start, length, offset) = (start - offset, length + offset, 0)
            fitFades()
        }
    }
}

extension Project {
    /// Something that was recorded on a track.
    public struct Recorded: Sendable {
        public let file: AudioFile?
        public let notes: [Note]
        public let controls: [Control]
        public let start, length: Double

        public init(file: AudioFile, start: Double) { (self.file, notes, controls, self.start, length) = (file, [], [], start, file.length) }
        public init(notes: [Note], controls: [Control] = [], start: Double, length: Double) {
            (file, self.notes, self.controls, self.start, self.length) = (nil, notes, ControlEditing.sorted(controls), start, length)
        }

        /// The same without what came later.
        init(_ all: Recorded, until end: Double) {
            (file, notes, controls, start, length) = (all.file, all.notes, all.controls, all.start, min(all.length, end - all.start))
        }
    }

    /// Puts what was recorded in a loop on a track: one clip that has a take
    /// for each round, and plays the last whole one. If a clip of the same
    /// passage is there, its takes stay the first ones. If it was played `once`,
    /// what was recorded before the passage is no round. Returns the clip.
    public mutating func addTakes(_ recorded: [Recorded], on track: UUID, loop: Range<Double>, once: Bool = false) -> UUID? {
        guard let row = tracks.firstIndex(where: { $0.id == track }) else { return nil }
        let whole = loop.upperBound - loop.lowerBound
        var new: [(take: Clip.Take, length: Double)] = []
        let map = tempoMap
        for part in recorded {
            let before = loop.lowerBound - part.start
            let rounds = once ? [(origin: before, length: part.length - before)] : Self.rounds(from: part.start, length: part.length, loop: loop)
            for round in rounds {
                let isWhole = round.length >= whole - 0.05
                if let file = part.file {
                    // A little of a new round comes with every recording.
                    if round.length >= whole / 2 { new.append((Clip.Take(file: file.id, origin: round.origin), isWhole ? whole : round.length)) }
                } else {
                    let notes = part.notes.compactMap { note -> Note? in
                        let start = note.start * tempo.quarter - round.origin
                        guard start > -0.000_1, start < round.length - 0.000_1 else { return nil }
                        var note = note
                        let length = min(note.length * tempo.quarter, round.length - max(0, start))
                        note.start = quarters(max(0, start), after: loop.lowerBound, map)
                        note.length = quarters(length, after: loop.lowerBound + max(0, start), map)
                        return note
                    }
                    let controls = ControlEditing.cut(part.controls.map { Control($0.kind, at: $0.time * tempo.quarter - round.origin, $0.value) }, from: 0, to: round.length)
                        .map { Control($0.kind, at: quarters($0.time, after: loop.lowerBound, map), $0.value) }
                    if !notes.isEmpty { new.append((Clip.Take(file: nil, notes: notes, controls: controls), isWhole ? whole : round.length)) }
                }
            }
        }
        guard !new.isEmpty else {
            // Less than half a round.
            guard let part = recorded.first else { return nil }
            return part.file.map { addTake($0, on: track, start: part.start) } ?? addTake(part.notes, controls: part.controls, on: track, start: part.start, length: part.length)
        }

        let isNotes = tracks[row].instrument != nil
        // Stopped before the first round was over: what comes after it stays.
        var (loop, span) = (loop, whole)
        if isNotes, !new.contains(where: { $0.length == span }), let length = new.map(\.length).max(),
           !tracks[row].clips.contains(where: { abs($0.start - loop.lowerBound) < 0.01 && abs($0.length - span) < 0.05 }) {
            (loop, span) = (loop.lowerBound..<loop.lowerBound + length, length)
        }
        if isNotes { gather(loop, on: row) }
        let old = tracks[row].clips.first {
            abs($0.start - loop.lowerBound) < 0.01 && abs($0.length - span) < 0.05 && $0.hasNotes == isNotes && !$0.isStretched
        }
        var takes = old?.takes ?? []
        if let old, takes.isEmpty { takes = [Clip.Take(file: old.file, notes: old.notes, controls: old.controls, origin: old.offset)] }
        // It was heard until now, so its notes are in the clip.
        if let old, !old.takes.isEmpty {
            (takes[old.take].notes, takes[old.take].controls) = (old.notes, old.controls)
            // It can be a piece of a longer passage.
            let later = old.offset - takes[old.take].origin
            for index in takes.indices { takes[index].origin += later }
        }
        let chosen = new.lastIndex { $0.length == span } ?? new.count - 1
        let index = takes.count + chosen, take = new[chosen]
        takes += new.map(\.take)
        // Without another round the rest of the clip stays free.
        let length = takes.count > 1 ? span : take.length
        var clip = take.take.file.map { Clip(file: $0, start: loop.lowerBound, offset: take.take.origin, length: length) }
            ?? Clip(notes: take.take.notes, controls: take.take.controls, start: loop.lowerBound, length: length)
        if takes.count > 1 {
            (takes[index].notes, takes[index].controls) = ([], [])
            (clip.takes, clip.take) = (takes, index)
        }
        place(clip, on: row)
        return clip.id
    }

    /// Brings what a track plays in a passage into one clip of just that
    /// passage, so that it can be its first take and no note is lost.
    private mutating func gather(_ part: Range<Double>, on row: Int) {
        let inside = tracks[row].clips.filter { $0.start < part.upperBound - 0.01 && $0.end > part.lowerBound + 0.01 }
        func isWhole(_ clip: Clip) -> Bool { abs(clip.start - part.lowerBound) < 0.01 && abs(clip.end - part.upperBound) < 0.05 }
        guard !inside.isEmpty, !inside.contains(where: isWhole) else { return }
        if let clip = inside.first, inside.count == 1, clip.start < part.lowerBound + 0.01, clip.end > part.upperBound - 0.01 {
            guard !clip.isStretched else { return }
            splitClips([clip.id], at: part.lowerBound)
            splitClips(Set(tracks[row].clips.filter { $0.start < part.upperBound && $0.end > part.lowerBound + 0.01 }.map(\.id)), at: part.upperBound)
            return
        }
        let map = tempoMap, first = map.quarters(at: part.lowerBound), last = map.quarters(at: part.upperBound), hair = 1e-4
        var notes: [Note] = [], controls: [Control] = []
        for clip in inside where clip.hasNotes && !clip.mute {
            let origin = origin(of: clip)
            let begin = max(first, map.quarters(at: clip.start)), end = min(last, map.quarters(at: clip.end))
            for var note in clip.notes where origin + note.start > begin - hair && origin + note.start < end - hair {
                note.length = min(note.length, end - origin - note.start)
                note.start = max(0, note.start + origin - first)
                notes.append(note)
            }
            controls += ControlEditing.cut(clip.controls, from: begin - origin, to: end - origin).map { Control($0.kind, at: $0.time + begin - first, $0.value) }
        }
        guard !notes.isEmpty else { return }
        place(Clip(notes: notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }, controls: controls, start: part.lowerBound, length: part.upperBound - part.lowerBound), on: row)
    }

    /// The rounds of a recording that began in a loop: where in it they begin,
    /// and how long they are. What was before the first beginning of the loop
    /// is not one.
    static func rounds(from start: Double, length: Double, loop: Range<Double>) -> [(origin: Double, length: Double)] {
        let span = loop.upperBound - loop.lowerBound
        guard span >= Loop.shortest else { return [] }
        let late = (start - loop.lowerBound).truncatingRemainder(dividingBy: span)
        let first = abs(late) < 0.01 ? 0 : late > 0 ? span - late : -late
        return stride(from: first, to: length - 0.01, by: span).map { ($0, min(span, length - $0)) }
    }

    /// Whether a take plays anything where the clip is.
    public func sounds(take index: Int, in clip: Clip) -> Bool {
        guard clip.takes.indices.contains(index) else { return false }
        let take = clip.takes[index]
        guard let file = take.file else { return true }
        let offset = clip.offset + (take.origin - clip.takes[clip.take].origin) / clip.speed
        return offset + clip.length > Self.shortestClip && offset < (self.file(file)?.length ?? 0) / clip.speed - Self.shortestClip
    }

    public mutating func chooseTake(_ index: Int, clips ids: Set<UUID>) {
        let possible = Set(clips.filter { ids.contains($0.id) && sounds(take: index, in: $0) }.map(\.id))
        updateClips(possible) { $0.choose(take: index) }
    }

    /// The next take or the one before, in every one of the clips.
    public mutating func stepTake(_ step: Int, clips ids: Set<UUID>) {
        for clip in clips where ids.contains(clip.id) && !clip.takes.isEmpty {
            var index = clip.take + step
            while clip.takes.indices.contains(index), !sounds(take: index, in: clip) { index += step }
            chooseTake(index, clips: [clip.id])
        }
    }

    /// Which take each clip plays that has some.
    public var takesHeard: [UUID: Clip.Take] {
        Dictionary(clips.filter { $0.takes.indices.contains($0.take) }.map { ($0.id, $0.takes[$0.take]) }) { first, _ in first }
    }

    /// Lets a clip play a changed copy of its file, as one more take: what was
    /// there stays the one before. The copy begins `start` seconds into the
    /// file of `take`, which was heard when the copy was begun.
    public mutating func addTake(_ copy: AudioFile, to id: UUID, startingAt start: Double, of take: Clip.Take? = nil) {
        addFile(copy)
        updateClips([id]) { clip in
            guard let file = clip.file else { return }
            if clip.takes.isEmpty { (clip.takes, clip.take) = ([Clip.Take(file: file, origin: clip.offset * clip.speed)], 0) }
            clip.takes.append(Clip.Take(file: copy.id, origin: (clip.takes.first { $0 == take } ?? clip.takes[clip.take]).origin - start))
            clip.choose(take: clip.takes.count - 1)
        }
    }

    /// A clip that begins with a hit goes along when that hit gets earlier, as
    /// far as the track is free there.
    public mutating func openStart(of id: UUID, to time: Double) {
        guard let clip = clip(id), let row = trackIndex(ofClip: id), time < clip.start else { return }
        let free = tracks[row].clips.filter { $0.id != id && $0.start < clip.start }.map(\.end).max() ?? 0
        trimClip(id, .leading, to: min(clip.start, max(0, free, time)))
    }

    /// Forgets the takes that are not heard.
    public mutating func keepTakes(clips ids: Set<UUID>) { updateClips(ids) { ($0.takes, $0.take) = ([], 0) } }
}
