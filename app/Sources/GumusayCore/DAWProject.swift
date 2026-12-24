// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// The project as other music programs exchange it: DAWproject 1.0, which
/// Cubase, Studio One and Bitwig read and write
/// (https://github.com/bitwig/dawproject). This is the part in XML;
/// `DAWProjectFile` packs it together with the audio.
public enum DAWProject {
    /// An audio file as a clip needs it. The format has no level for clips,
    /// so a clip with one gets a copy of its own.
    public struct Use: Hashable, Sendable {
        public let file: UUID
        public let gain: Double
    }

    public struct Audio: Sendable {
        /// Within the package.
        public var path: String
        public var channels, rate: Int
        /// In seconds.
        public var length: Double

        public init(path: String, channels: Int, rate: Int, length: Double) {
            (self.path, self.channels, self.rate, self.length) = (path, channels, rate, length)
        }
    }

    // MARK: Writing

    /// What `xml` needs.
    public static func uses(of project: Project) -> Set<Use> {
        Set(project.clips.compactMap { clip in clip.file.map { Use(file: $0, gain: clip.gain) } })
    }

    public static func metadata(title: String) -> String {
        XML.header + XML("MetaData", [], [XML("Title", text: title)]).text() + "\n"
    }

    /// `presets` are the settings of the plug-ins in the format of their kind,
    /// by effect. In the package they are in the folder "plugins".
    public static func xml(_ project: Project, version: String, audio: [Use: Audio], presets: [UUID: Data] = [:]) -> String {
        let map = project.tempoMap
        func beats(_ seconds: Double) -> String { number(map.quarters(at: seconds)) }
        var count = 0
        func id() -> String { count += 1; return "id\(count)" }
        func real(_ name: String, _ id: String, _ value: Double, unit: String, _ range: ClosedRange<Double>) -> XML {
            XML(name, [("max", number(range.upperBound)), ("min", number(range.lowerBound)), ("unit", unit), ("value", number(value)), ("id", id), ("name", name)])
        }
        func volume(_ db: Double, _ id: String) -> XML { real("Volume", id, amplitude(db), unit: "linear", 0...2) }

        struct Names { let track, channel, volume, pan: String }
        var names: [UUID: Names] = [:]
        for strip in project.strips { names[strip.id] = Names(track: id(), channel: id(), volume: id(), pan: id()) }
        let master = names[Project.masterID]!

        func device(_ effect: Project.Effect, role: String) -> XML? {
            guard let device = Device(plugin: effect.plugin, preset: presets[effect.id]) else { return nil }
            var content = [XML("Enabled", [("value", String(effect.on)), ("id", id()), ("name", "On/Off")])]
            if let path = path(ofPreset: effect, presets) { content.append(XML("State", [("path", path)])) }
            let settings = EffectSettings(presets[effect.id].map { String(decoding: $0, as: UTF8.self) } ?? effect.state)
            let standard = StandardEffect(device.kind, settings)
            content += standard.bands.map { band in
                XML("Band", [("type", band.type)] + (band.type.hasSuffix("Pass") ? [("order", "2")] : []),
                    band.values.map { real($0.name, id(), $0.value, unit: $0.unit, $0.range) }
                        + [XML("Enabled", [("value", String(band.on)), ("id", id()), ("name", "On/Off")])])
            }
            content += standard.values.map { real($0.name, id(), $0.value, unit: $0.unit, $0.range) }
            return XML(device.kind.rawValue, [("deviceID", device.id), ("deviceName", effect.name), ("deviceRole", role), ("loaded", "true"),
                                              ("id", id()), ("name", effect.name)], content)
        }

        func track(_ strip: Project.Track, content: String, role: String, to destination: String? = nil) -> XML {
            let name = names[strip.id]!
            let devices = (strip.instrument.map { [device($0, role: "instrument")] } ?? []) + strip.effects.map { device($0, role: "audioFX") }
            var channel = devices.contains { $0 != nil } ? [XML("Devices", [], devices.compactMap { $0 })] : []
            channel += [
                XML("Mute", [("value", String(strip.mute)), ("id", id()), ("name", "Mute")]),
                real("Pan", name.pan, (strip.pan + 1) / 2, unit: "normalized", 0...1),
            ]
            let sends = strip.sends.compactMap { send in
                names[send.bus].map { XML("Send", [("destination", $0.channel), ("type", "post"), ("id", id())], [volume(send.level, id())]) }
            }
            if !sends.isEmpty { channel.append(XML("Sends", [], sends)) }
            channel.append(volume(strip.volume, name.volume))
            var about = [("audioChannels", "2"), ("role", role), ("solo", String(strip.solo)), ("id", name.channel)]
            if role != "master" { about.append(("destination", destination ?? master.channel)) }
            return XML("Track", [("contentType", content), ("loaded", "true"), ("id", name.track), ("name", strip.name)], [XML("Channel", about, channel)])
        }

        func clip(_ clip: Project.Clip, on track: Project.Track) -> XML? {
            var about = [("time", beats(clip.start)), ("duration", number(map.quarters(at: clip.end) - map.quarters(at: clip.start))), ("name", track.name), ("enable", String(!clip.mute))]
            guard let file = clip.file else {
                about += [("contentTimeUnit", "beats"), ("playStart", number(map.quarters(at: clip.start) - map.quarters(at: clip.start - clip.offset)))]
                let notes = XML("Notes", [("id", id())], clip.notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }.map { note in
                    let velocity = number(Double(note.velocity) / 127)
                    return XML("Note", [("time", number(note.start)), ("duration", number(note.length)), ("channel", "0"), ("key", String(note.pitch)),
                                        ("vel", velocity), ("rel", velocity)])
                })
                let kinds = Set(clip.controls.map(\.kind)).sorted { $0.rawValue < $1.rawValue }
                return XML("Clip", about, [kinds.isEmpty ? notes : XML("Lanes", [("id", id())], [notes] + kinds.map { kind in
                    let isBend = kind == .bend
                    return XML("Points", [("unit", "normalized"), ("id", id())], [
                        XML("Target", [("expression", isBend ? "pitchBend" : "channelController"), ("channel", "0")] + (isBend ? [] : [("controller", String(kind.rawValue))])),
                    ] + clip.controls.filter { $0.kind == kind }.map {
                        XML("RealPoint", [("time", number($0.time)), ("value", number(Double($0.value) / Double(kind.highest))), ("interpolation", "hold")])
                    })
                })])
            }
            guard let audio = audio[Use(file: file, gain: clip.gain)] else { return nil }
            about += [("contentTimeUnit", "seconds"), ("playStart", number(clip.offset)),
                      ("fadeTimeUnit", "seconds"), ("fadeInTime", number(clip.fadeIn)), ("fadeOutTime", number(clip.fadeOut))]
            return XML("Clip", about, [XML("Audio", [
                ("channels", String(audio.channels)), ("duration", number(audio.length)), ("sampleRate", String(audio.rate)), ("id", id()),
            ], [XML("File", [("path", audio.path)])])])
        }

