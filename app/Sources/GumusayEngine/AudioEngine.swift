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
    }

    /// Closes the audio device. The engine cannot be used afterwards.
    public func close() { gm_destroy(engine) }

    /// The name of the output device; nil if there is none.
    public var deviceName: String? {
        let name = String(cString: gm_device_name(engine))
        return name.isEmpty ? nil : name
    }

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

    // MARK: Playback

    public func play() { gm_play(engine) }
    public func stop() { gm_stop(engine) }
    public var isPlaying: Bool { gm_is_playing(engine) }
    public var position: Double {
        get { gm_position(engine) }
        set { gm_set_position(engine, newValue) }
    }

    /// Mixes everything into a WAV file.
    public func exportWAV(to file: URL) throws {
        if !gm_export_wav(engine, file.path) { throw AudioEngineError(detail: String(cString: gm_last_error(engine))) }
    }
}
