// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Project {
    /// The pictures of a film whose sound is worked on. Its sound is on a
    /// track, like any other.
    public struct Video: Codable, Equatable, Sendable {
        /// A part of the film, like a clip.
        public struct Piece: Codable, Equatable, Sendable {
            /// In seconds of the song, in the film, and how long.
            public internal(set) var start, offset, length: Double

            public var end: Double { start + length }

            public init(start: Double, offset: Double, length: Double) { (self.start, self.offset, self.length) = (start, offset, length) }
        }

        /// One of the files of the project.
        public let file: UUID
        /// In order, and none over another.
        public internal(set) var pieces: [Piece]

        public var start: Double { pieces.first?.start ?? 0 }
        public var end: Double { pieces.last?.end ?? 0 }

        /// What of the film is seen at a time of the song.
        public func moment(at time: Double) -> Double? {
            pieces.last { $0.start <= time + 0.000_1 }.flatMap { time < $0.end ? $0.offset + max(0, time - $0.start) : nil }
        }

        /// From another time on, but not from before the song.
        public mutating func move(to time: Double) {
            let shift = max(0, time) - start
            for index in pieces.indices { pieces[index].start += shift }
        }

        /// Shorter than one picture is nothing.
        static let shortest = 0.02

        /// In the pieces that a song is put together from.
        func arranged(_ places: [(part: Range<Double>, shift: Double)]) -> Video? {
            var new: [Piece] = []
            for (part, shift) in places {
                for piece in pieces {
                    let from = max(piece.start, part.lowerBound), to = min(piece.end, part.upperBound)
                    guard to - from >= Self.shortest else { continue }
                    let one = Piece(start: from + shift, offset: piece.offset + from - piece.start, length: to - from)
                    // What goes on without a gap stays one piece.
                    if let last = new.last, abs(last.end - one.start) < 1e-6, abs(last.offset + last.length - one.offset) < 1e-6 {
                        new[new.count - 1].length += one.length
                    } else {
                        new.append(one)
                    }
                }
            }
            guard !new.isEmpty else { return nil }
            var video = self
            video.pieces = new
            return video
        }
    }

    /// Takes the place of the film that was there.
    public mutating func setVideo(path: String, length: Double, start: Double = 0) {
        let file = addFile(path, length: length)
        video = Video(file: file.id, pieces: [.init(start: max(0, start), offset: 0, length: length)])
    }

    public mutating func removeVideo() { video = nil }
    public mutating func moveVideo(to time: Double) { video?.move(to: time) }

    /// Those that the engine plays, without the film.
    public var usedSounds: [AudioFile] { usedFiles.filter { $0.id != video?.file } }
}