        func points(_ automation: Automation, _ names: Names) -> XML? {
            let target: String, unit: String, value: (Double) -> Double
            switch automation.target {
            case .volume: (target, unit, value) = (names.volume, "linear", { amplitude(Automation.level($0)) })
            case .pan: (target, unit, value) = (names.pan, "normalized", { $0 })
            case .effect: return nil
            }
            var points: [XML] = []
            func add(_ time: Double, _ position: Double) {
                points.append(XML("RealPoint", [("time", beats(time)), ("value", number(value(position))), ("interpolation", "linear")]))
            }
            for (index, point) in automation.points.enumerated() {
                // A straight line here is a curve for others.
                if index > 0, automation.target == .volume, case let last = automation.points[index - 1], point.time > last.time {
                    let pieces = Int((abs(point.value - last.value) * 16).rounded(.up))
                    for piece in stride(from: 1, to: pieces, by: 1) {
                        let share = Double(piece) / Double(pieces)
                        add(last.time + share * (point.time - last.time), last.value + share * (point.value - last.value))
                    }
                }
                add(point.time, point.value)
            }
            return XML("Points", [("unit", unit), ("id", id())], [XML("Target", [("parameter", target)])] + points)
        }

        // A folder is a group there, through which its tracks go as they are.
        var structure: [XML] = []
        for (index, strip) in project.tracks.enumerated() {
            let content = strip.instrument == nil ? "audio" : "notes"
            guard let folder = strip.folder.flatMap({ project.folder($0) }) else {
                structure.append(track(strip, content: content, role: "regular"))
                continue
            }
            let inside = project.tracks(in: folder.id)
            guard index == inside.lowerBound else { continue }
            let channel = id()
            let group = XML("Channel", [("audioChannels", "2"), ("role", "master"), ("solo", "false"), ("id", channel), ("destination", master.channel)], [
                XML("Mute", [("value", "false"), ("id", id()), ("name", "Mute")]), real("Pan", id(), 0.5, unit: "normalized", 0...1), volume(0, id()),
            ])
            let tracks = project.tracks[inside].map { track($0, content: $0.instrument == nil ? "audio" : "notes", role: "regular", to: channel) }
            structure.append(XML("Track", [("contentType", "tracks"), ("loaded", "true"), ("id", id()), ("name", folder.name)], [group] + tracks))
        }
        structure += project.buses.map { track($0, content: "audio", role: "effect") } + [track(project.master, content: "audio notes", role: "master")]
        let lanes = project.strips.map { strip in
            let name = names[strip.id]!
            return XML("Lanes", [("track", name.track), ("id", id())],
                       [XML("Clips", [("id", id())], strip.clips.compactMap { clip($0, on: strip) })] + strip.automation.compactMap { points($0, name) })
        }
        let tempoID = id(), signatureID = id()
        let changes = map.isConstant ? [] : [
            XML("TempoAutomation", [("timeUnit", "beats"), ("unit", "bpm"), ("id", id())], [XML("Target", [("parameter", tempoID)])] + map.parts.map {
                XML("RealPoint", [("time", number($0.quarter)), ("value", number($0.tempo.bpm)), ("interpolation", "hold")])
            }),
            XML("TimeSignatureAutomation", [("timeUnit", "beats"), ("id", id())], [XML("Target", [("parameter", signatureID)])] + map.parts.map {
                XML("TimeSignaturePoint", [("time", number($0.quarter)), ("numerator", String($0.tempo.beats)), ("denominator", String($0.tempo.unit))])
            }),
        ]
        return XML.header + XML("Project", [("version", "1.0")], [
            XML("Application", [("name", "Gümüşay"), ("version", version)]),
            XML("Transport", [], [
                real("Tempo", tempoID, project.tempo.bpm, unit: "bpm", Tempo.range),
                XML("TimeSignature", [("denominator", String(project.tempo.unit)), ("numerator", String(project.tempo.beats)), ("id", signatureID)]),
            ]),
            XML("Structure", [], structure),
            XML("Arrangement", [("id", id())], [XML("Lanes", [("timeUnit", "beats"), ("id", id())], lanes)] + (project.sections.isEmpty ? [] : [
                XML("Markers", [("timeUnit", "beats"), ("id", id())], project.sections.map {
                    XML("Marker", [("time", beats($0.start)), ("name", $0.name)])
                }),
            ]) + changes),
            XML("Scenes"),
        ]).text() + "\n"
    }

    private static func amplitude(_ db: Double) -> Double { db <= Project.silence ? 0 : pow(10, db / 20) }
    private static func level(_ amplitude: Double) -> Double { amplitude > 0 ? min(max(Project.silence, 20 * log10(amplitude)), Project.loudest) : Project.silence }

    private static func number(_ value: Double) -> String {
        let text = String(format: "%.9f", locale: Locale(identifier: "en_US_POSIX"), value)
        return text.hasPrefix("-0.000000000") ? "0.000000000" : text
    }

    /// Where the settings of a plug-in are in the package; nil without any.
    static func path(ofPreset effect: Project.Effect, _ presets: [UUID: Data]) -> String? {
        guard let preset = presets[effect.id], let device = Device(plugin: effect.plugin, preset: preset), device.kind != .builtIn || Plugin.isOwn(effect.plugin) else { return nil }
        return "plugins/\(effect.id.uuidString).\(device.kind.fileExtension)"
    }

    // MARK: Reading

    /// What a project had that Gümüşay cannot take over.
    public enum Loss: CaseIterable, Sendable {
        case effects, tempoChanges, stretchedClips, files
    }

    public struct Imported: Sendable {
        public var project = Project()
        public var losses: Set<Loss> = []
        /// The names of the effects and instruments that are not there.
        public var missing: [String] = []
    }

    public struct Unreadable: Error {}

    /// `audio` puts a file of the package, or one elsewhere on the disk, where
    /// the project can use it; nil if it cannot be read. `instrument` plays
    /// the notes of a track whose own instrument is not there. `plugins` are
    /// those of this Mac, and `preset` reads the settings of one.
    public static func read(_ data: Data, plugins: [Plugin] = [], instrument: @escaping (String) -> Project.Effect,
                            preset: @escaping (_ path: String) -> Data? = { _ in nil },
                            audio: @escaping (_ path: String, _ external: Bool) -> (path: String, length: Double)?) throws -> Imported {
        guard let root = ParsedXML.read(data), root.name == "Project" else { throw Unreadable() }
        return Reader(root, plugins: plugins, instrument: instrument, preset: preset, audio: audio).imported()
    }
}

