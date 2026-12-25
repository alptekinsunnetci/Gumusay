// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What somebody wants to remember about the song, or tell others who work on
/// it: about all of it or about a place in it.
extension Project {
    public struct Remark: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var text: String
        /// nil if it is about the whole song.
        public internal(set) var start: Double?
        public var isDone = false
        /// When somebody last changed it.
        var changed: Date?

        init(id: UUID = UUID(), text: String, start: Double?, isDone: Bool = false) {
            (self.id, self.text, self.start, self.isDone) = (id, text, start, isDone)
        }
    }

    /// Returns it, or nil if there is nothing in it.
    @discardableResult
    public mutating func addRemark(_ text: String, at time: Double?) -> UUID? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let new = Remark(text: text, start: time.map { max(0, $0) })
        remarks.append(new)
        sortRemarks()
        return new.id
    }

    public mutating func update(remark id: UUID, now: Date = Date(), _ change: (inout Remark) -> Void) {
        guard let index = remarks.firstIndex(where: { $0.id == id }) else { return }
        change(&remarks[index])
        remarks[index].changed = now
    }

    /// To another place, or with nil to the whole song.
    public mutating func move(remark id: UUID, to time: Double?) {
        update(remark: id) { $0.start = time.map { max(0, $0) } }
        sortRemarks()
    }

    public mutating func removeRemarks(_ ids: Set<UUID>) { remarks.removeAll { ids.contains($0.id) } }

    /// Those about the whole song first, and then in the order of the song.
    static func sorted(_ remarks: [Remark]) -> [Remark] {
        remarks.enumerated().sorted { ($0.element.start ?? -1, $0.offset) < ($1.element.start ?? -1, $1.offset) }.map(\.element)
    }

    private mutating func sortRemarks() { remarks = Self.sorted(remarks) }

    mutating func mapRemarks(_ moved: (Double) -> Double) {
        for index in remarks.indices { remarks[index].start = remarks[index].start.map(moved) }
    }

    /// In the pieces that a song is put together from. What is about a part
    /// that goes is about the place where it was; a part that comes twice has
    /// it once.
    mutating func arrangeRemarks(_ places: [(part: Range<Double>, shift: Double)]) {
        mapRemarks { time in
            if let place = places.first(where: { $0.part.contains(time) }) { return time + place.shift }
            let next = places.filter { $0.part.lowerBound > time }.min { $0.part.lowerBound < $1.part.lowerBound }
            return next.map { $0.part.lowerBound + $0.shift } ?? places.last.map { $0.part.upperBound + $0.shift } ?? 0
        }
        sortRemarks()
    }

    /// What others have written that is not here, or was changed there later.
    func news(in others: [Remark]) -> [Remark] {
        others.filter { other in
            guard let own = remarks.first(where: { $0.id == other.id }) else { return true }
            return other.changed ?? .distantPast > own.changed ?? .distantPast
        }
    }

    /// Takes that over; what I have written stays.
    mutating func merge(remarks others: [Remark]) {
        for other in news(in: others) {
            if let index = remarks.firstIndex(where: { $0.id == other.id }) { remarks[index] = other } else { remarks.append(other) }
        }
        sortRemarks()
    }
}
