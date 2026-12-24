// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Project {
    /// How long one sound turns into the next where two clips meet.
    static let shortestFade = 0.01

    /// For the engine: where two different sounds meet, the second one comes
    /// in just before the seam while the first one goes, so that there is no
    /// click. What begins at the seam itself, such as a drum, stays as it is.
    /// Clips with fades of their own, or that go on with the same sound, stay
    /// as they are too.
    public func withSoftSeams() -> Project {
        var copy = self
        let fade = Self.shortestFade
        for row in tracks.indices where tracks[row].instrument == nil {
            for index in tracks[row].clips.indices.dropFirst() {
                let first = tracks[row].clips[index - 1], second = tracks[row].clips[index]
                guard abs(first.end - second.start) < 0.000_1, first.fadeOut == 0, second.fadeIn == 0, !first.mute, !second.mute,
                      min(first.length, second.length) > 4 * fade else { continue }
                let goesOn = first.file == second.file && first.stretch == second.stretch && first.gain == second.gain
                    && abs(first.offset + first.length - second.offset) < 0.000_1
                if goesOn { continue }
                // Nothing of the file is before its beginning.
                if second.offset >= fade {
                    copy.tracks[row].clips[index].start -= fade
                    copy.tracks[row].clips[index].offset -= fade
                    copy.tracks[row].clips[index].length += fade
                    copy.tracks[row].clips[index].fadeIn = fade
                    copy.tracks[row].clips[index - 1].fadeOut = fade
                } else if let file = first.file.flatMap(file), first.offset + first.length < file.length / first.speed - fade {
                    copy.tracks[row].clips[index - 1].fadeOut = fade // it was cut, and would end abruptly
                }
            }
        }
        return copy
    }
}
