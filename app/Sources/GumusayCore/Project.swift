// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Everything that makes up a song. It is a plain value: a change makes a new
/// one, undo goes back to an old one, and the audio engine is told what is
/// different. Times are in seconds, levels in dB.
public struct Project: Codable, Equatable, Sendable {
    public struct AudioFile: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        /// Absolute, except in a project package (ProjectPackage).
        public var path: String
        public let length: Double

        public init(id: UUID = UUID(), path: String, length: Double) {
            (self.id, self.path, self.length) = (id, path, length)
        }

        public var url: URL { URL(filePath: path) }
    }

    /// A piece of an audio file on a track: `length` seconds from `offset` on.
    public struct Clip: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let file: UUID
        public var start: Double
        public var offset: Double
        public var length: Double
        public var mute = false
        /// In dB, before the effects of the track.
        public var gain = 0.0
        /// In seconds. Together they are not longer than the clip.
        public var fadeIn = 0.0
        public var fadeOut = 0.0
        public static let gainRange = -24.0...24.0

        public init(id: UUID = UUID(), file: UUID, start: Double, offset: Double = 0, length: Double, mute: Bool = false) {
            (self.id, self.file, self.start) = (id, file, start)
            (self.offset, self.length, self.mute) = (offset, length, mute)
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self.init(
                id: try values.decode(UUID.self, forKey: .id), file: try values.decode(UUID.self, forKey: .file),
                start: try values.decode(Double.self, forKey: .start), offset: try values.decode(Double.self, forKey: .offset),
                length: try values.decode(Double.self, forKey: .length), mute: try values.decode(Bool.self, forKey: .mute))
            // New in version 0.2.1.
            gain = try values.decodeIfPresent(Double.self, forKey: .gain) ?? 0
            fadeIn = try values.decodeIfPresent(Double.self, forKey: .fadeIn) ?? 0
            fadeOut = try values.decodeIfPresent(Double.self, forKey: .fadeOut) ?? 0
        }

        public var end: Double { start + length }

        /// The same part of another file, or a copy for elsewhere.
        func copy(of other: UUID? = nil) -> Clip {
            var copy = Clip(file: other ?? file, start: start, offset: offset, length: length, mute: mute)
            (copy.gain, copy.fadeIn, copy.fadeOut) = (gain, fadeIn, fadeOut)
            return copy
        }

        /// With a fade from one of its ends to a time.
        public func faded(_ edge: TimelineMath.TrimEdge, to time: Double) -> Clip {
            var clip = self
            switch edge {
            case .leading: clip.fadeIn = min(max(0, time - start), length - fadeOut)
            case .trailing: clip.fadeOut = min(max(0, end - time), length - fadeIn)
            }
            return clip
        }

        /// After the clip got shorter.
        mutating func fitFades() {
            fadeIn = min(max(0, fadeIn), length)
            fadeOut = min(max(0, fadeOut), length - fadeIn)
        }
    }

    public struct Effect: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let plugin: String
        public let name: String
        /// The settings as the plug-in stores them; brought up to date when
        /// the project is saved or the effect is removed.
        public var state = ""
        /// Otherwise it lets the sound through.
        public var on = true

        public init(id: UUID = UUID(), plugin: String, name: String) {
            (self.id, self.plugin, self.name) = (id, plugin, name)
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            plugin = try values.decode(String.self, forKey: .plugin)
            name = try values.decode(String.self, forKey: .name)
            state = try values.decode(String.self, forKey: .state)
            on = try values.decodeIfPresent(Bool.self, forKey: .on) ?? true // new in version 0.2
        }
    }

    /// What of a track goes to a bus as well, after its fader.
    public struct Send: Codable, Hashable, Sendable {
        public let bus: UUID
        public var level: Double
    }

    /// What a track records: one channel of the audio input, or two from
    /// `channel` on.
    public struct Input: Codable, Hashable, Sendable {
        public var channel: Int
        public var channels: Int

        public init(channel: Int = 0, channels: Int = 1) { (self.channel, self.channels) = (channel, channels) }

        /// Every channel of a device and every pair.
        public static func all(channels: Int) -> [Input] {
            (0..<max(0, channels)).map { Input(channel: $0) }
                + stride(from: 0, to: max(0, channels - 1), by: 2).map { Input(channel: $0, channels: 2) }
        }
    }

    /// A track, or in the mixer a bus or the master, which have no clips.
    public struct Track: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var volume = 0.0
        public var pan = 0.0
        public var mute = false
        public var solo = false
        public var clips: [Clip] = []
        public var effects: [Effect] = []
        /// nil: the first channel.
        public var input: Input?
        public var sends: [Send] = []
        /// At most one for each target, all with points.
        public private(set) var automation: [Automation] = []

        public init(id: UUID = UUID(), name: String, clips: [Clip] = []) {
            (self.id, self.name, self.clips) = (id, name, clips)
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            name = try values.decode(String.self, forKey: .name)
            volume = try values.decode(Double.self, forKey: .volume)
            pan = try values.decode(Double.self, forKey: .pan)
            mute = try values.decode(Bool.self, forKey: .mute)
            solo = try values.decode(Bool.self, forKey: .solo)
            clips = try values.decode([Clip].self, forKey: .clips)
            effects = try values.decode([Effect].self, forKey: .effects)
            input = try values.decodeIfPresent(Input.self, forKey: .input)
            sends = try values.decodeIfPresent([Send].self, forKey: .sends) ?? [] // new in version 0.2
            automation = try values.decodeIfPresent([Automation].self, forKey: .automation) ?? [] // new in version 0.2.1
        }

        public func automation(of target: Automation.Target) -> Automation? { automation.first { $0.target == target } }

        /// Without points it is gone.
        public mutating func set(_ new: Automation) {
            let index = automation.firstIndex { $0.target == new.target }
            if new.points.isEmpty {
                if let index { automation.remove(at: index) }
            } else if let index {
                automation[index] = new
            } else {
                automation.append(new)
            }
        }

        /// With its automation.
        public mutating func removeEffect(_ id: UUID) {
            effects.removeAll { $0.id == id }
            automation.removeAll { if case .effect(id, _) = $0.target { true } else { false } }
        }

        /// In dB; nil if nothing goes to the bus.
        public func send(to bus: UUID) -> Double? { sends.first { $0.bus == bus }?.level }
    }

    /// Also those that no clip uses any more.
    public private(set) var files: [AudioFile] = []
    public var tracks: [Track] = []
    /// They play what the tracks send to them.
    public private(set) var buses: [Track] = []
    /// The sum of all tracks and buses.
    public private(set) var master = Track(id: masterID, name: "Master")
    public static let masterID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    public var tempo = Tempo()
    public var loop: Loop?

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        files = try values.decode([AudioFile].self, forKey: .files)
        tracks = try values.decode([Track].self, forKey: .tracks)
        // Projects from before version 0.2 have no buses, and from before
        // version 0.1 no tempo.
        buses = try values.decodeIfPresent([Track].self, forKey: .buses) ?? []
        master = try values.decodeIfPresent(Track.self, forKey: .master) ?? master
        tempo = try values.decodeIfPresent(Tempo.self, forKey: .tempo) ?? Tempo()
        loop = try values.decodeIfPresent(Loop.self, forKey: .loop).flatMap { $0.isValid ? $0 : nil }
    }

    public static let shortestClip = 0.01
    /// A fader at the lowest level is off.
    public static let silence = -60.0
    public static let loudest = 6.0

    public var length: Double { tracks.flatMap(\.clips).map(\.end).max() ?? 0 }
    public var clips: [Clip] { tracks.flatMap(\.clips) }
    /// Everything with a fader.
    public var strips: [Track] { tracks + buses + [master] }
    public var effects: [Effect] { strips.flatMap(\.effects) }

    /// Whether it sounds the same. Without the loop, and the files that were
    /// recorded or added meanwhile but are not used.
    public func isSameSong(as other: Project) -> Bool {
        tracks == other.tracks && buses == other.buses && master == other.master && tempo == other.tempo
    }

    public func file(_ id: UUID) -> AudioFile? { files.first { $0.id == id } }
    public func trackIndex(ofClip id: UUID) -> Int? { tracks.firstIndex { $0.clips.contains { $0.id == id } } }
    public func clip(_ id: UUID) -> Clip? { clips.first { $0.id == id } }

    /// The files that clips use.
    public var usedFiles: [AudioFile] {
        let used = Set(clips.map(\.file))
        return files.filter { used.contains($0.id) }
    }

    /// Without the files that no clip uses, and with other paths.
    public func withFiles(_ path: (AudioFile) throws -> String) rethrows -> Project {
        var copy = self
        copy.files = try usedFiles.map { AudioFile(id: $0.id, path: try path($0), length: $0.length) }
        return copy
    }

    // MARK: - Tracks

    /// Remembers a file; the same path is not added twice.
    @discardableResult
    public mutating func addFile(_ path: String, length: Double) -> AudioFile {
        if let known = files.first(where: { $0.path == path && $0.length == length }) { return known }
        let file = AudioFile(path: path, length: length)
        files.append(file)
        return file
    }

    /// A new track that plays a whole file.
    public mutating func addTrack(name: String, file: AudioFile, start: Double = 0) {
        tracks.append(Track(name: name, clips: [Clip(file: file.id, start: start, length: file.length)]))
    }

    /// Puts a recording on a track. Returns the clip.
    public mutating func addTake(_ file: AudioFile, on track: UUID, start: Double) -> UUID? {
        guard let row = tracks.firstIndex(where: { $0.id == track }) else { return nil }
        let clip = Clip(file: file.id, start: start, length: file.length)
        place(clip, on: row)
        return clip.id
    }

    public mutating func update(track id: UUID, _ change: (inout Track) -> Void) {
        if id == Self.masterID { return change(&master) }
        if let index = tracks.firstIndex(where: { $0.id == id }) { change(&tracks[index]) }
        if let index = buses.firstIndex(where: { $0.id == id }) { change(&buses[index]) }
    }

    /// Returns the new bus.
    @discardableResult
    public mutating func addBus(name: String) -> UUID {
        let bus = Track(name: name)
        buses.append(bus)
        return bus.id
    }

    public mutating func removeBus(_ id: UUID) {
        buses.removeAll { $0.id == id }
        for index in tracks.indices { tracks[index].sends.removeAll { $0.bus == id } }
    }

    /// `silence` ends a send.
    public mutating func setSend(from track: UUID, to bus: UUID, _ level: Double) {
        guard buses.contains(where: { $0.id == bus }), let index = tracks.firstIndex(where: { $0.id == track }) else { return }
        let send = Send(bus: bus, level: min(level, Self.loudest))
        let known = tracks[index].sends.firstIndex { $0.bus == bus }
        if level <= Self.silence {
            tracks[index].sends.removeAll { $0.bus == bus }
        } else if let known {
            tracks[index].sends[known] = send
        } else {
            tracks[index].sends.append(send)
        }
    }

    /// Moves an effect to another place in its chain.
    public mutating func moveEffect(_ id: UUID, by places: Int) {
        guard let strip = strips.first(where: { $0.effects.contains { $0.id == id } }) else { return }
        update(track: strip.id) { strip in
            guard let index = strip.effects.firstIndex(where: { $0.id == id }) else { return }
            let effect = strip.effects.remove(at: index)
            strip.effects.insert(effect, at: min(max(0, index + places), strip.effects.count))
        }
    }

    /// Moves a track up (-1) or down (1).
    public mutating func moveTrack(_ id: UUID, by places: Int) {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        let track = tracks.remove(at: index)
        tracks.insert(track, at: min(max(0, index + places), tracks.count))
    }

    /// Puts the stems of a file on new tracks below the track. Every clip of
    /// that file there gets the same clip of each stem, and is muted itself,
    /// so that the song sounds as before.
    public mutating func addStems(_ stems: [(name: String, file: AudioFile)], of file: UUID, below track: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == track }) else { return }
        let song = tracks[index]
        let parts = song.clips.filter { $0.file == file }
        let new = stems.map { stem in
            var track = Track(name: stem.name)
            track.volume = song.volume
            track.pan = song.pan
            track.sends = song.sends
            track.clips = parts.map {
                var clip = $0.copy(of: stem.file.id)
                clip.length = min(clip.length, stem.file.length - clip.offset)
                clip.fitFades()
                return clip
            }
            return track
        }
        if parts.count == song.clips.count {
            tracks[index].mute = true
        } else {
            for clip in song.clips.indices where song.clips[clip].file == file { tracks[index].clips[clip].mute = true }
        }
        tracks.insert(contentsOf: new, at: index + 1)
    }

    // MARK: - Clips

    /// How far clips can move together: not before the beginning, and not
    /// beyond the first or the last track.
    public func possibleMove(of ids: Set<UUID>, by seconds: Double, tracks places: Int) -> (seconds: Double, tracks: Int) {
        let rows = tracks.indices.filter { row in tracks[row].clips.contains { ids.contains($0.id) } }
        guard let top = rows.first, let bottom = rows.last else { return (0, 0) }
        let first = clips.filter { ids.contains($0.id) }.map(\.start).min() ?? 0
        return (max(seconds, -first), min(max(places, -top), tracks.count - 1 - bottom))
    }

    /// Moves clips in time and to other tracks, all by the same distance.
    /// What lies under them at their new place is cut away.
    public mutating func moveClips(_ ids: Set<UUID>, by seconds: Double, tracks places: Int) {
        let rows = tracks.indices.filter { row in tracks[row].clips.contains { ids.contains($0.id) } }
        let (shift, down) = possibleMove(of: ids, by: seconds, tracks: places)
        let moved = rows.map { row in tracks[row].clips.filter { ids.contains($0.id) } }
        for row in rows { tracks[row].clips.removeAll { ids.contains($0.id) } }
        for (row, clips) in zip(rows, moved) {
            for var clip in clips {
                clip.start += shift
                place(clip, on: row + down)
            }
        }
    }

    public mutating func trimClip(_ id: UUID, _ edge: TimelineMath.TrimEdge, to time: Double) {
        guard let row = trackIndex(ofClip: id), var clip = clip(id) else { return }
        (clip.start, clip.offset, clip.length) = trimmed(clip, edge, to: time)
        clip.fitFades()
        tracks[row].clips.removeAll { $0.id == id }
        place(clip, on: row)
    }

    public mutating func fadeClip(_ id: UUID, _ edge: TimelineMath.TrimEdge, to time: Double) {
        updateClips([id]) { $0 = $0.faded(edge, to: time) }
    }

    /// Sets the level of clips.
    public mutating func setGain(_ gain: (Clip) -> Double, clips ids: Set<UUID>) {
        updateClips(ids) { $0.gain = min(max(Clip.gainRange.lowerBound, gain($0)), Clip.gainRange.upperBound) }
    }

    private mutating func updateClips(_ ids: Set<UUID>, _ change: (inout Clip) -> Void) {
        for row in tracks.indices {
            for index in tracks[row].clips.indices where ids.contains(tracks[row].clips[index].id) { change(&tracks[row].clips[index]) }
        }
    }

    public func trimmed(_ clip: Clip, _ edge: TimelineMath.TrimEdge, to time: Double) -> (start: Double, offset: Double, length: Double) {
        TimelineMath.trimmed(
            start: clip.start, offset: clip.offset, length: clip.length,
            fileLength: file(clip.file)?.length ?? clip.offset + clip.length, edge: edge, to: time, minLength: Self.shortestClip)
    }

    /// Cuts the given clips, or all if there are none, where they are at a time.
    public mutating func splitClips(_ ids: Set<UUID>, at time: Double) {
        for row in tracks.indices {
            for clip in tracks[row].clips where ids.isEmpty || ids.contains(clip.id) {
                guard time - clip.start >= Self.shortestClip, clip.end - time >= Self.shortestClip else { continue }
                cut(clip, on: row, from: time, to: time)
            }
        }
    }

    public mutating func removeClips(_ ids: Set<UUID>) {
        for row in tracks.indices { tracks[row].clips.removeAll { ids.contains($0.id) } }
    }

    /// Repeats the clips right behind them. Returns the new ones.
    public mutating func duplicateClips(_ ids: Set<UUID>) -> Set<UUID> {
        let selected = clips.filter { ids.contains($0.id) }
        guard let start = selected.map(\.start).min(), let end = selected.map(\.end).max() else { return [] }
        var copies: Set<UUID> = []
        for row in tracks.indices {
            for clip in tracks[row].clips where ids.contains(clip.id) {
                var copy = clip.copy()
                copy.start += end - start
                copies.insert(copy.id)
                place(copy, on: row)
            }
        }
        return copies
    }

    public mutating func toggleMute(clips ids: Set<UUID>) {
        let mute = clips.contains { ids.contains($0.id) && !$0.mute }
        updateClips(ids) { $0.mute = mute }
    }

    /// Puts a clip on a track and cuts away what is under it.
    private mutating func place(_ clip: Clip, on row: Int) {
        for other in tracks[row].clips where other.start < clip.end && clip.start < other.end {
            cut(other, on: row, from: clip.start, to: clip.end)
        }
        tracks[row].clips.append(clip)
        tracks[row].clips.sort { $0.start < $1.start }
    }

    /// Replaces a clip with what is left of it outside of a range.
    private mutating func cut(_ clip: Clip, on row: Int, from: Double, to: Double) {
        guard let index = tracks[row].clips.firstIndex(where: { $0.id == clip.id }) else { return }
        var left = clip
        left.length = from - clip.start
        var right = left.length < Self.shortestClip ? clip : clip.copy() // one of them keeps its name
        right.start = to
        right.offset += to - clip.start
        right.length = clip.end - to
        // Where it was cut it does not fade.
        left.fadeOut = 0
        right.fadeIn = 0
        left.fitFades()
        right.fitFades()
        tracks[row].clips.replaceSubrange(index...index, with: [left, right].filter { $0.length >= Self.shortestClip })
    }
}

/// The projects to go back and forward to.
public struct History: Sendable {
    private var past: [Project] = []
    private var future: [Project] = []
    private var gesture: String?
    private static let limit = 200

    public init() {}

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// Call it with the project before a change. Changes with the same
    /// gesture, such as the steps of a moving fader, are undone together.
    public mutating func record(_ project: Project, gesture: String? = nil) {
        future = []
        if let gesture, gesture == self.gesture { return }
        self.gesture = gesture
        past.append(project)
        if past.count > Self.limit { past.removeFirst() }
    }

    public mutating func endGesture() { gesture = nil }

    /// Returns the project before the last change.
    public mutating func undo(from current: Project) -> Project? {
        gesture = nil
        guard let project = past.popLast() else { return nil }
        future.append(current)
        return project
    }

    public mutating func redo(from current: Project) -> Project? {
        gesture = nil
        guard let project = future.popLast() else { return nil }
        past.append(current)
        return project
    }
}
