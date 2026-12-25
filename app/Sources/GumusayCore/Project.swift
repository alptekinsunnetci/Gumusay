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

    /// A piece of an audio file or of a melody on a track: `length` seconds
    /// from `offset` on.
    public struct Clip: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        /// nil if the clip has notes.
        public internal(set) var file: UUID?
        public var notes: [Note] = []
        /// The pedals and wheels, in the order of their times.
        public internal(set) var controls: [Control] = []
        public var start: Double
        public var offset: Double
        public var length: Double
        public var mute = false
        /// In dB, before the effects of the track.
        public var gain = 0.0
        /// In seconds. Together they are not longer than the clip.
        public var fadeIn = 0.0
        public var fadeOut = 0.0
        /// How fast it plays its file, and how many semitones higher. All
        /// times here are those that are heard: `offset` too.
        public internal(set) var speed = 1.0
        public internal(set) var pitch = 0.0
        /// The bpm of the file. If there is one, the clip follows the tempo of
        /// the project.
        public internal(set) var tempo: Double?
        /// The recordings to choose from, and which of them is heard. None if
        /// there is only one.
        public internal(set) var takes: [Take] = []
        public internal(set) var take = 0
        public static let gainRange = -24.0...24.0

        public init(id: UUID = UUID(), file: UUID, start: Double, offset: Double = 0, length: Double, mute: Bool = false) {
            (self.id, self.file, self.start) = (id, file, start)
            (self.offset, self.length, self.mute) = (offset, length, mute)
        }

        public init(id: UUID = UUID(), notes: [Note], controls: [Control] = [], start: Double, offset: Double = 0, length: Double) {
            (self.id, self.notes, self.start, self.offset, self.length) = (id, notes, start, offset, length)
            self.controls = ControlEditing.sorted(controls)
            file = nil
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            // Notes are new in version 0.3; until then every clip had a file.
            file = try values.decodeIfPresent(UUID.self, forKey: .file)
            notes = try values.decodeIfPresent([Note].self, forKey: .notes) ?? []
            controls = try ControlEditing.sorted(values.decodeIfPresent([Control].self, forKey: .controls) ?? []) // new in version 0.45
            // A damaged file must not ask for more than can be drawn or counted.
            let week = 7.0 * 24 * 3600
            start = try min(week, values.decode(Double.self, forKey: .start))
            offset = try values.decode(Double.self, forKey: .offset)
            length = try min(week, max(0, values.decode(Double.self, forKey: .length)))
            mute = try values.decode(Bool.self, forKey: .mute)
            // New in version 0.2.1.
            gain = try values.decodeIfPresent(Double.self, forKey: .gain) ?? 0
            fadeIn = try values.decodeIfPresent(Double.self, forKey: .fadeIn) ?? 0
            fadeOut = try values.decodeIfPresent(Double.self, forKey: .fadeOut) ?? 0
            // New in version 0.8.
            speed = try values.decodeIfPresent(Double.self, forKey: .speed) ?? 1
            pitch = try values.decodeIfPresent(Double.self, forKey: .pitch) ?? 0
            tempo = try values.decodeIfPresent(Double.self, forKey: .tempo).flatMap { $0 > 0 ? $0 : nil }
            if !Stretch.possible.contains(speed) { speed = 1 }
            // New in version 0.15.
            takes = try values.decodeIfPresent([Take].self, forKey: .takes) ?? []
            take = try values.decodeIfPresent(Int.self, forKey: .take) ?? 0
            if !takes.indices.contains(take) || takes[take].file != file { (takes, take) = ([], 0) }
        }

        public var end: Double { start + length }
        public var hasNotes: Bool { file == nil }
        /// With those of its takes.
        var files: [UUID] { [file].compactMap(\.self) + takes.compactMap(\.file) }

        /// The same part of another file, or a copy for elsewhere.
        func copy(of other: UUID? = nil) -> Clip {
            let id = UUID()
            var copy = (other ?? file).map { Clip(id: id, file: $0, start: start, offset: offset, length: length) }
                ?? Clip(id: id, notes: notes, controls: controls, start: start, offset: offset, length: length)
            (copy.mute, copy.gain, copy.fadeIn, copy.fadeOut) = (mute, gain, fadeIn, fadeOut)
            (copy.speed, copy.pitch, copy.tempo) = (speed, pitch, tempo)
            // The other file, such as a stem, is as long as all takes together.
            if let other, takes.allSatisfy({ $0.file == file }) {
                copy.takes = takes.map { Take(file: other, origin: $0.origin) }
            } else if other == nil {
                copy.takes = takes
            }
            copy.take = copy.takes.isEmpty ? 0 : take
            return copy
        }

        /// The notes that are heard, in seconds from the beginning of the
        /// clip. One that begins before it is not.
        public func heardNotes(_ map: TempoMap) -> [(start: Double, length: Double, pitch: Int, velocity: Int)] {
            let origin = map.quarters(at: self.start - offset), quarter = map.parts[0].tempo.quarter
            return notes.compactMap { note in
                let start: Double, whole: Double
                if map.isConstant {
                    (start, whole) = (note.start * quarter - offset, note.length * quarter)
                } else {
                    start = map.seconds(at: origin + note.start) - self.start
                    whole = map.seconds(at: origin + note.end) - self.start - start
                }
                let length = min(whole, self.length - start)
                // What is a hair before it because of rounding belongs to it.
                return start > -0.000_1 && length > 0.000_1 ? (max(0, start), length, note.pitch, note.velocity) : nil
            }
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

    /// The part of a file that the sampler plays, in seconds.
    public struct Sample: Codable, Equatable, Sendable {
        public let file: UUID
        public let offset: Double
        public let length: Double
        /// Where its pieces begin, from `offset` on. The keys from C1 up play
        /// one each. nil if every key plays all of it, higher or lower; also
        /// before version 0.24.
        public var pads: [Double]?
    }

    public struct Effect: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let plugin: String
        public let name: String
        /// The settings as the plug-in stores them; brought up to date when
        /// the project is saved or the effect is removed.
        public var state = ""
        /// What it plays, if it is the sampler.
        public var sample: Sample?
        /// The track that it follows, if it is one that makes room for another.
        public var key: UUID?
        /// Otherwise it lets the sound through.
        public var on = true

        public init(id: UUID = UUID(), plugin: String, name: String) {
            (self.id, self.plugin, self.name) = (id, plugin, name)
        }

        /// What "Reset" gives it. A sound keeps the note that was heard in it,
        /// and pads play to their end.
        public var normalState: String {
            guard let sample else { return "" }
            if sample.pads != nil { return "whole=1" }
            let now = EffectSettings(state)
            return "root=\(Int(now["root"] ?? 60));fine=\(Int(now["fine"] ?? 0))"
        }

        public init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(UUID.self, forKey: .id)
            plugin = try values.decode(String.self, forKey: .plugin)
            name = try values.decode(String.self, forKey: .name)
            state = try values.decode(String.self, forKey: .state)
            on = try values.decodeIfPresent(Bool.self, forKey: .on) ?? true // new in version 0.2
            sample = try values.decodeIfPresent(Sample.self, forKey: .sample) // new in version 0.22
            key = try values.decodeIfPresent(UUID.self, forKey: .key) // new in version 0.42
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
        /// What plays the notes; nil for a track with audio. A track keeps
        /// its kind.
        public var instrument: Effect?
        /// nil: the first channel.
        public var input: Input?
        public var sends: [Send] = []
        /// nil: what is usual for what it plays.
        public var color: TrackColor?
        /// The file that is played in place of its clips and effects.
        public internal(set) var frozen: UUID?
        /// Its folder, if it is in one.
        public internal(set) var folder: UUID?
        /// At most one for each target, all with points.
        public fileprivate(set) var automation: [Automation] = []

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
            instrument = try values.decodeIfPresent(Effect.self, forKey: .instrument) // new in version 0.3
            automation = try values.decodeIfPresent([Automation].self, forKey: .automation) ?? [] // new in version 0.2.1
            color = try values.decodeIfPresent(String.self, forKey: .color).flatMap(TrackColor.init) // new in version 0.46
            frozen = try values.decodeIfPresent(UUID.self, forKey: .frozen) // new in version 0.67
            folder = try values.decodeIfPresent(UUID.self, forKey: .folder) // new in version 0.73
        }

        /// Everything the sound goes through.
        public var chain: [Effect] { (instrument.map { [$0] } ?? []) + effects }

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
            removeAutomation(of: id)
        }

        mutating func removeAutomation(of effect: UUID) {
            automation.removeAll { if case .effect(effect, _) = $0.target { true } else { false } }
        }

        mutating func removeAllAutomation() { automation = [] }

        mutating func moveAutomation(by seconds: Double) {
            for index in automation.indices { automation[index].move(by: seconds) }
        }

        mutating func stretchAutomation(by ratio: Double, around time: Double = 0) {
            for index in automation.indices { automation[index].stretch(by: ratio, around: time) }
        }

        /// In dB; nil if nothing goes to the bus.
        public func send(to bus: UUID) -> Double? { sends.first { $0.bus == bus }?.level }
    }

    /// Also those that no clip uses any more.
    public private(set) var files: [AudioFile] = []
    public var tracks: [Track] = []
    /// Those of the tracks, in no order.
    public internal(set) var folders: [Folder] = []
    /// They play what the tracks send to them.
    public private(set) var buses: [Track] = []
    /// The sum of all tracks and buses.
    public private(set) var master = Track(id: masterID, name: "Master")
    public static let masterID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    /// From the beginning on.
    public var tempo = Tempo()
    /// Later ones, in order; each is in a later bar than the one before.
    public internal(set) var tempoChanges: [TempoChange] = []
    /// nil if nobody has said it.
    public var key: Key?
    /// nil for the notes of a piano.
    public var intonation: Intonation?
    public var loop: Loop?
    /// In order.
    public internal(set) var sections: [Section] = []
    /// In order.
    public internal(set) var chords: [ChordMark] = []
    /// In order.
    public internal(set) var lyrics: [LyricLine] = []
    /// What the knobs of a MIDI controller move here.
    public internal(set) var knobs: [KnobLink] = []
    /// How bars are counted, at most one for each signature.
    public internal(set) var barGroups: [BarGroups] = []
    public internal(set) var video: Video?
    /// Those about the whole song, then the others in order.
    public internal(set) var remarks: [Remark] = []
    /// For the files that leave the app.
    public var details = SongDetails()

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
        key = try values.decodeIfPresent(Key.self, forKey: .key)
        // New in version 0.48.
        intonation = try values.decodeIfPresent(Intonation.self, forKey: .intonation)
        loop = try values.decodeIfPresent(Loop.self, forKey: .loop).flatMap { $0.isValid ? $0 : nil }
        // New in version 0.12.
        sections = try values.decodeIfPresent([Section].self, forKey: .sections)?.filter { $0.start >= 0 }.sorted { $0.start < $1.start } ?? []
        // New in version 0.18.
        tempoChanges = try values.decodeIfPresent([TempoChange].self, forKey: .tempoChanges)?.filter { $0.bar > 0 }.sorted { $0.bar < $1.bar } ?? []
        // New in version 0.17.
        chords = try values.decodeIfPresent([ChordMark].self, forKey: .chords)?.filter { $0.start >= 0 }.sorted { $0.start < $1.start } ?? []
        // New in version 0.52.
        lyrics = try values.decodeIfPresent([LyricLine].self, forKey: .lyrics)?.filter { !$0.words.isEmpty && $0.start >= 0 }.sorted { $0.start < $1.start } ?? []
        // New in version 0.54.
        knobs = try values.decodeIfPresent([KnobLink].self, forKey: .knobs)?.filter(\.knob.canBeLinked) ?? []
        // New in version 0.59.
        barGroups = try values.decodeIfPresent([BarGroups].self, forKey: .barGroups)?.filter(\.isValid) ?? []
        // New in version 0.70.
        video = try values.decodeIfPresent(Video.self, forKey: .video).flatMap { $0.pieces.isEmpty ? nil : $0 }
        // New in version 0.73.
        folders = try values.decodeIfPresent([Folder].self, forKey: .folders) ?? []
        // New in version 0.82.
        remarks = try Self.sorted(values.decodeIfPresent([Remark].self, forKey: .remarks)?.filter { ($0.start ?? 0) >= 0 } ?? [])
        // New in version 0.87.
        details = try values.decodeIfPresent(SongDetails.self, forKey: .details) ?? SongDetails()
        tidyFolders()
    }

    public static let shortestClip = 0.01
    /// A fader at the lowest level is off.
    public static let silence = -60.0
    public static let loudest = 6.0

    public var length: Double { tracks.flatMap(\.clips).map(\.end).max() ?? 0 }
    /// With the film, which can be longer than its sound.
    public var end: Double { max(length, video?.end ?? 0) }
    public var clips: [Clip] { tracks.flatMap(\.clips) }
    /// Everything with a fader.
    public var strips: [Track] { tracks + buses + [master] }
    /// With the instruments.
    public var effects: [Effect] { strips.flatMap(\.chain) }
    /// Whether versions before 0.3 can read it.
    var hasNotes: Bool { tracks.contains { $0.instrument != nil } }
    /// Whether versions before 0.8 can play it.
    var hasStretchedClips: Bool { clips.contains(where: \.isStretched) }

    /// For going back to this one from another state of it: a plug-in that is
    /// loaded keeps its settings, so one that had others counts as another
    /// plug-in. Then going back to the first state brings those back, too.
    public func loadedAnew(over now: Project) -> Project {
        let states = Dictionary(now.effects.map { ($0.id, $0.state) }) { first, _ in first }
        let changed = effects.filter { !Plugin.isOwn($0.plugin) && states[$0.id] != nil && states[$0.id] != $0.state }
        guard !changed.isEmpty, let data = try? JSONEncoder().encode(self), var text = String(data: data, encoding: .utf8) else { return self }
        // Automation and knobs name them too.
        for effect in changed { text = text.replacingOccurrences(of: effect.id.uuidString, with: UUID().uuidString) }
        return (try? JSONDecoder().decode(Project.self, from: Data(text.utf8))) ?? self
    }

    /// Whether it sounds the same. Without the loop, and the files that were
    /// recorded or added meanwhile but are not used.
    public func isSameSong(as other: Project) -> Bool {
        tracks == other.tracks && buses == other.buses && master == other.master && tempo == other.tempo && key == other.key
            && tempoChanges == other.tempoChanges && intonation == other.intonation && barGroups == other.barGroups
            && sections == other.sections && chords == other.chords && lyrics == other.lyrics && video == other.video && remarks == other.remarks && details == other.details
            && folders.map(\.id) == other.folders.map(\.id) && folders.map(\.name) == other.folders.map(\.name) && knobs == other.knobs
    }

    public func file(_ id: UUID) -> AudioFile? { files.first { $0.id == id } }
    public func trackIndex(ofClip id: UUID) -> Int? { tracks.firstIndex { $0.clips.contains { $0.id == id } } }
    public func clip(_ id: UUID) -> Clip? { clips.first { $0.id == id } }

    /// Whether versions before 0.22 can play it.
    var hasSamples: Bool { effects.contains { $0.sample != nil } }
    /// Whether versions before 0.24 would play it wrongly.
    var hasPads: Bool { effects.contains { $0.sample?.pads != nil } }

    /// The files that clips and instruments use, also for takes that are not
    /// heard.
    public var usedFiles: [AudioFile] {
        let used = Set(clips.flatMap(\.files) + effects.compactMap(\.sample?.file) + tracks.compactMap(\.frozen) + (video.map { [$0.file] } ?? []))
        return files.filter { used.contains($0.id) }
    }

    /// Without the files that no clip uses, and with other paths.
    public func withFiles(_ path: (AudioFile) throws -> String) rethrows -> Project {
        var copy = self
        copy.files = try usedFiles.map { AudioFile(id: $0.id, path: try path($0), length: $0.length) }
        return copy
    }

    /// The files are elsewhere now.
    mutating func changePaths(_ path: (String) -> String) {
        for index in files.indices { files[index].path = path(files[index].path) }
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

    mutating func addFile(_ file: AudioFile) {
        if self.file(file.id) == nil { files.append(file) }
    }

    /// A new track that plays a whole file.
    public mutating func addTrack(name: String, file: AudioFile, start: Double = 0) {
        tracks.append(Track(name: name, clips: [Clip(file: file.id, start: start, length: file.length)]))
    }

    /// A new track for notes. Returns it.
    @discardableResult
    public mutating func addTrack(name: String, instrument: Effect) -> UUID {
        var track = Track(name: name)
        track.instrument = instrument
        tracks.append(track)
        return track.id
    }

    /// A new track below that of a clip, with an instrument that plays what the
    /// clip does. `pitch` is the note that is heard in it, or 0. Returns the
    /// track.
    public mutating func addSampler(from clip: UUID, name: String, instrument: String, pitch: Double) -> UUID? {
        guard let row = trackIndex(ofClip: clip), var sampler = sampler(of: clip, name: instrument) else { return nil }
        if (24...96).contains(pitch.rounded()) {
            let root = pitch.rounded()
            sampler.state = "root=\(Int(root));fine=\(Int(((pitch - root) * 100).rounded()))"
        }
        var track = Track(name: name)
        track.instrument = sampler
        insert([track], below: row)
        return track.id
    }

    private func sampler(of clip: UUID, name: String) -> Effect? {
        guard let source = self.clip(clip), let file = source.file else { return nil }
        let part = source.heardPart
        var sampler = Effect(plugin: "Gumusay:sampler", name: name)
        sampler.sample = Sample(file: file, offset: part.lowerBound, length: min(Self.longestSample, part.upperBound - part.lowerBound))
        return sampler
    }

    /// The sampler takes no more of a file.
    static let longestSample = 60.0
    /// The key of the first pad, C1.
    static let firstPad = 36

    /// A new track below that of a clip, with a key for every hit in it and the
    /// notes that play the same as the clip, which is muted. `hits` are in
    /// seconds of the file from where the clip begins in it. Returns the track.
    public mutating func addPads(from clip: UUID, name: String, instrument: String, hits: [Double]) -> UUID? {
        guard let row = trackIndex(ofClip: clip), let source = self.clip(clip), var sampler = sampler(of: clip, name: instrument),
              let heard = sampler.sample?.length else { return nil }
        let hits = hits.filter { $0 >= 0 && $0 < heard }.sorted()
        guard !hits.isEmpty else { return nil }
        sampler.sample?.pads = hits
        sampler.state = "whole=1" // as drums do
        let map = tempoMap, length = heard / source.speed, begin = map.quarters(at: source.start)
        func place(_ hit: Double) -> Double { map.quarters(at: source.start + hit / source.speed) - begin }
        let notes = Clip(notes: zip(hits, hits.dropFirst() + [heard]).enumerated().map { index, hit in
            Note(start: place(hit.0), length: place(hit.1) - place(hit.0), pitch: Self.firstPad + index, velocity: 127)
        }, start: source.start, length: length)
        var track = Track(name: name)
        track.instrument = sampler
        // As loud as the clip was.
        (track.volume, track.pan) = (tracks[row].volume, tracks[row].pan)
        track.clips = [notes]
        insert([track], below: row)
        updateClips([clip]) { $0.mute = true }
        return track.id
    }

    /// Another instrument plays the notes of a track.
    public mutating func setInstrument(_ instrument: Effect, of track: UUID) {
        update(track: track) { track in
            guard let old = track.instrument else { return }
            track.removeAutomation(of: old.id)
            track.instrument = instrument
        }
    }

    /// An empty clip for notes. Returns it.
    public mutating func addClip(on track: UUID, start: Double, length: Double) -> UUID? {
        guard let row = tracks.firstIndex(where: { $0.id == track }), tracks[row].instrument != nil else { return nil }
        let clip = Clip(notes: [], start: max(0, start), length: max(Self.shortestClip, length))
        place(clip, on: row)
        return clip.id
    }

    public mutating func setNotes(_ notes: [Note], of clip: UUID) {
        updateClips([clip]) { if $0.hasNotes { $0.notes = notes } }
    }

    /// Makes a clip longer, so that all its notes are heard: to the end of a
    /// bar, but not into the next clip.
    public mutating func extend(clip id: UUID) {
        guard let row = trackIndex(ofClip: id), let clip = clip(id), let last = clip.notes.map(\.end).max() else { return }
        let map = tempoMap, end = map.isConstant ? clip.start - clip.offset + last * tempo.quarter : map.seconds(at: origin(of: clip) + last)
        guard end > clip.end + 0.000_1 else { return }
        let bar = map.barEnd(at: end)
        let next = tracks[row].clips.map(\.start).filter { $0 >= clip.end - 0.000_1 }.min() ?? .infinity
        updateClips([id]) { $0.length = max($0.length, min(bar, next) - $0.start) }
    }

    /// Where a new clip goes that is wanted at a time: from the beginning of
    /// the bar on, but between the other clips. nil if there is one already.
    public func freePlace(on track: UUID, at time: Double, length: Double) -> (start: Double, length: Double)? {
        guard let clips = tracks.first(where: { $0.id == track })?.clips, !clips.contains(where: { $0.start <= time && time < $0.end }) else { return nil }
        let bar = tempoMap.barStart(at: time)
        let start = max(bar, clips.map(\.end).filter { $0 <= time }.max() ?? 0)
        let next = clips.map(\.start).filter { $0 > time }.min() ?? .infinity
        return (start, min(length, next - start))
    }

    /// Another tempo at the beginning. Notes stay in their bars, and so do
    /// clips that follow the tempo and, with these, the sections, chords and lyrics.
    /// Other audio stays where it is.
    public mutating func setTempo(_ new: Tempo) { keepingBars { $0.tempo = new } }

    /// Moves all audio, with its automation, so that a bar begins at a time
    /// where one begins in the music. Notes are in their bars already.
    public mutating func alignAudio(barAt time: Double) {
        let map = tempoMap, bar = map.tempo(at: time).bar, late = time - map.barStart(at: time)
        // Nobody hears less, and the song would have to begin a bar later.
        guard late > 0.02, bar - late > 0.02 else { return }
        moveAudio(by: -late)
    }

    /// Moves all audio by so many beats; the first beat of its bars becomes
    /// another one.
    public mutating func moveAudio(beats: Int) {
        if !shiftBars(by: beats) { moveAudio(by: Double(beats) * tempo.beat) }
    }

    /// At the beginning it goes on to the next bar, and with a whole empty bar
    /// back to the one before.
    mutating func moveAudio(by seconds: Double) {
        let audio = tracks.indices.filter { tracks[$0].instrument == nil }
        guard let first = audio.flatMap({ tracks[$0].clips.map(\.start) }).min() else { return }
        var seconds = seconds
        if first + seconds < -0.000_1 {
            seconds += tempo.bar
        } else if seconds > 0, first < tempo.bar, first + seconds >= tempo.bar - 0.000_1 {
            seconds -= tempo.bar
        }
        for row in audio {
            for index in tracks[row].clips.indices { tracks[row].clips[index].start = max(0, tracks[row].clips[index].start + seconds) }
            tracks[row].moveAutomation(by: seconds)
        }
        for index in buses.indices { buses[index].moveAutomation(by: seconds) }
        master.moveAutomation(by: seconds)
        // What is seen stays with what is heard.
        video = video?.arranged([(part: max(0, -seconds)..<Double.infinity, shift: seconds)])
        // They are in the bars of the notes already.
        if !hasNotes {
            for index in sections.indices { sections[index].start = max(0, sections[index].start + seconds) }
            moveChords(by: seconds)
            mapLyrics { max(0, $0 + seconds) }
            mapRemarks { max(0, $0 + seconds) }
        }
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

    mutating func addBus(_ bus: Track) {
        if !strips.contains(where: { $0.id == bus.id }) { buses.append(bus) }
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

    /// Moves a track up (-1) or down (1), also past the row of a folder.
    public mutating func moveTrack(_ id: UUID, by places: Int) {
        let rows = TrackRows(self).rows
        guard let index = tracks.firstIndex(where: { $0.id == id }), let row = rows.firstIndex(of: .track(index)) else { return }
        moveRow(row, to: min(max(0, row + places + (places > 0 ? 1 : 0)), rows.count))
    }

    /// Puts the stems of a file on new tracks below the track. Every clip of
    /// that file there gets the same clip of each stem, and is muted itself,
    /// so that the song sounds as before. They get a folder, if they are not in
    /// one with the track.
    public mutating func addStems(_ stems: [(name: String, file: AudioFile)], of file: UUID, below track: UUID, folder: String? = nil) {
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
                clip.length = min(clip.length, stem.file.length / clip.speed - clip.offset)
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
        insert(new, below: index)
        if let folder, song.folder == nil { addFolder(named: folder, of: Set(new.map(\.id))) }
    }

    // MARK: - Clips

    /// How far clips can move together: not before the beginning, and not
    /// beyond the first or the last track.
    public func possibleMove(of ids: Set<UUID>, by seconds: Double, tracks places: Int) -> (seconds: Double, tracks: Int) {
        let rows = tracks.indices.filter { row in tracks[row].clips.contains { ids.contains($0.id) } }
        guard let top = rows.first, let bottom = rows.last else { return (0, 0) }
        let first = clips.filter { ids.contains($0.id) }.map(\.start).min() ?? 0
        // Notes only go to tracks with an instrument, and audio to others; and
        // nothing goes where it would not be seen.
        func takes(_ row: Int, from old: Int) -> Bool {
            (tracks[row].instrument == nil) == (tracks[old].instrument == nil) && folder(ofTrack: tracks[row].id)?.isClosed != true
        }
        var places = min(max(places, -top), tracks.count - 1 - bottom)
        while places != 0, !rows.allSatisfy({ takes($0 + places, from: $0) }) {
            places -= places.signum()
        }
        return (max(seconds, -first), places)
    }

    /// Moves clips in time and to other tracks, all by the same distance.
    /// What lies under them at their new place is cut away.
    public mutating func moveClips(_ ids: Set<UUID>, by seconds: Double, tracks places: Int) {
        let rows = tracks.indices.filter { row in tracks[row].clips.contains { ids.contains($0.id) } }
        let (shift, down) = possibleMove(of: ids, by: seconds, tracks: places)
        let moved = rows.map { row in tracks[row].clips.filter { ids.contains($0.id) } }
        let first = moved.joined().map(\.start).min() ?? 0
        for row in rows { tracks[row].clips.removeAll { ids.contains($0.id) } }
        for (row, clips) in zip(rows, moved) {
            for clip in clips { place(carried(clip, with: first, by: shift), on: row + down) }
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
        updateClips(ids) { if !$0.hasNotes { $0.gain = min(max(Clip.gainRange.lowerBound, gain($0)), Clip.gainRange.upperBound) } }
    }

    mutating func updateClips(_ ids: Set<UUID>, _ change: (inout Clip) -> Void) {
        for row in tracks.indices {
            for index in tracks[row].clips.indices where ids.contains(tracks[row].clips[index].id) { change(&tracks[row].clips[index]) }
        }
    }

    public func trimmed(_ clip: Clip, _ edge: TimelineMath.TrimEdge, to time: Double) -> (start: Double, offset: Double, length: Double) {
        // Notes have room before and behind them, so that both edges of
        // their clip can go outwards.
        let room = clip.hasNotes ? 100_000.0 : 0
        let length = clip.file.map { file($0).map { $0.length / clip.speed } ?? clip.offset + clip.length } ?? 2 * room
        let (start, offset, new) = TimelineMath.trimmed(
            start: clip.start, offset: clip.offset + room, length: clip.length, fileLength: length, edge: edge, to: time,
            minLength: Self.shortestClip)
        return (start, offset - room, new)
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
                let copy = carried(clip.copy(), with: start, by: end - start)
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

    /// For the AI: only the clips of one track, as they sound before its
    /// effects.
    public func dry(_ track: UUID) -> Project { dry([track]) }

    /// The same with some more.
    public func dry(_ wanted: Set<UUID>) -> Project {
        var project = self
        for row in project.tracks.indices {
            if wanted.contains(project.tracks[row].id) { project.tracks[row].open() } else { (project.tracks[row].mute, project.tracks[row].solo) = (true, false) }
        }
        for row in project.buses.indices { (project.buses[row].mute, project.buses[row].solo) = (true, false) }
        project.master.open()
        return project
    }

    /// For the AI: what is heard, without one track.
    public func without(_ track: UUID) -> Project {
        var project = self
        project.update(track: track) { ($0.mute, $0.solo) = (true, false) }
        return project
    }

    /// Puts a clip on a track and cuts away what is under it.
    mutating func place(_ clip: Clip, on row: Int) {
        clear(clip.start..<max(clip.start, clip.end), on: row)
        tracks[row].clips.append(clip)
        tracks[row].clips.sort { $0.start < $1.start }
    }

    /// Leaves nothing in a part of a track.
    mutating func clear(_ part: Range<Double>, on row: Int) {
        for clip in tracks[row].clips where clip.start < part.upperBound && part.lowerBound < clip.end {
            cut(clip, on: row, from: part.lowerBound, to: part.upperBound)
        }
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

    /// Takes back a gesture that is going on as if it had never been. Returns
    /// the project before it.
    public mutating func cancel(gesture: String) -> Project? {
        guard gesture == self.gesture else { return nil }
        self.gesture = nil
        return past.popLast()
    }

    /// Changes what is not a step of the user, such as where the files are.
    public mutating func forAll(_ change: (Project) -> Project) { (past, future) = (past.map(change), future.map(change)) }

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
