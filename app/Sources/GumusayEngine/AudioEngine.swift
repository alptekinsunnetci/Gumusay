// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import CGumusayEngine
import Foundation
import GumusayCore

public struct AudioEngineError: Error {
    /// What the engine says about it: often the name of a file or plug-in.
    public let detail: String
}

/// Plays a project. The project is changed elsewhere; `apply` tells the
/// engine what is different.
@MainActor
public final class AudioEngine {
    private let engine: OpaquePointer
    private var project = Project()

    public init(settingsFolder: URL) {
        engine = gm_create(settingsFolder.path, true)
        applyTempo()
    }

    /// Closes the audio device. The engine cannot be used afterwards.
    public func close() { gm_destroy(engine) }

    // MARK: Devices

    public enum Direction { case input, output }

    public func devices(_ direction: Direction) -> [String] {
        (0..<gm_device_count(engine, direction == .input)).map { String(cString: gm_device_at(engine, direction == .input, $0)) }
    }

    /// The device that is open.
    public func device(_ direction: Direction) -> String? {
        let name = String(cString: gm_device_name(engine, direction == .input))
        return name.isEmpty ? nil : name
    }

    /// Stops the playback. Without a name it opens the input used last, or
    /// the default one.
    public func open(_ direction: Direction, _ name: String = "") throws {
        if !gm_device_open(engine, direction == .input, name) { throw lastError }
    }

    public var preferredInput: String { String(cString: gm_input_preferred(engine)) }
    public func closeInput() { gm_input_close(engine) }
    public var inputChannels: Int { Int(gm_input_channels(engine)) }

    /// How many samples the devices take at once.
    public var bufferSize: Int { Int(gm_device_buffer(engine)) }
    /// The ones to choose from.
    public var bufferSizes: [Int] {
        var sizes = [Int32](repeating: 0, count: 16)
        return sizes.prefix(Int(gm_device_buffers(engine, &sizes, 16))).map(Int.init)
    }
    /// Stops the playback.
    public func setBufferSize(_ size: Int) throws {
        if !gm_device_set_buffer(engine, Int32(size)) { throw lastError }
    }
    /// How long a sound takes from the input to the output, in seconds, or
    /// only to the output while no input is open.
    public var latency: Double { gm_device_latency(engine) }

    /// The highest level of a channel in dB since the last call.
    public func inputLevel(_ channel: Int) -> Double { Double(gm_input_level(engine, Int32(channel))) }

    /// Whether what comes in is kept for `heardInput`.
    public var listensToInput = false {
        didSet { gm_input_listen(engine, listensToInput) }
    }

    /// What has come in since the last call: its loudest channel.
    public func heardInput() -> (samples: [Float], rate: Double) {
        var rate = 0.0
        let most = 65536
        let samples = [Float](unsafeUninitializedCapacity: most) { buffer, count in
            count = Int(gm_input_heard(engine, buffer.baseAddress, Int32(most), &rate))
        }
        return rate > 0 ? (samples, rate) : ([], rate)
    }

    private var lastError: AudioEngineError { AudioEngineError(detail: String(cString: gm_last_error(engine))) }

    // MARK: Plug-ins

    /// The effects and instruments of this Mac.
    public var plugins: [Plugin] {
        (0..<gm_plugin_count(engine)).map {
            let identifier = String(cString: gm_plugin_identifier(engine, $0)), name = String(cString: gm_plugin_name(engine, $0))
            let builtIn = Plugin.name(ofBuiltIn: identifier)
            return Plugin(identifier: identifier, name: builtIn ?? name, maker: builtIn == nil ? String(cString: gm_plugin_maker(engine, $0)) : "Gümüşay",
                          isInstrument: gm_plugin_is_instrument(engine, $0))
        }
    }

    /// Looks for new VST3 plug-ins in the background, until `pluginsLeft` is
    /// 0. With `again` also into those that could not be loaded.
    public func scanPlugins(again: Bool) {
        guard let program = Bundle.main.executablePath else { return }
        gm_plugins_scan(engine, program, nil, again)
    }

    /// How many files are still to be looked into.
    public var pluginsLeft: Int { Int(gm_plugins_left(engine)) }

    /// The VST3 files that could not be loaded.
    public var failedPlugins: [String] {
        (0..<gm_plugins_failed(engine)).map { String(cString: gm_plugin_failed(engine, $0)) }
    }

