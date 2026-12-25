// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Another project whose tracks can come into this one. If it is a copy in
/// which somebody went on working, its tracks are known here, and it can be
/// told which of them have changed.
public struct OtherProject: Sendable {
    public enum Difference: CaseIterable, Sendable {
        case name, clips, sound, level

        public var text: String {
            switch self {
            case .name: L("ad")
            case .clips: L("klipler")
            case .sound: L("enstrüman ve efektler")
            case .level: L("ses düzeyi")
            }
        }
    }

    public struct Item: Identifiable, Equatable, Sendable {
        /// Of the track there.
        public let id: UUID
        public let name: String
        public let color: TrackColor
        public let clips: Int
        /// nil if the track is not known here, empty if it is the same.
        public let differences: [Difference]?
    }

    /// What belongs to the whole song.
    public enum Extra: CaseIterable, Identifiable, Sendable {
        case sections, chords, lyrics, remarks
        public var id: Self { self }

        public var name: String {
            switch self {
            case .sections: L("Bölümler")
            case .chords: L("Akorlar")
            case .lyrics: L("Sözler")
            case .remarks: L("Notlar")
            }
        }
    }

    /// In the bars of this project.
    let project: Project
    public let items: [Item]
    /// What it has of these that is not the same here.
    public let extras: [Extra]
    /// Whether one of the two was made from the other.
    public let isCopy: Bool
    /// Whether it had another tempo that some of its recordings do not follow.
    public let keepsSpeed: Bool

    public init(_ other: Project, for mine: Project) {
        var moved = other
        if !mine.tracks.isEmpty {
            moved.keepingBars(movingAudio: true) { ($0.tempo, $0.tempoChanges) = (mine.tempo, mine.tempoChanges) }
            moved.keepLengths(of: other)
        }
        project = moved
        keepsSpeed = moved.tempoMap != other.tempoMap && moved.clips.contains { !$0.hasNotes && $0.tempo == nil }
        // Two songs of one template have the same tracks, but not the same music.
        let music = Set(mine.clips.flatMap { [$0.id] + $0.files })
        let isCopy = other.clips.contains { clip in music.contains(clip.id) || clip.files.contains(where: music.contains) }
        self.isCopy = isCopy
        items = moved.tracks.map { track in
            let known = isCopy ? mine.tracks.first { $0.id == track.id } : nil
            return Item(id: track.id, name: track.name, color: track.shownColor, clips: track.clips.count, differences: known.map { Self.differences(track, $0) })
        }
        extras = Extra.allCases.filter { extra in
            switch extra {
            case .sections: !moved.sections.isEmpty && !(moved.sections.map(\.name) == mine.sections.map(\.name) && Self.alike(moved.sections.map(\.start), mine.sections.map(\.start)))
            case .chords: !moved.chords.isEmpty && !(moved.chords.map(\.chord) == mine.chords.map(\.chord) && Self.alike(moved.chords.map(\.start), mine.chords.map(\.start)))
            case .lyrics: !moved.lyrics.isEmpty && !(moved.lyrics.map(\.text) == mine.lyrics.map(\.text) && Self.alike(moved.lyrics.map(\.start), mine.lyrics.map(\.start)))
            case .remarks: !mine.news(in: moved.remarks).isEmpty
            }
        }
    }

    /// Another tempo and back leaves times that are not the same to the bit.
    private static func alike(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.000_1 } }

    private static func differences(_ a: Project.Track, _ b: Project.Track) -> [Difference] {
        func alike(_ a: Project.Clip, _ b: Project.Clip) -> Bool {
            var a = a
            guard Self.alike([a.start, a.offset, a.length, a.fadeIn, a.fadeOut, a.speed], [b.start, b.offset, b.length, b.fadeIn, b.fadeOut, b.speed]) else { return false }
            (a.start, a.offset, a.length, a.fadeIn, a.fadeOut, a.speed) = (b.start, b.offset, b.length, b.fadeIn, b.fadeOut, b.speed)
            return a == b
        }
        func sorted(_ track: Project.Track) -> [Project.Clip] { track.clips.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) } }
        func moves(_ track: Project.Track) -> [Automation] { track.automation.sorted { "\($0.target)" < "\($1.target)" } }
        let levels = zip(moves(a), moves(b)).allSatisfy { a, b in
            a.target == b.target && a.points.map(\.value) == b.points.map(\.value) && Self.alike(a.points.map(\.time), b.points.map(\.time))
        }
        return Difference.allCases.filter { difference in
            switch difference {
            case .name: a.name != b.name || a.color != b.color
            case .clips: a.clips.count != b.clips.count || !zip(sorted(a), sorted(b)).allSatisfy(alike)
            case .sound: a.instrument != b.instrument || a.effects != b.effects
            case .level: a.volume != b.volume || a.pan != b.pan || a.mute != b.mute || Set(a.sends) != Set(b.sends)
                || a.automation.count != b.automation.count || !levels
            }
        }
    }
}

