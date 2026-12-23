// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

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
    public struct Plugin: Hashable, Sendable {
        public let identifier: String
        public let name: String
    }

    private let engine: OpaquePointer
    private var project = Project()

    public init(settingsFolder: URL) {
        engine = gm_create(settingsFolder.path, true)
        plugins = (0..<gm_plugin_count(engine)).map { [engine] in
            Plugin(identifier: String(cString: gm_plugin_identifier(engine, $0)), name: String(cString: gm_plugin_name(engine, $0)))
        }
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
    /// The highest level of a channel in dB since the last call.
    public func inputLevel(_ channel: Int) -> Double { Double(gm_input_level(engine, Int32(channel))) }

    private var lastError: AudioEngineError { AudioEngineError(detail: String(cString: gm_last_error(engine))) }

    /// The Audio Unit effects of this Mac.
    public let plugins: [Plugin]

    /// In seconds; nil if the file cannot be read.
    public func length(of file: URL) -> Double? {
        let length = gm_file_length(engine, file.path)
        return length > 0 ? length : nil
    }

    // MARK: Project

    /// Makes the engine play this project. Returns the names of the audio
    /// files and plug-ins that could not be loaded; the rest plays.
    @discardableResult
    public func apply(_ new: Project) -> [String] {
        var failed: [String] = []
        let old = project
        project = new
        if new.tempo != old.tempo { applyTempo() }
        if new.loop != old.loop { gm_set_loop(engine, new.loop?.on ?? false, new.loop?.start ?? 0, new.loop?.end ?? 0) }

        let oldTracks = Dictionary(uniqueKeysWithValues: old.tracks.map { ($0.id, $0) })
        for track in new.tracks where oldTracks[track.id] == nil { gm_track_add(engine, track.id.uuidString) }

        let newClips = Set(new.clips.map(\.id))
        for clip in old.clips where !newClips.contains(clip.id) { gm_clip_remove(engine, clip.id.uuidString) }
        var oldClips: [UUID: (Project.Clip, UUID)] = [:]
        for track in old.tracks { for clip in track.clips { oldClips[clip.id] = (clip, track.id) } }
        for track in new.tracks {
            for clip in track.clips {
                if let (known, row) = oldClips[clip.id], known == clip, row == track.id { continue }
                let path = new.file(clip.file)?.path ?? ""
                if !gm_clip_set(engine, clip.id.uuidString, track.id.uuidString, path, clip.start, clip.offset, clip.length, clip.mute) {
                    failed.append((path as NSString).lastPathComponent)
                }
            }
        }

        let newEffects = Set(new.effects.map(\.id)), oldEffects = Set(old.effects.map(\.id))
        for id in oldEffects.subtracting(newEffects) { gm_effect_remove(engine, id.uuidString) }
        for track in new.tracks {
            for (index, effect) in track.effects.enumerated() where !oldEffects.contains(effect.id) {
                if !gm_effect_add(engine, effect.id.uuidString, track.id.uuidString, Int32(index), effect.plugin, effect.state) {
                    failed.append(effect.name)
                }
            }
            if let known = oldTracks[track.id], known.volume == track.volume, known.pan == track.pan,
               known.mute == track.mute, known.solo == track.solo { continue }
            gm_track_set(engine, track.id.uuidString, Float(track.volume), Float(track.pan), track.mute, track.solo)
        }

        // Last, because their clips may have moved to other tracks.
        let newTracks = Set(new.tracks.map(\.id))
        for track in old.tracks where !newTracks.contains(track.id) { gm_track_remove(engine, track.id.uuidString) }
        return Array(Set(failed)).sorted()
    }

    /// The project with the settings that its effects have now.
    public func withEffectStates(_ project: Project) -> Project {
        var project = project
        for track in project.tracks.indices {
            for effect in project.tracks[track].effects.indices {
                let state = String(cString: gm_effect_state(engine, project.tracks[track].effects[effect].id.uuidString))
                // An effect that is not installed here keeps what it had.
                if !state.isEmpty { project.tracks[track].effects[effect].state = state }
            }
        }
        return project
    }

    public func showEffect(_ id: UUID) { gm_effect_show(engine, id.uuidString) }

    /// The highest level of a track in dB since the last call.
    public func level(of track: UUID) -> Double { Double(gm_track_level(engine, track.uuidString)) }

    // MARK: Recording

    /// Chooses what a track records; nil for nothing.
    public func setInput(_ input: Project.Input?, of track: UUID, monitor: Bool) {
        gm_track_input(engine, track.uuidString, Int32(input?.channel ?? 0), Int32(input?.channels ?? 0), monitor)
    }

    /// Records on all tracks with an input, into new files in the folder.
    public func record(into folder: URL) throws -> [Take] {
        if !gm_record(engine, folder.path) { throw lastError }
        return runningTakes
    }

    /// A track can go on in a new file when the audio device changes.
    public var runningTakes: [Take] { (0..<gm_take_count(engine)).compactMap(take) }

    public var isRecording: Bool { gm_is_recording(engine) }

    /// After the recording: its takes and how long they are.
    public func finishTakes() -> [(take: Take, length: Double)] {
        (0..<gm_takes_finish(engine)).compactMap { index in take(index).map { ($0, gm_take_length(engine, index)) } }
    }

    private func take(_ index: Int32) -> Take? {
        UUID(uuidString: String(cString: gm_take_track(engine, index))).map {
            Take(track: $0, path: String(cString: gm_take_file(engine, index)), start: gm_take_start(engine, index))
        }
    }

    // MARK: Playback

    private func applyTempo() { gm_set_tempo(engine, project.tempo.bpm, Int32(project.tempo.beats), Int32(project.tempo.unit)) }

    /// Whether the beats are heard, and how many bars are counted before a
    /// recording.
    public func setMetronome(_ on: Bool, countIn: Int) { gm_set_metronome(engine, on, Int32(countIn)) }

    public func play() { gm_play(engine) }
    public func stop() { gm_stop(engine) }
    public var isPlaying: Bool { gm_is_playing(engine) }
    public var position: Double {
        get { gm_position(engine) }
        set { gm_set_position(engine, newValue) }
    }

    /// Mixes everything into a WAV file.
    public func exportWAV(to file: URL) throws {
        if !gm_export_wav(engine, file.path) { throw lastError }
    }
}