    /// For the program that `scanPlugins` starts for each file.
    nonisolated public static func scan(plugin file: String, result: String) -> Bool { gm_plugin_scan_file(file, result) }

    /// What the metronome was told.
    private var counted: [BarGroups] = []
    /// Effects that could not be loaded.
    private var missing: Set<UUID> = []
    /// Treats the plug-ins of other makers as if they were not installed. For a
    /// project whose plug-ins take the app down.
    public var skipsForeign = false

    /// Loads the effects whose plug-ins have been found since. Returns the
    /// names of those that fail.
    public func loadMissingEffects() -> [String] {
        let known = Set(plugins.map(\.identifier).filter { !skipsForeign || Plugin.isOwn($0) })
        let found = project.effects.filter { missing.contains($0.id) && known.contains($0.plugin) }
        guard !found.isEmpty else { return [] }
        let all = project
        var without = project
        for strip in project.strips where !strip.chain.isEmpty {
            without.update(track: strip.id) { strip in
                for effect in found { strip.removeEffect(effect.id) }
                if let instrument = strip.instrument, found.contains(instrument) { strip.instrument = nil }
            }
        }
        apply(without)
        return apply(all)
    }

    /// In seconds; nil if the file cannot be read.
    public func length(of file: URL) -> Double? {
        let length = gm_file_length(engine, file.path)
        return length > 0 ? length : nil
    }

    /// Like `length`, on any thread.
    nonisolated public static func fileLength(_ file: URL) -> Double? {
        guard let audio = try? AVAudioFile(forReading: file), audio.length > 0 else { return nil }
        return Double(audio.length) / audio.fileFormat.sampleRate
    }

    /// Writes a WAV file of another speed or pitch, on any thread. Stops if
    /// `goesOn` says so.
    nonisolated public static func stretch(_ source: URL, to file: URL, _ stretch: Stretch, while goesOn: () -> Bool) -> Bool {
        withoutActuallyEscaping(goesOn) { goesOn in
            var goesOn = goesOn
            return withUnsafeMutablePointer(to: &goesOn) { pointer in
                gm_stretch(source.path, file.path, stretch.speed, stretch.pitch, { context, _ in
                    context!.assumingMemoryBound(to: (() -> Bool).self).pointee()
                }, pointer)
            }
        }
    }

    // MARK: Project

