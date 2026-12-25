// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A project to begin with: tracks, effects and buses as they are usual for a
/// kind of music, and where it helps a rhythm. Its settings are those that
/// can be chosen in the windows of the effects.
public struct ProjectTemplate: Identifiable, Sendable {
    public let id: String
    public let name: String
    /// What is in it, in one line.
    public let about: String
    /// The name of an SF Symbol.
    public let symbol: String
    private let build: @Sendable (inout Project) -> Void

    /// A new one each time, so that two projects have nothing in common.
    public var project: Project {
        var project = Project()
        build(&project)
        return project
    }

    public static var all: [ProjectTemplate] {
        [
            ProjectTemplate(id: "song", name: L("Şarkı kaydı"), about: L("Vokal ve gitar, ortak bir yankı"), symbol: "music.mic") { project in
                let voice = project.voice(L("Vokal"), channel: 0)
                let guitar = project.audio(L("Akustik gitar"), channel: 1, [("eq", L("Akustik gitar")), ("compressor", L("Tüm şarkı, hafifçe"))])
                project.echo([(voice, -14), (guitar, -18)])
                project.safeMaster()
            },
            ProjectTemplate(id: "band", name: L("Grup kaydı"), about: L("Davul, bas, iki gitar, klavye ve vokal"), symbol: "guitars") { project in
                let drums = project.audio(L("Davul"), channel: 0, channels: 2, [("compressor", L("Davul"))])
                _ = project.audio(L("Bas gitar"), channel: 2, [("eq", L("Bas gitar")), ("compressor", L("Bas gitar"))])
                let left = project.audio(L("Gitar 1"), channel: 3, [("gate", L("Gitar uğultusu")), ("amp", L("Hafif kırık (crunch)"))], pan: -0.4)
                let right = project.audio(L("Gitar 2"), channel: 4, [("gate", L("Gitar uğultusu")), ("amp", L("Temiz"))], pan: 0.4)
                let keys = project.player(L("Klavye"), "electric-piano", volume: -6)
                let voice = project.voice(L("Vokal"), channel: 5)
                project.echo([(drums, -22), (left, -20), (right, -20), (keys, -18), (voice, -14)])
                project.safeMaster()
            },
            ProjectTemplate(id: "beat", name: L("Beat"), about: L("Çalan bir davul ritmi, bas, akorlar ve melodi"), symbol: "square.grid.3x3.fill") { project in
                project.setTempo(Tempo(bpm: 90))
                let drums = project.rhythm(L("Davul"), "hip-hop")
                let bass = project.player(L("Bas"), "sub-bass", volume: -4)
                project.add("ducker", L("Kick'e yer aç"), to: bass, key: drums)
                let chords = project.player(L("Akorlar"), "electric-piano", volume: -8)
                let tune = project.player(L("Melodi"), "pluck", volume: -8)
                project.add("delay", L("Sağa sola"), to: tune)
                project.echo([(chords, -14), (tune, -16)])
                project.safeMaster()
            },
            ProjectTemplate(id: "turkish", name: L("Türk müziği"), about: L("Hicaz makamı, düyek usulü, saz ve vokal"), symbol: "music.quarternote.3") { project in
                let rhythm = project.rhythm(L("Ritim"), "duyek")
                if let hicaz = Makam.all.first(where: { $0.id == "hicaz" }) { project.intonation = Intonation(hicaz, tonic: hicaz.written) }
                let saz = project.audio(L("Saz"), channel: 1, [("eq", L("Akustik gitar"))])
                let strings = project.player(L("Yaylılar"), "strings", volume: -10)
                let voice = project.voice(L("Vokal"), channel: 0)
                project.echo([(rhythm, -20), (saz, -18), (strings, -16), (voice, -14)])
                project.safeMaster()
            },
            ProjectTemplate(id: "podcast", name: L("Podcast"), about: L("İki konuşmacı; onlar konuşurken müzik kısılır"), symbol: "person.2.wave.2") { project in
                let speakers = [L("Konuşmacı 1"), L("Konuşmacı 2")].enumerated().map { project.voice($1, channel: $0) }
                let music = project.audio(L("Müzik"), channel: 0, channels: 2, [])
                project.update(track: music) { $0.volume = -8 }
                for speaker in speakers { project.add("ducker", L("Radyo: konuşmacı müziği bastırsın"), to: music, key: speaker) }
                project.add("limiter", L("Tüm şarkı, hafifçe"), to: Project.masterID)
            },
        ]
    }
}