/// To write XML.
private struct XML {
    static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private let start, name: String
    private let content: String?
    private let children: [XML]

    init(_ name: String, _ attributes: [(String, String)] = [], _ children: [XML] = [], text: String? = nil) {
        self.name = name
        start = name + attributes.map { " \($0.0)=\"\(Self.escaped($0.1))\"" }.joined()
        content = text.map(Self.escaped)
        self.children = children
    }

    func text(_ indent: String = "") -> String {
        if let content { return "\(indent)<\(start)>\(content)</\(name)>" }
        if children.isEmpty { return "\(indent)<\(start)/>" }
        return "\(indent)<\(start)>\n" + children.map { $0.text(indent + "  ") + "\n" }.joined() + "\(indent)</\(name)>"
    }

    private static func escaped(_ text: String) -> String {
        var result = ""
        for character in text.unicodeScalars {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case _ where character.value < 32 || character.value == 0xFFFE || character.value == 0xFFFF: result += " " // not allowed in XML
            default: result.unicodeScalars.append(character)
            }
        }
        return result
    }
}

/// An element of an XML file that was read.
final class ParsedXML {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [ParsedXML] = []
    /// What stands between the tags, but not in the children.
    fileprivate(set) var text = ""

    init(_ name: String, _ attributes: [String: String]) { (self.name, self.attributes) = (name, attributes) }