    /// Makes the engine play this project. Returns the names of the audio
    /// files and plug-ins that could not be loaded; the rest plays.
    @discardableResult
    public func apply(_ wanted: Project) -> [String] {
        let new = wanted.withSoftSeams()
        var failed: [String] = []
        let old = project
        project = new
        let tempo = new.tempoMap, sameTempo = tempo == old.tempoMap
        if !sameTempo { applyTempo() }
        if new.intonation != old.intonation { gm_note_cents(engine, new.intonation?.cents ?? [Double](repeating: 0, count: 12)) }
        if new.loop != old.loop { gm_set_loop(engine, new.loop?.on ?? false, new.loop?.start ?? 0, new.loop?.end ?? 0) }

        let oldStrips = Dictionary(uniqueKeysWithValues: old.strips.map { ($0.id, $0) })
        for track in new.tracks where oldStrips[track.id] == nil { gm_track_add(engine, track.id.uuidString) }
        for bus in new.buses where oldStrips[bus.id] == nil { gm_bus_add(engine, bus.id.uuidString) }

        let newClips = Set(new.clips.map(\.id))
        for clip in old.clips where !newClips.contains(clip.id) { gm_clip_remove(engine, clip.id.uuidString) }
        var oldClips: [UUID: (Project.Clip, UUID)] = [:]
        for track in old.tracks { for clip in track.clips { oldClips[clip.id] = (clip, track.id) } }
        for track in new.tracks {
            for clip in track.clips {
                let known = oldClips[clip.id].map { $0.0 == clip && $0.1 == track.id } ?? false
                if clip.hasNotes {
                    // The engine keeps notes in beats.
                    if !known || !sameTempo { setNotes(of: clip, on: track.id, tempo) }
                    continue
                }
                if known { continue }
                // The engine does not exchange the file of a clip.
                if let old = oldClips[clip.id]?.0, old.file != clip.file { gm_clip_remove(engine, clip.id.uuidString) }
                let path = clip.file.flatMap(new.file)?.path ?? ""
                if !gm_clip_set(engine, clip.id.uuidString, track.id.uuidString, path, clip.start, clip.offset, clip.length, clip.mute) {
                    failed.append((path as NSString).lastPathComponent)
                }
                gm_clip_shape(engine, clip.id.uuidString, Float(clip.gain), clip.fadeIn, clip.fadeOut)
            }
        }

        let newEffects = Set(new.effects.map(\.id))
        for effect in old.effects where !newEffects.contains(effect.id) { gm_effect_remove(engine, effect.id.uuidString) }
        for strip in new.strips {
            let known = oldStrips[strip.id]
            failed += applyEffects(of: strip, known: known)
            for bus in new.buses where strip.send(to: bus.id) != known?.send(to: bus.id) {
                gm_track_send(engine, strip.id.uuidString, bus.id.uuidString, Self.level(strip.send(to: bus.id) ?? Project.silence))
            }
            if known == nil || known?.volume != strip.volume || known?.pan != strip.pan || known?.mute != strip.mute || known?.solo != strip.solo {
                gm_track_set(engine, Self.name(strip.id), Self.level(strip.volume), Float(strip.pan), strip.mute, strip.solo)
            }
            applyAutomation(of: strip)
        }

        // When all tracks are there. The engine leaves alone what stays the same.
        for strip in new.strips {
            for effect in strip.effects where effect.plugin == Plugin.ducker && !missing.contains(effect.id) {
                gm_effect_follow(engine, effect.id.uuidString, new.key(of: effect, on: strip.id)?.uuidString ?? "")
            }
        }

        // Last, because their clips may have moved to other tracks.
        let newStrips = Set(new.strips.map(\.id))
        for strip in old.strips where !newStrips.contains(strip.id) { gm_track_remove(engine, strip.id.uuidString) }
        // Their automation went with them.
        automation = automation.filter { entry, _ in
            if case .effect(let id, _) = entry.target, !newEffects.contains(id) { return false }
            return newStrips.contains(entry.strip)
        }
        return Array(Set(failed)).sorted()
    }

    private func setNotes(of clip: Project.Clip, on track: UUID, _ tempo: TempoMap) {
        let notes = clip.heardNotes(tempo).map { GMNote(start: $0.start, length: $0.length, pitch: Int32($0.pitch), velocity: Int32($0.velocity)) }
        _ = gm_notes_set(engine, clip.id.uuidString, track.uuidString, clip.start, clip.length, clip.mute, notes, Int32(notes.count))
        // The playing can come from elsewhere, where a pedal was down. What is
        // let go at the end comes before the next clip.
        let heard = clip.heardControls(tempo), used = Set(heard.map(\.kind)).union([.sustain, .bend])
        let first = used.filter { kind in !heard.contains { $0.kind == kind && $0.time <= 0 } }.map { Control($0, at: 0, $0.neutral) }
        let controls = (first + heard).map {
            GMControl(time: min($0.time, max(0, clip.length - 0.001)), kind: Int32($0.kind.rawValue), value: Int32($0.value))
        }
        _ = gm_controls_set(engine, clip.id.uuidString, controls, Int32(controls.count))
    }

    /// Plays a note right away; a velocity of 0 ends it.
    public func playNote(_ pitch: Int, velocity: Int, on track: UUID) { gm_note_play(engine, track.uuidString, Int32(pitch), Int32(velocity)) }

