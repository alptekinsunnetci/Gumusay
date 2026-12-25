// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of a recording that is still running, for the time after a crash.
/// When it ends, the engine knows them better.
public struct RunningNotes: Sendable {
    /// Where the recording began, in seconds of the project.
    public let start: Double
    private var down: [Int: (time: Double, velocity: Int)] = [:]
    private var done: [(time: Double, end: Double, pitch: Int, velocity: Int)] = []
    /// How long all rounds took that are over.
    private var rounds = 0.0
    private var last: Double

    public init(start: Double) { (self.start, last) = (start, start) }

    public var isEmpty: Bool { down.isEmpty && done.isEmpty }

    /// `position` is that of the playhead, and `loop` where it goes round.
    /// Call it from time to time without an event too.
    public mutating func add(_ event: PlayedMemory.Event? = nil, at position: Double, loop: Range<Double>? = nil) {
        if let loop, position < last - 0.5 * (loop.upperBound - loop.lowerBound) { rounds += loop.upperBound - loop.lowerBound }
        last = position
        let time = position - start + rounds
        guard case .note(let pitch, let velocity)? = event else { return }
        if let old = down.removeValue(forKey: pitch) { done.append((old.time, time, pitch, old.velocity)) }
        if velocity > 0 { down[pitch] = (time, velocity) }
    }

    public var length: Double { max(0, last - start + rounds) }

    /// The song with a clip of them on each of the tracks.
    public func added(to project: Project, on tracks: Set<UUID>) -> Project {
        guard !isEmpty, length > 0 else { return project }
        var project = project
        let quarter = project.tempo.quarter
        let all = done + down.map { ($0.value.time, length, $0.key, $0.value.velocity) }
        let notes = all.filter { $0.end > 0 }.sorted { $0.time < $1.time }.map {
            Note(start: max(0, $0.time) / quarter, length: max(($0.end - max(0, $0.time)) / quarter, Note.shortest), pitch: $0.pitch, velocity: $0.velocity)
        }
        guard !notes.isEmpty else { return project }
        for track in project.tracks where tracks.contains(track.id) { _ = project.addTake(notes, on: track.id, start: max(0, start), length: length) }
        return project
    }
}
