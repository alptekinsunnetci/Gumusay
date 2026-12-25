// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Who made the song and what it is called, for the files that leave the app.
public struct SongDetails: Codable, Equatable, Sendable {
    /// Empty: the name of the project.
    public var title = ""
    public var artist = ""
    public var album = ""
    public var year = ""
    public var genre = ""
    /// A JPEG or PNG picture.
    public var cover: Data?
    /// Whether the lyrics of the project go along.
    public var withLyrics = true

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String { try values.decodeIfPresent(String.self, forKey: key) ?? "" }
        (title, artist, album) = (try text(.title), try text(.artist), try text(.album))
        (year, genre) = (try text(.year), try text(.genre))
        cover = try values.decodeIfPresent(Data.self, forKey: .cover).flatMap { PictureSize($0) == nil ? nil : $0 }
        withLyrics = try values.decodeIfPresent(Bool.self, forKey: .withLyrics) ?? true
    }

    /// Texts without spaces and line breaks around them, and not too long.
    var tidy: SongDetails {
        var new = self
        for field in [\SongDetails.title, \.artist, \.album, \.year, \.genre] {
            let line = new[keyPath: field].split(whereSeparator: \.isNewline).joined(separator: " ")
            new[keyPath: field] = String(line.trimmingCharacters(in: .whitespaces).prefix(200))
        }
        return new
    }
}

/// The size of a JPEG or PNG picture, read from its first bytes.
public struct PictureSize: Equatable, Sendable {
    public let width: Int, height: Int
    public let isPNG: Bool

    public init?(_ data: Data) {
        let bytes = [UInt8](data.prefix(200_000))
        func number(_ place: Int, _ count: Int) -> Int { bytes[place..<(place + count)].reduce(0) { $0 << 8 | Int($1) } }
        if bytes.count > 24, bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            (width, height, isPNG) = (number(16, 4), number(20, 4), true)
            return
        }
        guard bytes.count > 4, bytes.starts(with: [0xFF, 0xD8]) else { return nil }
        var place = 2
        while place + 9 < bytes.count, bytes[place] == 0xFF {
            let kind = bytes[place + 1]
            if kind == 0xFF { place += 1; continue }
            // The start of a frame, of any kind of JPEG.
            if (0xC0...0xCF).contains(kind), ![0xC4, 0xC8, 0xCC].contains(kind) {
                (width, height, isPNG) = (number(place + 7, 2), number(place + 5, 2), false)
                return
            }
            place += 2 + max(2, number(place + 2, 2))
        }
        return nil
    }
}

extension Project {
    public mutating func setDetails(_ details: SongDetails) { self.details = details.tidy }

    /// What the file of the whole song says about it. The tempo is only there
    /// if the project really has one.
    public func tags(name: String?) -> SoundTags {
        var tags = SoundTags()
        tags.details = details.tidy
        if tags.details.title.isEmpty { tags.details.title = name ?? "" }
        let clips = tracks.flatMap(\.clips)
        if tempoChanges.isEmpty, clips.contains(where: { $0.hasNotes || $0.tempo != nil }) { tags.bpm = tempo.bpm }
        if let key {
            let note = ((key.note % 12) + 12) % 12
            tags.key = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"][note] + (key.minor ? "m" : "")
        }
        if details.withLyrics {
            let text = lyrics.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { tags.lyrics = text }
        }
        return tags
    }

    /// The same for the file of one track.
    public func tags(name: String?, track: String) -> SoundTags {
        var tags = tags(name: name)
        tags.details.title = [tags.details.title, track].filter { !$0.isEmpty }.joined(separator: " – ")
        tags.details.cover = nil
        tags.lyrics = nil
        return tags
    }
}
