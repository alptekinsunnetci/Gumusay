// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Project {
    /// A part of the song such as the chorus, from its start to that of the
    /// next one.
    public struct Section: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var name: String
        public internal(set) var start: Double

        init(id: UUID = UUID(), name: String, start: Double) { (self.id, self.name, self.start) = (id, name, start) }

        /// The usual ones, in the order in which they come.
        public static var names: [String] {
            [L("Açılış"), L("Kıta"), L("Nakarat"), L("Köprü"), L("Solo"), L("Bitiş")]
        }
    }

    // MARK: - Marks

    public func section(_ id: UUID) -> Section? { sections.first { $0.id == id } }
    public func section(at time: Double) -> Section? { sections.last { $0.start <= time + 0.000_1 } }

    /// The last one goes to the end of the song, but is at least a bar long.
    public func span(ofSection id: UUID) -> Range<Double>? {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return nil }
        let start = sections[index].start
        return start..<(index + 1 < sections.count ? sections[index + 1].start : max(length, start + tempo(at: start).bar))
    }

    /// Where one begins already, there is nothing to add. Without a name it
    /// is called by its number, or by what most songs begin with.
    @discardableResult
    public mutating func addSection(_ name: String? = nil, at time: Double) -> UUID? {
        let time = max(0, time)
        guard !sections.contains(where: { abs($0.start - time) < Self.shortestSection }) else { return nil }
        let section = Section(name: name ?? (time == 0 ? Section.names[0] : L("Bölüm %ld", sections.count + 1)), start: time)
        sections.append(section)
        sections.sort { $0.start < $1.start }
        return section.id
    }

    public mutating func rename(section id: UUID, to name: String) {
        if let index = sections.firstIndex(where: { $0.id == id }) { sections[index].name = name }
    }

    /// Only the mark; the music stays.
    public mutating func removeSection(_ id: UUID) { sections.removeAll { $0.id == id } }

    /// Lets a section begin at another time, but not beyond its neighbours.
    public mutating func moveSection(_ id: UUID, to time: Double) {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
        let first = index > 0 ? sections[index - 1].start + Self.shortestSection : 0
        let last = index + 1 < sections.count ? sections[index + 1].start - Self.shortestSection : .infinity
        sections[index].start = max(first, min(time, last))
    }

    static let shortestSection = 0.05

    // MARK: - The music in them

    /// Plays a section twice. Returns the new one.
    @discardableResult
    public mutating func duplicateSection(_ id: UUID) -> UUID? {
        guard let index = sections.firstIndex(where: { $0.id == id }), let span = span(ofSection: id) else { return nil }
        arrange([0..<span.upperBound, span, span.upperBound..<Double.infinity])
        return sections[index + 1].id
    }

    /// Removes a section with its music; what comes after it moves up.
    public mutating func cutSection(_ id: UUID) {
        guard let span = span(ofSection: id) else { return }
        arrange([0..<span.lowerBound, span.upperBound..<Double.infinity])
    }

    public func canMoveSection(_ id: UUID, later: Bool) -> Bool {
        guard let index = sections.firstIndex(where: { $0.id == id }) else { return false }
        return sections.indices.contains(later ? index + 1 : index - 1)
    }

    /// Lets a section change places with the one before or after it.
    public mutating func moveSection(_ id: UUID, later: Bool) {
        guard canMoveSection(id, later: later), let index = sections.firstIndex(where: { $0.id == id }) else { return }
        let first = later ? index : index - 1
        guard let a = span(ofSection: sections[first].id), let b = span(ofSection: sections[first + 1].id) else { return }
        arrange([0..<a.lowerBound, b, a, b.upperBound..<Double.infinity])
    }

    /// Puts the song together anew from pieces of what it was: clips,
    /// automation, sections, chords, lyrics and the tempo. The loop stays where it is.
    mutating func arrange(_ pieces: [Range<Double>]) {
        // Pieces that follow each other in the song stay in one piece.
        var parts: [Range<Double>] = []
        for piece in pieces where !piece.isEmpty {
            if let last = parts.last, last.upperBound == piece.lowerBound {
                parts[parts.count - 1] = last.lowerBound..<piece.upperBound
            } else {
                parts.append(piece)
            }
        }
        var place = 0.0
        let places = parts.map { part in
            defer { place += part.upperBound - part.lowerBound }
            return (part: part, shift: place - part.lowerBound)
        }
        let old = tempoMap
        arrangeTempo(places, old)
        let new = tempoMap
        for row in tracks.indices {
            var known: Set<UUID> = []
            tracks[row].clips = places.flatMap { part, shift in
                tracks[row].clips.compactMap { clip in
                    guard var piece = clip.piece(in: part) else { return nil }
                    if !known.insert(clip.id).inserted { piece = piece.copy() }
                    let origin = piece.start - piece.offset, before = old.quarters(at: piece.start) - old.quarters(at: origin)
                    piece.start += shift
                    // Another tempo can be before it now than was there.
                    if piece.hasNotes, !old.isConstant { piece.offset = piece.start - new.seconds(at: new.quarters(at: piece.start) - before) }
                    return piece
                }
            }
            tracks[row].arrangeAutomation(places)
        }
        for strip in buses.map(\.id) + [Self.masterID] { update(track: strip) { $0.arrangeAutomation(places) } }
        var known: Set<UUID> = []
        sections = places.flatMap { part, shift in
            sections.filter { part.contains($0.start) }.map { section in
                Section(id: known.insert(section.id).inserted ? section.id : UUID(), name: section.name, start: section.start + shift)
            }
        }
        arrangeChords(places)
        arrangeLyrics(places)
        arrangeRemarks(places)
        video = video?.arranged(places)
    }
}

