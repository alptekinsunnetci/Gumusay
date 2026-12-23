// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import CGumusayEngine
import Foundation

public struct AudioEngineError: Error {
    /// What the engine says about it: often the name of a file or plug-in.
    public let detail: String
}

/// The audio engine in Swift terms. Tracks are named by their index.
@MainActor
public final class AudioEngine {
    private let engine: OpaquePointer

    public init(settingsFolder: URL) {
        engine = gm_create(settingsFolder.path, true)
        effects = (0..<gm_effect_count(engine)).map { [engine] in String(cString: gm_effect_name(engine, $0)) }
    }

    /// Closes the audio device. The engine cannot be used afterwards.
    public func close() { gm_destroy(engine) }

    /// The name of the output device; nil if there is none.
    public var deviceName: String? {
        let name = String(cString: gm_device_name(engine))
        return name.isEmpty ? nil : name
    }

    /// The Audio Unit effects of this Mac.
    public let effects: [String]

    private func check(_ ok: Bool) throws {
        if !ok { throw AudioEngineError(detail: String(cString: gm_last_error(engine))) }
    }

    // MARK: Tracks

    public var trackCount: Int { Int(gm_track_count(engine)) }

    /// Adds a track that plays a file, below the given track or at the end;
    /// returns its index.
    public func addTrack(file: URL, start: Double, below: Int? = nil) throws -> Int {
        let index = gm_track_add(engine, file.path, start, Int32(below ?? -1))
        try check(index >= 0)
        return Int(index)
    }

    public func removeTrack(_ track: Int) { _ = gm_track_remove(engine, Int32(track)) }
    public func name(of track: Int) -> String { String(cString: gm_track_name(engine, Int32(track))) }
    public func setName(_ name: String, of track: Int) { gm_track_set_name(engine, Int32(track), name) }
    public func start(of track: Int) -> Double { gm_track_start(engine, Int32(track)) }
    public func length(of track: Int) -> Double { gm_track_length(engine, Int32(track)) }
    public func setStart(_ start: Double, of track: Int) { gm_track_set_start(engine, Int32(track), start) }
    public func setVolume(_ db: Double, of track: Int) { gm_track_set_volume(engine, Int32(track), Float(db)) }
    public func setPan(_ pan: Double, of track: Int) { gm_track_set_pan(engine, Int32(track), Float(pan)) }
    public func setMute(_ mute: Bool, of track: Int) { gm_track_set_mute(engine, Int32(track), mute) }
    public func setSolo(_ solo: Bool, of track: Int) { gm_track_set_solo(engine, Int32(track), solo) }

    /// The highest level in dB since the last call.
    public func level(of track: Int) -> Double { Double(gm_track_level(engine, Int32(track))) }

    // MARK: Playback

    public func play() { gm_play(engine) }
    public func stop() { gm_stop(engine) }
    public var isPlaying: Bool { gm_is_playing(engine) }
    public var length: Double { gm_length(engine) }
    public var position: Double {
        get { gm_position(engine) }
        set { gm_set_position(engine, newValue) }
    }

    /// Mixes everything into a WAV file.
    public func exportWAV(to file: URL) throws { try check(gm_export_wav(engine, file.path)) }

    // MARK: Effects

    public func addEffect(_ effect: Int, to track: Int) throws {
        try check(gm_track_add_effect(engine, Int32(track), Int32(effect)))
    }

    public func effects(of track: Int) -> [String] {
        (0..<gm_track_effect_count(engine, Int32(track))).map {
            String(cString: gm_track_effect_name(engine, Int32(track), $0))
        }
    }

    public func removeEffect(_ index: Int, of track: Int) {
        _ = gm_track_remove_effect(engine, Int32(track), Int32(index))
    }

    public func showEffect(_ index: Int, of track: Int) { gm_track_show_effect(engine, Int32(track), Int32(index)) }
}
