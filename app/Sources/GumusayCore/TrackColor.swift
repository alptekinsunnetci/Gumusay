// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The colour of a track and its clips. A track that has none of its own gets
/// one by what it plays, so that the voices of a song are found at once.
public enum TrackColor: String, Codable, CaseIterable, Sendable {
    case blue, teal, green, yellow, orange, red, pink, purple, gray

    static func usual(for track: Project.Track) -> TrackColor {
        switch MixBalance.namedRole(of: track) {
        case .vocals: return .pink
        case .backing: return .purple
        case .drums: return .orange
        case .bass: return .red
        default: break
        }
        let words = MixBalance.words(in: track.name)
        func has(_ beginnings: String...) -> Bool { words.contains { word in beginnings.contains { word.hasPrefix($0) } } }
        if has("guitar", "gitar", "saz", "baglama", "cumbus", "acoustic", "akustik") || words.contains("ud") || words.contains("tar") { return .green }
        if has("string", "yayli", "violin", "keman", "cello", "viola", "brass", "horn", "trumpet", "trompet", "sax", "flut", "ney", "klarnet", "clarinet") { return .yellow }
        return track.instrument != nil || has("key", "klavye", "tuslu", "piano", "piyano", "organ", "org", "synth", "pad", "rhodes") ? .teal : .blue
    }
}

extension Project.Track {
    public var shownColor: TrackColor { color ?? .usual(for: self) }
}

extension Project {
    /// Puts a copy of a track below it, with its effects, sends and levels;
    /// its clips and what moves its faders come along if wanted. `track` has
    /// the settings of its plug-ins as they are now. Returns the copy.
    @discardableResult
    public mutating func duplicate(_ track: Track, withClips: Bool) -> UUID? {
        guard let index = tracks.firstIndex(where: { $0.id == track.id }) else { return nil }
        var new = track.renewed(where: { _ in true }, as: UUID())
        new.name = Self.nextName(after: track.name, among: Set(tracks.map(\.name)))
        new.frozen = nil
        if !withClips {
            new.clips = []
            new.removeAllAutomation()
        }
        insert([new], below: index)
        return new.id
    }

    /// "Guitar 2" after "Guitar", and "Guitar 3" after that.
    static func nextName(after name: String, among known: Set<String>) -> String {
        let digits = name.reversed().prefix { $0.isASCII && $0.isNumber }.count, base = name.dropLast(digits)
        // "Take2" is a name, "Take 2" one of several.
        let isNumbered = digits > 0 && digits < 6 && base.last == " " && base.count > 1
        let first = isNumbered ? Int(name.suffix(digits))! + 1 : 2, stem = isNumbered ? String(base) : name + " "
        return (first...).lazy.map { stem + String($0) }.first { !known.contains($0) }!
    }
}