extension Project.Clip {
    /// What of it is within a part of the song, still at its old place.
    func piece(in part: Range<Double>) -> Self? {
        let from = max(start, part.lowerBound), to = min(end, part.upperBound)
        guard to - from >= Project.shortestClip else { return nil }
        var piece = self
        (piece.start, piece.offset, piece.length) = (from, offset + from - start, to - from)
        // Where it was cut it does not fade.
        if from > start { piece.fadeIn = 0 }
        if to < end { piece.fadeOut = 0 }
        piece.fitFades()
        return piece
    }
}

extension Automation {
    /// In the pieces that a song is put together from. A setting jumps where
    /// they did not follow each other.
    func arranged(_ places: [(part: Range<Double>, shift: Double)]) -> Automation {
        var new: [(point: Point, isEdge: Bool)] = []
        for (part, shift) in places {
            let first = new.count
            func add(_ time: Double, _ value: Double, isEdge: Bool) { new.append((Point(time: time + shift, value: value), isEdge)) }
            if part.lowerBound > 0, let value = value(at: part.lowerBound) { add(part.lowerBound, value, isEdge: true) }
            for point in points where part.contains(point.time) { add(point.time, point.value, isEdge: false) }
            if part.upperBound < .infinity, let value = value(at: part.upperBound) {
                let last = new.count > first ? new[new.count - 1].point.time - shift : 0
                add(max(last, part.upperBound - Self.jump), value, isEdge: true)
            }
        }
        // At an edge where nothing changes no point is needed.
        for index in new.indices.reversed() where new[index].isEdge && new.count > 1 {
            var others = new.map(\.point)
            let point = others.remove(at: index)
            if let value = Automation(target: target, points: others).value(at: point.time), abs(value - point.value) < 0.000_01 { new.remove(at: index) }
        }
        return Automation(target: target, points: new.map(\.point))
    }

    /// How long before the next piece the last value of one is.
    private static let jump = 0.001
}

extension Project.Track {
    mutating func arrangeAutomation(_ places: [(part: Range<Double>, shift: Double)]) {
        for automation in automation { set(automation.arranged(places)) }
    }
}