    /// Returns the names of those that cannot be loaded.
    private func applyEffects(of strip: Project.Track, known: Project.Track?) -> [String] {
        var failed: [String] = []
        let loaded = Dictionary(uniqueKeysWithValues: (known?.chain ?? []).map { ($0.id, $0) })
        // What the engine has now, without those that went.
        var chain = (known?.chain ?? []).map(\.id).filter { id in strip.chain.contains { $0.id == id } }
        for (index, effect) in strip.chain.enumerated() {
            let id = effect.id.uuidString
            if loaded[effect.id] == nil || chain.firstIndex(of: effect.id) != index {
                // An effect that moves is loaded anew at its place.
                var state = effect.state
                if loaded[effect.id] != nil {
                    let now = String(cString: gm_effect_state(engine, id))
                    if !now.isEmpty, !Plugin.isOwn(effect.plugin) { state = now }
                    gm_effect_remove(engine, id)
                    automation = automation.filter { if case .effect(effect.id, _) = $0.key.target { false } else { true } }
                    chain.removeAll { $0 == effect.id }
                }
                chain.insert(effect.id, at: min(index, chain.count))
                let place = chain.prefix(index).filter { !missing.contains($0) }.count
                if !skipsForeign || Plugin.isOwn(effect.plugin), gm_effect_add(engine, id, Self.name(strip.id), Int32(place), effect.plugin, state) {
                    missing.remove(effect.id)
                    if let name = loadSample(of: effect) { failed.append(name) }
                } else {
                    missing.insert(effect.id)
                    if !skipsForeign || Plugin.isOwn(effect.plugin) { failed.append(effect.name) }
                }
                gm_effect_enable(engine, id, effect.on)
            } else {
                if loaded[effect.id]?.sample != effect.sample, let name = loadSample(of: effect) { failed.append(name) }
                if loaded[effect.id]?.on != effect.on { gm_effect_enable(engine, id, effect.on) }
                if loaded[effect.id]?.state != effect.state, Plugin.isOwn(effect.plugin) { gm_effect_settings(engine, id, effect.state) }
            }
        }
        return failed
    }

    /// Gives the sampler its sound. Returns the name of a file that cannot be
    /// read.
    private func loadSample(of effect: Project.Effect) -> String? {
        guard let sample = effect.sample, let file = project.file(sample.file) else { return nil }
        let pads = sample.pads ?? []
        return gm_effect_sample(engine, effect.id.uuidString, file.path, sample.offset, sample.length, pads, Int32(pads.count)) ? nil : file.url.lastPathComponent
    }

    /// Where something is hit in a part of a file, in seconds from its
    /// beginning.
    public func hits(in file: URL, from start: Double, length: Double) -> [Double] {
        var hits = [Double](repeating: 0, count: 64)
        let count = gm_file_hits(engine, file.path, start, length, &hits)
        return Array(hits.prefix(Int(count)))
    }

    /// The note that is heard in a part of a file; 0 if there is none.
    public func pitch(of file: URL, from start: Double, length: Double) -> Double { gm_file_pitch(engine, file.path, start, length) }

    /// What the engine follows now.
    private var automation: [Automated: [Automation.Point]] = [:]
    private struct Automated: Hashable {
        let strip: UUID
        let target: Automation.Target
    }

    private func applyAutomation(of strip: Project.Track) {
        for known in automation.keys where known.strip == strip.id && strip.automation(of: known.target) == nil {
            setAutomation(of: known, to: [])
        }
        for new in strip.automation where automation[Automated(strip: strip.id, target: new.target)] != new.points {
            setAutomation(of: Automated(strip: strip.id, target: new.target), to: new.points)
        }
    }

    private func setAutomation(of automated: Automated, to points: [Automation.Point]) {
        let (effect, parameter) = switch automated.target {
        case .volume: ("", "volume")
        case .pan: ("", "pan")
        case .effect(let id, let parameter): (id.uuidString, parameter)
        }
        _ = gm_automation_set(engine, Self.name(automated.strip), effect, parameter, points.map(\.time), points.map { Float($0.value) }, Int32(points.count))
        automation[automated] = points.isEmpty ? nil : points
    }

    public struct Parameter: Hashable, Sendable {
        public let id: String
        public let name: String
    }

    /// The settings of an effect that can be automated.
    public func parameters(of effect: UUID) -> [Parameter] {
        let plugin = project.effects.first { $0.id == effect }?.plugin ?? ""
        return (0..<gm_parameter_count(engine, effect.uuidString)).map {
            let id = String(cString: gm_parameter_id(engine, effect.uuidString, $0))
            return Parameter(id: id, name: EffectSettings.name(of: id, in: plugin) ?? String(cString: gm_parameter_name(engine, effect.uuidString, $0)))
        }
    }

    /// From 0 to 1; nil if the effect has no such setting.
    public func value(of parameter: String, in effect: UUID) -> Double? {
        index(of: parameter, in: effect).map { Double(gm_parameter_value(engine, effect.uuidString, $0)) }
    }

    public func setValue(_ value: Double, of parameter: String, in effect: UUID) {
        if let index = index(of: parameter, in: effect) { gm_parameter_set(engine, effect.uuidString, index, Float(value)) }
    }