    subscript(_ name: String) -> ParsedXML? { children.first { $0.name == name } }
    func number(_ name: String) -> Double? { attributes[name].flatMap(Double.init).flatMap { abs($0) < 1e9 ? $0 : nil } } // no other one makes sense

    static func read(_ data: Data) -> ParsedXML? {
        final class Builder: NSObject, XMLParserDelegate {
            var open = [ParsedXML("", [:])]

            func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
                let element = ParsedXML(name, attributes)
                open[open.count - 1].children.append(element)
                open.append(element)
                if open.count > 200 { parser.abortParsing() }
            }

            func parser(_ parser: XMLParser, foundCharacters text: String) { open[open.count - 1].text += text }

            func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { open.removeLast() }
        }
        let builder = Builder(), parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        return parser.parse() ? builder.open[0].children.first : nil
    }
}

private final class Reader {
    private let root: ParsedXML
    private let plugins: [Plugin]
    private let instrument: (String) -> Project.Effect
    private let preset: (String) -> Data?
    private let audio: (String, Bool) -> (path: String, length: Double)?
    private var result = DAWProject.Imported()
    private let quarter: Double

    /// A track of the file with what it plays.
    private struct Source {
        let track, channel: ParsedXML?
        /// The outermost group that it is in.
        var group: Int?
        var clips: [Project.Clip] = []
        var automation: [Automation] = []
    }

    private var sources: [Source] = []
    /// By the names in the file.
    private var trackIndex: [String: Int] = [:]
    private var channels: [String: ParsedXML] = [:]
    private var parameters: [String: (source: Int, target: Automation.Target, unit: String?)] = [:]
    private var files: [String: Project.AudioFile] = [:]
    private var missing: Set<String> = []

    init(_ root: ParsedXML, plugins: [Plugin], instrument: @escaping (String) -> Project.Effect, preset: @escaping (String) -> Data?,
         audio: @escaping (String, Bool) -> (path: String, length: Double)?) {
        (self.root, self.plugins, self.instrument, self.preset, self.audio) = (root, plugins, instrument, preset, audio)
        let transport = root["Transport"], signature = transport?["TimeSignature"]
        let first = root["Arrangement"]?["TempoAutomation"]?.children.first { $0.name == "RealPoint" }
        result.project.tempo = Tempo(bpm: transport?["Tempo"]?.number("value") ?? first?.number("value") ?? 120,
                                     beats: Int(signature?.number("numerator") ?? 4), unit: Int(signature?.number("denominator") ?? 4))
        quarter = result.project.tempo.quarter
    }

    func imported() -> DAWProject.Imported {
        for element in root["Structure"]?.children ?? [] { addTracks(element) }
        if let arrangement = root["Arrangement"] {
            if let lanes = arrangement["Lanes"] { readLane(lanes, unit: .beats, source: nil) }
            if let markers = arrangement["Markers"] {
                let second = markers.attributes["timeUnit"] == "seconds" ? 1 : quarter
                for marker in markers.children where marker.name == "Marker" {
                    guard let time = marker.number("time"), time >= 0 else { continue }
                    result.project.addSection(marker.attributes["name"].flatMap { $0.isEmpty ? nil : $0 }, at: time * second)
                }
            }
        }
        makeTracks()
        if let arrangement = root["Arrangement"] { readTempo(arrangement) }
        return result
    }