extension Project {
    /// Recordings that do not follow the tempo are as long as they were before
    /// it was changed: nothing of them is missing, and nothing is heard that
    /// was cut away. Only the next clip ends one.
    fileprivate mutating func keepLengths(of old: Project) {
        for row in tracks.indices where tracks[row].instrument == nil {
            for index in tracks[row].clips.indices where tracks[row].clips[index].tempo == nil {
                var clip = tracks[row].clips[index]
                guard let before = old.clip(clip.id) else { continue }
                let next = index + 1 < tracks[row].clips.count ? tracks[row].clips[index + 1].start - clip.start : .infinity
                (clip.length, clip.fadeIn, clip.fadeOut) = (max(Self.shortestClip, min(before.length, next)), before.fadeIn, before.fadeOut)
                clip.fitFades()
                tracks[row].clips[index] = clip
            }
        }
    }

    /// Puts tracks of another project into this one, in the same bars and with
    /// all that belongs to them. One that is known here takes the place of
    /// mine if `replacing`, or else comes below it as another track. Returns
    /// the tracks.
    @discardableResult
    public mutating func add(_ wanted: Set<UUID>, of other: OtherProject, replacing: Bool, extras: Set<OtherProject.Extra> = []) -> Set<UUID> {
        let before = self, theirs = other.project
        // The first tracks of a project say how fast it is.
        if tracks.isEmpty {
            (tempo, tempoChanges, barGroups) = (theirs.tempo, theirs.tempoChanges, theirs.barGroups)
            (key, intonation) = (key ?? theirs.key, intonation ?? theirs.intonation)
        }
        var new: Set<UUID> = [], above: UUID?
        for track in theirs.tracks {
            let previous = above
            guard wanted.contains(track.id) else {
                if tracks.contains(where: { $0.id == track.id }) { above = track.id }
                continue
            }
            for id in track.clips.flatMap(\.files) + track.chain.compactMap(\.sample?.file) { theirs.file(id).map { addFile($0) } }
            for send in track.sends where !buses.contains(where: { $0.id == send.bus }) { theirs.buses.first { $0.id == send.bus }.map { bus in
                var bus = bus
                bus.solo = false
                addBus(bus)
            } }

            let row = tracks.firstIndex { $0.id == track.id }
            var used = Set(clips.map(\.id) + effects.map(\.id))
            if replacing, let row { used.subtract(tracks[row].clips.map(\.id) + tracks[row].chain.map(\.id)) }
            // What is known here twice would be one thing for the engine.
            let isTwin = row != nil && !replacing
            var added = track.renewed(where: { isTwin || used.contains($0) }, as: isTwin ? UUID() : track.id)
            if isTwin { added.name = Self.nextName(after: track.name, among: Set(tracks.map(\.name))) }
            (added.solo, added.frozen, added.folder) = (false, nil, nil)
            new.insert(added.id)
            above = added.id
            if let row {
                if replacing {
                    added.folder = tracks[row].folder
                    tracks[row] = added
                } else {
                    insert([added], below: row)
                }
                continue
            }
            if let folder = track.folder.flatMap({ theirs.folder($0) }) {
                if self.folder(folder.id) == nil { folders.append(Folder(id: folder.id, name: folder.name)) }
                added.folder = folder.id
            }
            let place = previous.flatMap { id in tracks.firstIndex { $0.id == id } }.map { $0 + 1 } ?? tracks.count
            tracks.insert(added, at: place)
        }
        // A folder stays in one piece, wherever the new ones belong.
        tidyFolders()
        // What makes room for a track that did not come along.
        let known = Set(strips.map(\.id))
        for row in tracks.indices where new.contains(tracks[row].id) {
            for index in tracks[row].effects.indices where tracks[row].effects[index].key.map({ !known.contains($0) }) ?? false { tracks[row].effects[index].key = nil }
        }
        if extras.contains(.sections) { sections = theirs.sections }
        if extras.contains(.chords) { chords = theirs.chords }
        if extras.contains(.lyrics) { lyrics = theirs.lyrics }
        if extras.contains(.remarks) { merge(remarks: theirs.remarks) }
        self = loadedAnew(over: before)
        return new
    }
}

extension Project.Track {
    /// The same with new ids for some of its clips and effects.
    func renewed(where isOld: (UUID) -> Bool, as id: UUID) -> Project.Track {
        var ids: [UUID: UUID] = [:]
        func renewed(_ effect: Project.Effect) -> Project.Effect {
            guard isOld(effect.id) else { return effect }
            var new = Project.Effect(plugin: effect.plugin, name: effect.name)
            (new.state, new.sample, new.key, new.on) = (effect.state, effect.sample, effect.key, effect.on)
            ids[effect.id] = new.id
            return new
        }
        var new = Project.Track(id: id, name: name, clips: clips.map { isOld($0.id) ? $0.copy() : $0 })
        (new.volume, new.pan, new.mute, new.solo) = (volume, pan, mute, solo)
        (new.input, new.sends, new.color, new.frozen, new.folder) = (input, sends, color, frozen, folder)
        new.instrument = instrument.map(renewed)
        new.effects = effects.map(renewed)
        for automation in automation {
            if case .effect(let effect, let parameter) = automation.target, let other = ids[effect] {
                new.set(Automation(target: .effect(other, parameter: parameter), points: automation.points))
            } else {
                new.set(automation)
            }
        }
        return new
    }
}