    private func index(of parameter: String, in effect: UUID) -> Int32? {
        (0..<gm_parameter_count(engine, effect.uuidString)).first { String(cString: gm_parameter_id(engine, effect.uuidString, $0)) == parameter }
    }

    // MARK: The effects and instruments that come with the app

    /// A setting as its window shows it, with a value from 0 to 1.
    public struct Setting: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let value: Double
        /// What a new one has.
        public let normal: Double
        /// The texts of all values, if there are only some.
        public let choices: [String]
        let index: Int32
    }

    public func settings(of effect: UUID) -> [Setting] {
        let plugin = project.effects.first { $0.id == effect }?.plugin ?? "", id = effect.uuidString
        return (0..<gm_setting_count(engine, id)).map { index in
            let name = String(cString: gm_setting_id(engine, id, index)), choices = gm_setting_choices(engine, id, index)
            return Setting(id: name, name: EffectSettings.name(of: name, in: plugin) ?? name,
                           value: Double(gm_setting_value(engine, id, index)), normal: Double(gm_setting_normal(engine, id, index)),
                           choices: (0..<choices).map { String(cString: gm_setting_text(engine, id, index, Float($0) / Float(choices - 1))) }, index: index)
        }
    }

    /// How a value is written; empty for "off".
    public func text(of setting: Setting, _ value: Double, in effect: UUID) -> String {
        String(cString: gm_setting_text(engine, effect.uuidString, setting.index, Float(value)))
    }

    public func set(_ setting: Setting, to value: Double, of effect: UUID) { gm_setting_set(engine, effect.uuidString, setting.index, Float(value)) }
    public func setState(_ state: String, of effect: UUID) { gm_effect_settings(engine, effect.uuidString, state) }
    /// The settings as the project keeps them.
    public func state(of effect: UUID) -> String { String(cString: gm_effect_state(engine, effect.uuidString)) }

    /// How much louder an equalizer makes these frequencies, in dB; empty for
    /// other effects.
    public func response(of effect: UUID, at frequencies: [Double]) -> [Double] {
        var levels = [Double](repeating: 0, count: frequencies.count)
        return gm_effect_response(engine, effect.uuidString, frequencies, &levels, Int32(frequencies.count)) ? levels : []
    }

    /// By how many dB a compressor or a gate has made the sound quieter, at
    /// most, since the last call.
    public func reduction(of effect: UUID) -> Double { Double(gm_effect_reduction(engine, effect.uuidString)) }

    /// Whether what the master plays is kept for `heard`.
    public var listens = false {
        didSet { gm_master_listen(engine, listens) }
    }

    /// What the master has played since the last call, two channels in turn. An
    /// export is not heard.
    public func heard() -> (samples: [Float], rate: Double) {
        var rate = 0.0
        let most = 65536
        let samples = [Float](unsafeUninitializedCapacity: 2 * most) { buffer, count in
            count = 2 * Int(gm_master_heard(engine, buffer.baseAddress, Int32(most), &rate))
        }
        return rate > 0 ? (samples, rate) : ([], rate)
    }

    /// What the engine calls a track, a bus or the master.
    private static func name(_ strip: UUID) -> String { strip == Project.masterID ? GM_MASTER : strip.uuidString }

    /// A fader at the lowest level is off.
    private static func level(_ level: Double) -> Float { level <= Project.silence ? -100 : Float(level) }

    /// The settings of the plug-ins as other programs know them, by effect.
    public func presets(of project: Project) -> [UUID: Data] {
        Dictionary(project.effects.compactMap { effect in
            if Plugin.isOwn(effect.plugin) { return (effect.id, Data(state(of: effect.id).utf8)) }
            return Data(base64Encoded: String(cString: gm_effect_preset(engine, effect.id.uuidString))).flatMap { $0.isEmpty ? nil : (effect.id, $0) }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The project with the settings that its effects have now.
    public func withEffectStates(_ project: Project) -> Project {
        var project = project
        func update(_ effect: inout Project.Effect) {
            // Of these the project knows it already.
            if Plugin.isOwn(effect.plugin), !effect.state.isEmpty { return }
            let state = String(cString: gm_effect_state(engine, effect.id.uuidString))
            // An effect that is not installed here keeps what it had.
            if !state.isEmpty { effect.state = state }
        }
        for strip in project.strips where !strip.chain.isEmpty {
            project.update(track: strip.id) { strip in
                for index in strip.effects.indices { update(&strip.effects[index]) }
                if strip.instrument != nil { update(&strip.instrument!) }
            }
        }
        return project
    }

    /// False if it has no window of its own.
    @discardableResult
    public func showEffect(_ id: UUID) -> Bool { gm_effect_show(engine, id.uuidString) }

    /// The highest level of a track, a bus or the master in dB since the last
    /// call.
    public func level(of strip: UUID) -> Double { Double(gm_track_level(engine, Self.name(strip))) }

    // MARK: Recording

    /// Chooses what a track records; nil for nothing.
    public func setInput(_ input: Project.Input?, of track: UUID, monitor: Bool) {
        gm_track_input(engine, track.uuidString, Int32(input?.channel ?? 0), Int32(input?.channels ?? 0), monitor)
    }

    /// Whether a track plays and records what comes from the keyboards.
    public func setKeys(_ on: Bool, of track: UUID) { gm_track_keys(engine, track.uuidString, on) }

    /// A key of the computer; a velocity of 0 lets it go.
    public func playKey(_ pitch: Int, velocity: Int) { gm_keys_play(engine, Int32(pitch), Int32(velocity)) }

    /// The notes that each of the 128 keys plays from now on, on the computer
    /// and on MIDI keyboards; nil for its own.
    public func setKeyMap(_ keys: [[Int]]?) {
        guard let keys else { return gm_keys_map(engine, nil) }
        var map = GMKeyMap()
        withUnsafeMutableBytes(of: &map) { bytes in
            for index in bytes.indices {
                let notes = keys[index / EasyKeys.most], place = index % EasyKeys.most
                bytes[index] = UInt8(bitPattern: Int8(place < notes.count ? notes[place] : -1))
            }
        }
        gm_keys_map(engine, &map)
    }

    /// How the notes of the held keys are played from now on; nil as they are
    /// held.
    public func setArpeggio(_ wanted: KeyArpeggio?) {
        let pattern: GMArpeggioPattern
        switch wanted?.pattern ?? .none {
        case .none: return gm_keys_arpeggio(engine, nil)
        case .up: pattern = GM_ARPEGGIO_UP
        case .down: pattern = GM_ARPEGGIO_DOWN
        case .upAndDown: pattern = GM_ARPEGGIO_UP_AND_DOWN
        case .together: pattern = GM_ARPEGGIO_TOGETHER
        }
        var arpeggio = GMArpeggio(pattern: pattern, step: wanted?.step ?? 1, hold: wanted?.holds ?? false)
        gm_keys_arpeggio(engine, &arpeggio)
    }

    /// The MIDI keyboards that are connected. Looks for new ones, unless
    /// something is playing.
    public func findKeyboards() -> [String] {
        (0..<gm_keyboards_find(engine)).map { String(cString: gm_keyboard_name(engine, $0)) }
    }

    /// What was moved on them since the last call.
    public func movedKnobs() -> [(knob: Knob, value: Int)] {
        let moved = [GMKnob](unsafeUninitializedCapacity: 128) { buffer, count in count = Int(gm_knobs_moved(engine, buffer.baseAddress, 128)) }
        return moved.map { (Knob(channel: Int($0.channel), number: Int($0.number)), Int($0.value)) }
    }

    /// What was played on the keys since the last call, and how many seconds ago.
    public func playedKeys() -> [(event: PlayedMemory.Event, ago: Double)] {
        let played = [GMPlayed](unsafeUninitializedCapacity: 256) { buffer, count in count = Int(gm_keys_played(engine, buffer.baseAddress, 256)) }
        return played.map { ($0.note ? .note(Int($0.number), velocity: Int($0.value)) : .control(Control.Kind(rawValue: Int($0.number)), Int($0.value)), $0.ago) }
    }

    /// Records on all tracks with an input or with keys, into new files in the folder.
    public func record(into folder: URL) throws -> [Take] {
        if !gm_record(engine, folder.path) { throw lastError }
        return runningTakes
    }

    /// A track can go on in a new file when the audio device changes.
    public var runningTakes: [Take] { (0..<gm_take_count(engine)).compactMap(take) }

    public var isRecording: Bool { gm_is_recording(engine) }

    /// Why a recording has ended by itself, if the engine says so.
    public var takeMessage: String { String(cString: gm_take_message(engine)) }

    /// A take that is finished. One of a track with an instrument has no
    /// file, but notes, whose times are quarter notes from its beginning.
    public struct Recording {
        public let take: Take
        public let length: Double
        public let notes: [Note]?
        public let controls: [Control]

        public init(take: Take, length: Double, notes: [Note]? = nil, controls: [Control] = []) {
            (self.take, self.length, self.notes, self.controls) = (take, length, notes, controls)
        }
    }

    /// After the recording: its takes.
    public func finishTakes() -> [Recording] {
        // The project moves them to its tempo at that place.
        let quarter = project.tempo.quarter
        return (0..<gm_takes_finish(engine)).compactMap { index in
            guard let take = take(index) else { return nil }
            let notes = (0..<gm_take_notes(engine, index)).map {
                let note = gm_take_note(engine, index, $0)
                return Note(start: note.start / quarter, length: max(note.length / quarter, Note.shortest), pitch: Int(note.pitch), velocity: Int(note.velocity))
            }
            let controls = (0..<gm_take_controls(engine, index)).compactMap { place -> Control? in
                let control = gm_take_control(engine, index, place), kind = Control.Kind(rawValue: Int(control.kind))
                return kind.isKept ? Control(kind, at: control.time / quarter, Int(control.value)) : nil
            }
            return Recording(take: take, length: gm_take_length(engine, index), notes: take.path.isEmpty ? notes : nil, controls: controls)
        }
    }

    private func take(_ index: Int32) -> Take? {
        UUID(uuidString: String(cString: gm_take_track(engine, index))).map {
            Take(track: $0, path: String(cString: gm_take_file(engine, index)), start: gm_take_start(engine, index))
        }
    }

    // MARK: Playback

    private func applyTempo() {
        let tempos = project.tempoMap.parts.map { GMTempo(bar: Int32(clamping: $0.bar), bpm: $0.tempo.bpm, beats: Int32($0.tempo.beats), unit: Int32($0.tempo.unit)) }
        gm_set_tempo(engine, tempos, Int32(tempos.count))
    }

    /// Whether the beats are heard, and how many bars are counted before a
    /// recording.
    public func setMetronome(_ on: Bool, countIn: Int) { gm_set_metronome(engine, on, Int32(countIn)) }

    /// How loud it is, 0 to 1.
    public func setMetronomeVolume(_ volume: Double) { gm_metronome_volume(Float(volume)) }

    /// How its bars are counted; other signatures beat by beat.
    public func setBarGroups(_ groups: [BarGroups], only: Bool) {
        for old in counted where !groups.contains(old) { gm_metronome_groups(Int32(old.beats), Int32(old.unit), 0, false) }
        for new in groups { gm_metronome_groups(Int32(new.beats), Int32(new.unit), new.starts, only) }
        counted = groups
    }

    public func play() { gm_play(engine) }
    public func stop() { gm_stop(engine) }
    public var isPlaying: Bool { gm_is_playing(engine) }
    /// In seconds of the song, also while it is played at another speed.
    public var position: Double {
        get { gm_position(engine) * speed }
        set { gm_set_position(engine, newValue / speed) }
    }
    /// How fast the project is that `apply` got, if it was slowed down.
    public var speed = 1.0

    /// Mixes everything into a WAV file.
    /// In floating point, so nothing is cut off. It asks many times a second,
    /// with how much is done from 0 to 1, whether it is to go on, and throws
    /// `CancellationError` if not.
    public func exportWAV(to file: URL, goesOn: @MainActor (Double) -> Bool = { _ in true }) throws {
        try withoutActuallyEscaping(goesOn) { goesOn in
            var asked = Asked(goesOn: goesOn)
            let isDone = withUnsafeMutablePointer(to: &asked) { asked in
                gm_export_wav_while(engine, file.path, { context, done in
                    let asked = context!.assumingMemoryBound(to: Asked.self)
                    let goesOn = MainActor.assumeIsolated { asked.pointee.goesOn(done) }
                    if !goesOn { asked.pointee.isStopped = true }
                    return goesOn
                }, asked)
            }
            if asked.isStopped { throw CancellationError() }
            if !isDone { throw lastError }
        }
    }

    private struct Asked {
        let goesOn: @MainActor (Double) -> Bool
        var isStopped = false
    }
}