    /// Up to here everything is as if the tempo was that of the beginning.
    private func readTempo(_ arrangement: ParsedXML) {
        var points: [(time: Double, bpm: Double?, signature: (Int, Int)?)] = [], ramps = false, last: (value: Double, isHeld: Bool)?
        if let automation = arrangement["TempoAutomation"] {
            let size = length(of: unit(of: automation, else: .beats)) / quarter
            for point in automation.children where point.name == "RealPoint" {
                guard let time = point.number("time"), let value = point.number("value"), Tempo.range.contains(value) else { continue }
                if let last, !last.isHeld, last.value != value { ramps = true }
                last = (value, point.attributes["interpolation"] != "linear")
                points.append((time * size, value, nil))
            }
        }
        if let automation = arrangement["TimeSignatureAutomation"] {
            let size = length(of: unit(of: automation, else: .beats)) / quarter
            for point in automation.children where point.name == "TimeSignaturePoint" {
                guard let time = point.number("time"), let beats = point.number("numerator"), let unit = point.number("denominator") else { continue }
                points.append((time * size, nil, (Int(beats), Int(unit))))
            }
        }
        var found = TempoCollector(result.project.tempo)
        // At one time the signature first, because the bars go by it.
        for point in points.sorted(by: { ($0.time, $0.bpm == nil ? 0 : 1) < ($1.time, $1.bpm == nil ? 0 : 1) }) {
            found.add(at: point.time, bpm: point.bpm, signature: point.signature.map { (beats: $0.0, unit: $0.1) })
        }
        if ramps || !found.isExact { result.losses.insert(.tempoChanges) }
        // What is not in beats is right already, but only with one tempo.
        if !found.changes.isEmpty, arrangement["Lanes"].map({ unit(of: $0, else: .beats) }) == .seconds {
            result.losses.insert(.tempoChanges)
            return
        }
        result.project.keepingBars(movingAudio: true) { ($0.tempo, $0.tempoChanges) = (found.tempo, found.changes) }
    }

    // MARK: Tracks

    private func addTracks(_ element: ParsedXML, in group: Int? = nil) {
        let channel = element.name == "Channel" ? element : element["Channel"]
        guard element.name == "Track" || element.name == "Channel" else { return }
        let index = sources.count
        sources.append(Source(track: element.name == "Track" ? element : nil, channel: channel, group: group))
        if let id = element.attributes["id"] { trackIndex[id] = index }
        if let channel {
            if let id = channel.attributes["id"] { channels[id] = channel }
            if let volume = channel["Volume"], let id = volume.attributes["id"] { parameters[id] = (index, .volume, volume.attributes["unit"]) }
            if let pan = channel["Pan"], let id = pan.attributes["id"] { parameters[id] = (index, .pan, pan.attributes["unit"]) }
        }
        for child in element.children where child.name == "Track" { addTracks(child, in: group ?? index) }
    }

    private func level(_ volume: ParsedXML?) -> Double {
        guard let volume, let value = volume.number("value") else { return 0 }
        return Self.level(value, unit: volume.attributes["unit"])
    }

    private static func level(_ value: Double, unit: String?) -> Double {
        let db = unit == "decibel" ? value : value > 0 ? 20 * log10(value) : Project.silence
        return min(max(Project.silence, db), Project.loudest)
    }

    private static func pan(_ value: Double, unit: String?) -> Double {
        let pan = switch unit {
        case "linear": value
        case "percent": value / 100
        default: value * 2 - 1
        }
        return min(max(-1, pan), 1)
    }

    private func standard(_ element: ParsedXML) -> DAWProject.StandardEffect {
        func values(_ element: ParsedXML) -> [DAWProject.StandardEffect.Value] {
            element.children.compactMap { child in
                child.number("value").map { .init(name: child.name, value: $0, unit: child.attributes["unit"] ?? "linear") }
            }
        }
        return .init(bands: element.children.filter { $0.name == "Band" }.map { band in
            .init(type: band.attributes["type"] ?? "", on: band["Enabled"]?.attributes["value"] != "false", values: values(band))
        }, values: values(element))
    }