private extension Project {
    mutating func add(_ kind: String, _ preset: String, to strip: UUID, key: UUID? = nil) {
        let plugin = "Gumusay:" + kind
        var effect = Effect(plugin: plugin, name: Plugin.name(ofBuiltIn: plugin) ?? "")
        effect.state = EffectSettings.presets(of: plugin).first { $0.name == preset }?.text ?? ""
        effect.key = key
        update(track: strip) { $0.effects.append(effect) }
    }

    /// A track that records these channels of the input.
    mutating func audio(_ name: String, channel: Int, channels: Int = 1, _ effects: [(kind: String, preset: String)], pan: Double = 0) -> UUID {
        var track = Track(name: name)
        track.input = Input(channel: channel, channels: channels)
        track.pan = pan
        tracks.append(track)
        for effect in effects { add(effect.kind, effect.preset, to: track.id) }
        return track.id
    }

    mutating func voice(_ name: String, channel: Int) -> UUID {
        audio(name, channel: channel, [("eq", L("Vokal: açık ve net")), ("compressor", L("Vokal")), ("de-esser", L("Kadın vokal"))])
    }

    mutating func player(_ name: String, _ kind: String, volume: Double) -> UUID {
        let plugin = "Gumusay:" + kind
        let track = addTrack(name: name, instrument: Effect(plugin: plugin, name: Plugin.name(ofBuiltIn: plugin) ?? ""))
        update(track: track) { $0.volume = volume }
        return track
    }

    /// Eight bars of a rhythm, in its signature.
    mutating func rhythm(_ name: String, _ id: String) -> UUID {
        guard let rhythm = Rhythm.all.first(where: { $0.id == id }) else { return player(name, "drums", volume: 0) }
        setTempo(Tempo(bpm: tempo.bpm, beats: rhythm.beats, unit: rhythm.unit))
        let track = player(name, rhythm.kit.rawValue, volume: -4)
        if let clip = addClip(on: track, start: 0, length: tempoMap.start(ofBar: 8)) { fill(clip, with: rhythm) }
        return track
    }

    /// One room for all of them.
    mutating func echo(_ sends: [(track: UUID, level: Double)]) {
        let bus = addBus(name: L("Yankı"))
        add("reverb", L("Bus için (yalnızca yankı)"), to: bus)
        for send in sends { setSend(from: send.track, to: bus, send.level) }
    }

    mutating func safeMaster() { add("limiter", L("Yalnızca güvenlik"), to: Self.masterID) }
}

public extension Project {
    /// The same tracks, effects and buses without the music, to begin another
    /// song with.
    var asTemplate: Project {
        var project = self
        for id in project.strips.map(\.id) {
            project.update(track: id) { strip in
                (strip.clips, strip.frozen) = ([], nil)
                strip.removeAllAutomation()
                strip.solo = false
            }
        }
        (project.tempoChanges, project.sections, project.chords, project.lyrics) = ([], [], [], [])
        (project.loop, project.key, project.video) = (nil, nil, nil)
        project.remarks = []
        // The artist and the genre stay.
        (project.details.title, project.details.album, project.details.year, project.details.cover) = ("", "", "", nil)
        return project.withFiles(\.path)
    }
}

/// The templates that somebody made: projects in a folder of the app.
public struct TemplateStore: Sendable {
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    /// By name.
    public var all: [ProjectPackage] {
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return found.filter { $0.pathExtension == ProjectPackage.fileExtension }.map(ProjectPackage.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// What of a name can be that of a file.
    public static func fileName(_ name: String) -> String {
        let parts = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters))
        let text = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return String(text.prefix(80))
    }

    /// One of the same name is replaced. `current` is where the project is
    /// saved, for sounds whose original is gone.
    public func save(_ project: Project, named name: String, current: ProjectPackage?) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = ProjectPackage(url: folder.appending(path: "\(Self.fileName(name)).\(ProjectPackage.fileExtension)"))
        // Its samples may be those of the one that is replaced.
        try file.write(project.asTemplate, current: current ?? file)
    }
}
