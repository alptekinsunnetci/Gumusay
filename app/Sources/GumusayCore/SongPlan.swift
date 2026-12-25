// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How the parts of a kind of song follow each other, and how much is heard
/// in each of them.
public struct SongForm: Identifiable, Sendable {
    struct Part: Sendable {
        let name: String
        let bars: Int
        /// How many of the tracks play, from 0 to 1.
        let fullness: Double
        /// Which of them first.
        let order: [SongPlan.Role]
    }

    public let id: String
    public let name: String
    let parts: [Part]

    public static var all: [SongForm] {
        func intro(_ bars: Int, _ fullness: Double = 0.3) -> Part { Part(name: L("Açılış"), bars: bars, fullness: fullness, order: [.chords, .lead, .bass, .drums, .voice]) }
        func verse(_ bars: Int, _ fullness: Double) -> Part { Part(name: L("Kıta"), bars: bars, fullness: fullness, order: [.voice, .drums, .bass, .chords, .lead]) }
        func quiet(_ bars: Int, _ fullness: Double) -> Part { Part(name: L("Kıta"), bars: bars, fullness: fullness, order: [.voice, .chords, .bass, .drums, .lead]) }
        func chorus(_ bars: Int) -> Part { Part(name: L("Nakarat"), bars: bars, fullness: 1, order: []) }
        func bridge(_ bars: Int) -> Part { Part(name: L("Köprü"), bars: bars, fullness: 0.5, order: [.voice, .chords, .lead, .bass, .drums]) }
        func outro(_ bars: Int) -> Part { Part(name: L("Bitiş"), bars: bars, fullness: 0.35, order: [.chords, .bass, .lead, .voice, .drums]) }
        func beat(_ name: String, _ bars: Int, _ fullness: Double) -> Part { Part(name: name, bars: bars, fullness: fullness, order: [.drums, .bass, .chords, .lead, .voice]) }
        func rise(_ fullness: Double) -> Part { Part(name: L("Yükseliş"), bars: 8, fullness: fullness, order: [.chords, .drums, .lead, .bass, .voice]) }
        let peak = Part(name: L("Patlama"), bars: 16, fullness: 1, order: [])
        let rest = Part(name: L("Ara bölüm"), bars: 16, fullness: 0.4, order: [.chords, .voice, .lead, .bass, .drums])
        return [
            SongForm(id: "pop", name: L("Pop ve rock"), parts: [intro(4), verse(8, 0.7), chorus(8), verse(8, 0.85), chorus(8), bridge(8), chorus(8), outro(4)]),
            SongForm(id: "ballad", name: L("Balad"), parts: [intro(4), quiet(8, 0.4), quiet(8, 0.6), chorus(8), quiet(8, 0.6), chorus(8), outro(8)]),
            SongForm(id: "rap", name: L("Rap"), parts: [intro(4), verse(16, 0.7), chorus(8), verse(16, 0.85), chorus(8), outro(4)]),
            SongForm(id: "dance", name: L("Dans"), parts: [beat(L("Açılış"), 16, 0.35), rise(0.6), peak, rest, rise(0.7), peak, beat(L("Bitiş"), 16, 0.35)]),
            SongForm(id: "short", name: L("Kısa, video için"), parts: [intro(2, 0.4), chorus(8), outro(2)]),
        ]
    }
}

/// A song that is made of one loop: its parts, and which tracks play in them.
public struct SongPlan: Equatable, Sendable {
    /// What a track does in a song.
    public enum Role: Sendable { case voice, drums, bass, chords, lead }

    public struct Track: Equatable, Identifiable, Sendable {
        public let id: UUID
        public let name: String
        public let color: TrackColor
        public let role: Role
    }