    /// The effects and instruments of a channel that are on this Mac.
    private func devices(_ channel: ParsedXML?) -> (instrument: Project.Effect?, effects: [Project.Effect]) {
        var instrument: Project.Effect?, effects: [Project.Effect] = []
        for element in channel?["Devices"]?.children ?? [] {
            let name = element.attributes["deviceName"] ?? element.attributes["name"] ?? element.name
            var settings = element["State"]?.attributes["path"].flatMap(preset)
            let device = DAWProject.Device(element: element.name, id: element.attributes["deviceID"], preset: settings)
            // The state of an equalizer of another program says us nothing, but the format does.
            if let device, let own = device.kind.own, settings == nil || device.id != own {
                let (known, complete) = standard(element).settings(device.kind)
                settings = Data(known.text.utf8)
                if !complete { result.losses.insert(.effects) }
            }
            guard let plugin = plugins.first(where: { device?.matches($0.identifier) ?? false }) else {
                result.losses.insert(.effects)
                if !result.missing.contains(name) { result.missing.append(name) }
                continue
            }
            var effect = Project.Effect(plugin: plugin.identifier, name: plugin.name, preset: settings)
            effect.on = element["Enabled"]?.attributes["value"] != "false"
            // The format does not say what an effect follows.
            if effect.plugin == Plugin.ducker { result.losses.insert(.effects) }
            if !plugin.isInstrument { effects.append(effect) } else if instrument == nil { instrument = effect }
        }
        return (instrument, effects)
    }

    /// A group lies on the way of its tracks to the master. There is none
    /// here, so its level goes to the tracks.
    private func way(_ channel: ParsedXML?) -> (level: Double, mute: Bool) {
        var level = level(channel?["Volume"]), mute = channel?["Mute"]?.attributes["value"] == "true"
        var next = channel?.attributes["destination"].flatMap { channels[$0] }, steps = 0
        while let group = next, group.attributes["role"] != "master", steps < 32 {
            level += self.level(group["Volume"])
            mute = mute || group["Mute"]?.attributes["value"] == "true"
            next = group.attributes["destination"].flatMap { channels[$0] }
            steps += 1
        }
        return (min(max(Project.silence, level), Project.loudest), mute)
    }

    private func makeTracks() {
        var buses: [String: UUID] = [:] // by their channels
        var made: [(track: UUID, channel: ParsedXML)] = []
        var folders: [Int: UUID] = [:] // by their groups
        let targets = Set(channels.values.flatMap { $0["Sends"]?.children ?? [] }.compactMap { $0.attributes["destination"] })
        for source in sources {
            let name = source.track?.attributes["name"] ?? source.channel?.attributes["name"] ?? ""
            let role = source.channel?.attributes["role"], (level, mute) = way(source.channel)
            let pan = source.channel?["Pan"].flatMap { pan in pan.number("value").map { Self.pan($0, unit: pan.attributes["unit"]) } } ?? 0
            let (own, effects) = devices(source.channel)
            var taken = false
            func shape(_ track: inout Project.Track) {
                (track.volume, track.pan, track.mute) = (level, pan, mute)
                // For a second track they have to be others.
                track.effects = !taken ? effects : effects.map { effect in
                    var copy = Project.Effect(plugin: effect.plugin, name: effect.name)
                    (copy.state, copy.on) = (effect.state, effect.on)
                    return copy
                }
                taken = true
                track.solo = source.channel?.attributes["solo"] == "true"
                for automation in source.automation { track.set(automation) }
            }
            if role == "master" {
                result.project.update(track: Project.masterID, shape)
                continue
            }
            let id = source.channel?.attributes["id"]
            if source.clips.isEmpty, role == "effect" || id.map(targets.contains) ?? false {
                let bus = result.project.addBus(name: name)
                result.project.update(track: bus, shape)
                if let id { buses[id] = bus }
                if let channel = source.channel { made.append((bus, channel)) }
                continue
            }
            let types = source.track?.attributes["contentType"]?.split(separator: " ") ?? []
            let isGroup = types.contains("tracks") || source.track?["Track"] != nil
            if source.clips.isEmpty, isGroup || source.track == nil { continue }
            // Tracks here have either audio or notes.
            let notes = source.clips.filter(\.hasNotes), sound = source.clips.filter { !$0.hasNotes }
            var kinds: [([Project.Clip], Bool)] = []
            if !sound.isEmpty { kinds.append((sound, false)) }
            if !notes.isEmpty { kinds.append((notes, true)) }
            if kinds.isEmpty { kinds.append(([], types.contains("notes") && !types.contains("audio"))) }
            for (clips, hasNotes) in kinds {
                var track = Project.Track(name: name)
                if hasNotes { track.instrument = own ?? instrument(name) }
                shape(&track)
                if let group = source.group {
                    if folders[group] == nil {
                        let folder = Project.Folder(name: sources[group].track?.attributes["name"] ?? "")
                        result.project.folders.append(folder)
                        folders[group] = folder.id
                    }
                    track.folder = folders[group]
                }
                result.project.tracks.append(track)
                for clip in clips.sorted(by: { $0.start < $1.start }) { result.project.place(clip, on: result.project.tracks.count - 1) }
                if let channel = source.channel { made.append((track.id, channel)) }
            }
        }
        for (track, channel) in made {
            for send in channel["Sends"]?.children ?? [] where send["Enable"]?.attributes["value"] != "false" {
                guard let bus = send.attributes["destination"].flatMap({ buses[$0] }), bus != track else { continue }
                result.project.setSend(from: track, to: bus, level(send["Volume"]))
            }
        }
    }

