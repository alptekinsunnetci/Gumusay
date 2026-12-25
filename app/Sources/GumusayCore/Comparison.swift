// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A finished song that one compares the own mix with. It is no part of the
/// project: only the engine gets it, as one more track.
public struct Comparison: Equatable, Sendable {
    public let file: Project.AudioFile
    /// How much later the song is than the project, in seconds: with 30, its
    /// 30th second is heard at the beginning of the project.
    public private(set) var shift = 0.0
    /// In LUFS; nil until somebody has listened to it.
    public var loudness: Double?
    public var mixLoudness: Double?
    /// Whether both are to be equally loud.
    public var isLevelled = true
    /// Whether the song is heard now, and not the mix.
    public var isHeard = false

    public init(path: String, length: Double) { file = Project.AudioFile(path: path, length: length) }

    /// The song's place that is heard at a time of the project.
    public func place(at time: Double) -> Double { min(max(0, time + shift), file.length) }

    public mutating func setPlace(_ place: Double, at time: Double) { shift = min(max(0, place), max(0, file.length - 1)) - time }

    /// In dB. The louder one always seems to be the better one, so the song
    /// comes down to the mix. A fader cannot go up without end.
    public var gain: Double {
        guard isLevelled, let loudness, let mixLoudness, loudness > LoudnessMeter.silence, mixLoudness > LoudnessMeter.silence else { return 0 }
        return min(max(-40, mixLoudness - loudness), Project.loudest)
    }

    static let track = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
}

extension Project {
    /// The project with the other song, of which only one is heard. Changing
    /// from one to the other touches no clip, so that the sound goes on.
    public func compared(with other: Comparison) -> Project {
        var project = self
        project.addFile(other.file)
        let start = max(0, -other.shift), offset = max(0, other.shift)
        var track = Track(id: Comparison.track, name: other.file.url.deletingPathExtension().lastPathComponent)
        track.clips = [Clip(id: Comparison.track, file: other.file.id, start: start, offset: offset, length: max(Self.shortestClip, other.file.length - offset))]
        track.volume = other.gain
        track.mute = !other.isHeard
        if other.isHeard {
            for id in project.strips.map(\.id) where id != Self.masterID {
                project.update(track: id) { ($0.mute, $0.solo) = (true, false) }
            }
            // The song has been through a master already.
            project.update(track: Self.masterID) { $0.open() }
        }
        project.tracks.append(track)
        return project
    }
}