    public struct Part: Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public var bars: Int
        public var tracks: Set<UUID>
    }

    public static let bars = 1...64

    /// Whole bars.
    public let loop: Range<Double>
    public let loopBars: Int
    /// Those that have something in the loop.
    public let tracks: [Track]
    public var parts: [Part] = []
    /// Everything is silent for a beat before a part in which all play.
    public var pauses = true
    /// The drums lead over from each part to the next.
    public var fills = false
    /// Whether there are drums that can play one.
    public let hasDrums: Bool

    /// Of the loop, or of the whole song if there is none; nil if nothing is
    /// in it.
    public init?(_ project: Project, form: SongForm) {
        let map = project.tempoMap
        let wanted = project.loop.flatMap { $0.isValid ? $0.start..<$0.end : nil } ?? 0..<project.length
        let first = map.bar(at: map.nearestBar(to: wanted.lowerBound)), last = map.bar(at: map.nearestBar(to: wanted.upperBound))
        loopBars = max(1, last - first)
        guard loopBars <= Self.bars.upperBound else { return nil }
        let loop = map.start(ofBar: first)..<map.start(ofBar: first + loopBars)
        self.loop = loop
        // What is muted, such as a song that was split, plays nowhere.
        tracks = project.tracks.filter { track in !track.mute && track.clips.contains { !$0.mute && $0.piece(in: loop) != nil } }.map {
            Track(id: $0.id, name: $0.name, color: $0.shownColor, role: Self.role(of: $0))
        }
        hasDrums = project.tracks.contains { track in track.instrument?.isDrums == true && !track.mute && track.clips.contains { !$0.mute && $0.piece(in: loop) != nil } }
        guard !tracks.isEmpty else { return nil }
        fills = hasDrums
        use(form)
    }

    public mutating func use(_ form: SongForm) {
        parts = form.parts.map { part in
            // A long loop is heard whole, except where the song begins and ends.
            let bars = part.bars > loopBars ? max(1, Int((Double(part.bars) / Double(loopBars)).rounded())) * loopBars : part.bars >= 8 ? loopBars : part.bars
            let count = max(1, Int((part.fullness * Double(tracks.count) - 0.25).rounded(.up)))
            let sorted = tracks.enumerated().sorted { a, b in
                let (one, other) = (part.order.firstIndex(of: a.element.role) ?? 9, part.order.firstIndex(of: b.element.role) ?? 9)
                return (one, a.offset) < (other, b.offset)
            }
            return Part(id: UUID(), name: part.name, bars: bars, tracks: Set(sorted.prefix(part.order.isEmpty ? tracks.count : count).map(\.element.id)))
        }
    }

    /// In seconds.
    public func length(in project: Project) -> Double {
        let map = project.tempoMap
        return parts.reduce(0) { $0 + pieces(of: $1, map).reduce(0) { $0 + $1.upperBound - $1.lowerBound } }
    }

    /// Which pieces of the loop are heard in a part.
    func pieces(of part: Part, _ map: TempoMap) -> [Range<Double>] {
        let first = map.bar(at: loop.lowerBound)
        return stride(from: 0, to: part.bars, by: loopBars).map { loop.lowerBound..<map.start(ofBar: first + min(loopBars, part.bars - $0)) }
    }

    /// By its name and its instrument, or else by its notes.
    static func role(of track: Project.Track) -> Role {
        switch MixBalance.namedRole(of: track) {
        case .vocals, .backing: return .voice
        case .drums: return .drums
        case .bass: return .bass
        default: break
        }
        let words = MixBalance.words(in: track.name)
        func has(_ beginnings: String...) -> Bool { words.contains { word in beginnings.contains { word.hasPrefix($0) } } }
        if has("lead", "melod", "ezgi", "solo", "arp", "riff") { return .lead }
        if has("pad", "chord", "akor", "string", "yayl", "organ", "piano", "piyano", "key") { return .chords }
        // One note at a time is a melody.
        let notes = track.clips.flatMap { clip in clip.notes.map { (start: clip.start + $0.start, end: clip.start + $0.end) } }.sorted { $0.start < $1.start }
        let together = zip(notes, notes.dropFirst()).filter { $1.start < $0.end - 0.1 }.count
        return !notes.isEmpty && together * 5 < notes.count ? .lead : .chords
    }
}

extension Project {
    /// Puts a song in the place of its loop. What came after the loop comes
    /// after the song.
    public mutating func build(_ plan: SongPlan) {
        let map = tempoMap, pieces = plan.parts.map { plan.pieces(of: $0, map) }
        guard pieces.contains(where: { !$0.isEmpty }) else { return }
        // What reaches a little out of the loop is its end, not other music.
        let end = plan.loop.upperBound, little = (map.barEnd(at: end + 0.001) - end) / 2 + 0.001
        for row in tracks.indices {
            for clip in tracks[row].clips where clip.start < end - 0.001 && clip.end > end && clip.end < end + little { clear(end..<clip.end, on: row) }
        }
        let hasMore = clips.contains { $0.end > plan.loop.upperBound + Self.shortestClip }
        // The film goes on as it was.
        let film = video
        arrange([0..<plan.loop.lowerBound] + pieces.flatMap { $0 } + [plan.loop.upperBound..<Double.infinity])
        video = film

        var place = plan.loop.lowerBound
        let spans = pieces.map { pieces in
            defer { place += pieces.reduce(0) { $0 + $1.upperBound - $1.lowerBound } }
            return place..<place + pieces.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        }
        let new = tempoMap
        func isFull(_ index: Int) -> Bool { plan.tracks.allSatisfy { plan.parts[index].tracks.contains($0.id) } }
        for row in tracks.indices where plan.tracks.contains(where: { $0.id == tracks[row].id }) {
            for (index, span) in spans.enumerated() {
                if !plan.parts[index].tracks.contains(tracks[row].id) {
                    clear(span, on: row)
                } else if plan.pauses, spans.indices.contains(index + 1), isFull(index + 1), !isFull(index), !(plan.fills && tracks[row].instrument?.isDrums == true) {
                    clear(span.upperBound - new.tempo(at: span.upperBound - 0.01).beat..<span.upperBound, on: row)
                }
            }
        }
        if plan.fills {
            for track in tracks where track.instrument?.isDrums == true && plan.tracks.contains(where: { $0.id == track.id }) {
                for index in spans.indices.dropLast() where plan.parts[index].tracks.contains(track.id) {
                    let end = spans[index].upperBound, bar = new.barStart(at: end - 0.01)..<end
                    guard let clip = track.clips.first(where: { $0.hasNotes && $0.start < end - 0.01 && $0.end > end - 0.01 }) else { continue }
                    add(.suited(to: track.instrument!, isLong: isFull(index + 1) && !isFull(index)), to: clip.id, bar: bar)
                }
            }
        }
        // No words where nobody sings.
        let voices = plan.tracks.filter { $0.role == .voice }.map(\.id)
        for (part, span) in zip(plan.parts, spans) where !voices.isEmpty && part.tracks.isDisjoint(with: voices) {
            lyrics.removeAll { $0.start >= span.lowerBound - 0.001 && $0.start < span.upperBound - 0.001 }
        }
        sections.removeAll { $0.start > plan.loop.lowerBound - Self.shortestSection && $0.start < place - Self.shortestSection }
        for (part, span) in zip(plan.parts, spans) { addSection(part.name, at: span.lowerBound) }
        if hasMore { addSection(at: place) }
        loop?.on = false
    }
}