    // MARK: Lanes

    private enum Unit: String {
        case beats, seconds
    }

    private func length(of unit: Unit) -> Double { unit == .beats ? quarter : 1 }

    private func unit(of element: ParsedXML, _ name: String = "timeUnit", else inherited: Unit) -> Unit {
        element.attributes[name].flatMap(Unit.init) ?? inherited
    }

    private func readLane(_ element: ParsedXML, unit inherited: Unit, source outer: Int?) {
        let unit = unit(of: element, else: inherited), source = element.attributes["track"].flatMap { trackIndex[$0] } ?? outer
        switch element.name {
        case "Lanes": for child in element.children { readLane(child, unit: unit, source: source) }
        case "Clips", "Notes", "Audio", "Warps":
            guard let source else { return }
            sources[source].clips += clips(in: element, Place(zero: 0, unit: unit), from: 0, to: .infinity)
        case "Points": readPoints(element, unit: unit)
        default: break
        }
    }

    private func readPoints(_ element: ParsedXML, unit: Unit) {
        guard let id = element["Target"]?.attributes["parameter"], let parameter = parameters[id] else { return }
        let kind = element.attributes["unit"] ?? parameter.unit
        let points: [Automation.Point] = element.children.compactMap { point in
            guard let time = point.number("time"), let value = point.number("value") else { return nil }
            let new = parameter.target == .volume ? Automation.value(ofLevel: Self.level(value, unit: kind)) : Automation.value(ofPan: Self.pan(value, unit: kind))
            return Automation.Point(time: time * length(of: unit), value: new)
        }
        if !points.isEmpty { sources[parameter.source].automation.append(Automation(target: parameter.target, points: points)) }
    }

    // MARK: Clips

    /// Where the beginning of a timeline is in the song, in seconds, and what
    /// it counts in.
    private struct Place {
        var zero: Double
        var unit: Unit
        /// How fast audio plays there, and whether it follows the tempo.
        var speed = 1.0
        var follows = false
    }

    private func controls(in element: ParsedXML, _ outer: Place) -> [Control] {
        let kind: Control.Kind
        switch element["Target"]?.attributes["expression"] {
        case "pitchBend": kind = .bend
        case "channelController":
            guard let number = element["Target"]?.number("controller") else { return [] }
            kind = Control.Kind(rawValue: Int(number))
        default: return []
        }
        guard kind.isKept else { return [] }
        let step = length(of: unit(of: element, else: outer.unit)) / quarter
        return element.children.compactMap { point in
            guard point.name == "RealPoint", let time = point.number("time"), let value = point.number("value") else { return nil }
            return Control(kind, at: time * step, Int((value * Double(kind.highest)).rounded()))
        }
    }

    /// What of a timeline is heard between two times of the song.
    private func clips(in element: ParsedXML, _ outer: Place, from: Double, to: Double) -> [Project.Clip] {
        guard from < to else { return [] }
        let place = Place(zero: outer.zero, unit: unit(of: element, else: outer.unit), speed: outer.speed, follows: outer.follows), step = length(of: place.unit)
        switch element.name {
        case "Lanes":
            var found = element.children.flatMap { clips(in: $0, place, from: from, to: to) }
            // The pedals and wheels are beside the notes that they belong to.
            if let index = found.firstIndex(where: \.hasNotes) {
                let controls = element.children.filter { $0.name == "Points" }.flatMap { self.controls(in: $0, place) }
                if !controls.isEmpty { found[index].controls = ControlEditing.sorted(controls) }
            }
            return found
        case "Clips": return element.children.filter { $0.name == "Clip" }.flatMap { clip($0, place, from: from, to: to) }
        case "Notes":
            let notes = element.children.compactMap { note -> Note? in
                guard let time = note.number("time"), let length = note.number("duration"), let key = note.number("key"), (0..<128).contains(key), length > 0 else { return nil }
                return Note(start: time * step / quarter, length: length * step / quarter, pitch: Int(key), velocity: Int(((note.number("vel") ?? 0.8) * 127).rounded()))
            }
            let end = min(to, place.zero + (notes.map(\.end).max() ?? 0) * quarter, to.isFinite ? to : .infinity)
            guard !notes.isEmpty, to.isFinite ? true : end > from else { return [] }
            return [Project.Clip(notes: notes, start: from, offset: from - place.zero, length: (to.isFinite ? to : end) - from)]
        case "Warps":
            guard let content = element.children.first(where: { $0.name != "Warp" }) else { return [] }
            let warps = element.children.filter { $0.name == "Warp" }.compactMap { warp in
                warp.number("time").flatMap { time in warp.number("contentTime").map { (time: time * step, content: $0) } }
            }.sorted { $0.time < $1.time }
            let inner = unit(of: element, "contentTimeUnit", else: .seconds)
            guard let first = warps.first, let last = warps.last else { return clips(in: content, Place(zero: place.zero, unit: inner), from: from, to: to) }
            let size = length(of: inner), before = warps.last { place.zero + $0.time <= from + 1e-6 } ?? first
            // Its speed as a whole; one that changes on the way is lost.
            let speed = last.time > first.time ? (last.content - first.content) * size / (last.time - first.time) : 1
            if abs(speed - 1) < 0.002 || !Stretch.possible.contains(speed) || content.name != "Audio" {
                // Without a stretch it is in the same place from any point on.
                if abs(speed - 1) >= 0.002 { result.losses.insert(.stretchedClips) }
                return clips(in: content, Place(zero: place.zero + before.time - before.content * size, unit: inner), from: from, to: to)
            }
            if warps.contains(where: { abs($0.time - first.time - ($0.content - first.content) * size / speed) > 0.01 }) { result.losses.insert(.stretchedClips) }
            return clips(in: content, Place(zero: place.zero + before.time - before.content * size / speed, unit: inner, speed: speed, follows: place.unit == .beats),
                         from: from, to: to)
        case "Audio":
            guard let file = file(element) else { return [] }
            let start = max(from, place.zero), end = min(to, place.zero + file.length / place.speed)
            guard end - start >= Project.shortestClip else { return [] }
            var clip = Project.Clip(file: file.id, start: start, offset: start - place.zero, length: end - start)
            clip.speed = place.speed
            if place.follows { clip.tempo = 60 / quarter / place.speed }
            return [clip]
        default: return []
        }
    }

    private func clip(_ element: ParsedXML, _ outer: Place, from: Double, to: Double) -> [Project.Clip] {
        guard let time = element.number("time"), let content = element.children.first else { return [] }
        let step = length(of: outer.unit), inner = unit(of: element, "contentTimeUnit", else: outer.unit), size = length(of: inner)
        let start = outer.zero + time * step, playStart = (element.number("playStart") ?? 0) * size
        let end = element.number("duration").map { start + $0 * step } ?? element.number("playStop").map { start + $0 * size - playStart } ?? .infinity
        var found: [Project.Clip] = []
        func play(at song: Double, _ first: Double, until: Double) {
            found += clips(in: content, Place(zero: song - first, unit: inner), from: max(from, song), to: min(to, until))
        }
        if let loopEnd = element.number("loopEnd").map({ $0 * size }), case let loopStart = (element.number("loopStart") ?? 0) * size,
           loopEnd - loopStart > 0.01, playStart < loopEnd, end.isFinite, start + loopEnd - playStart < end - 1e-6 {
            var song = start, first = playStart
            for _ in 0..<10_000 where song < end - 1e-6 {
                let next = song + loopEnd - first
                play(at: song, first, until: min(end, next))
                (song, first) = (next, loopStart)
            }
        } else {
            play(at: start, playStart, until: end)
        }
        let fade = length(of: unit(of: element, "fadeTimeUnit", else: outer.unit))
        let fadeIn = abs(element.number("fadeInTime") ?? 0) * fade, fadeOut = abs(element.number("fadeOutTime") ?? 0) * fade
        for index in found.indices {
            if element.attributes["enable"] == "false" { found[index].mute = true }
            guard !found[index].hasNotes else { continue }
            if fadeIn > 0, abs(found[index].start - start) < 0.001 { found[index].fadeIn = fadeIn }
            if fadeOut > 0, abs(found[index].end - end) < 0.001 { found[index].fadeOut = fadeOut }
            found[index].fitFades()
        }
        return found
    }

    private func file(_ element: ParsedXML) -> Project.AudioFile? {
        guard let reference = element["File"], let path = reference.attributes["path"], !missing.contains(path) else { return nil }
        if let known = files[path] { return known }
        guard let found = audio(path, reference.attributes["external"] == "true") else {
            missing.insert(path)
            result.losses.insert(.files)
            return nil
        }
        let file = result.project.addFile(found.path, length: found.length)
        files[path] = file
        return file
    }
}
