// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Remembers what was played on the keys while nothing was recorded, and where
/// the song was meanwhile. So the good idea that nobody recorded is not lost.
public struct PlayedMemory {
    public enum Event: Equatable, Sendable {
        /// A velocity of 0 lets it go.
        case note(Int, velocity: Int)
        case control(Control.Kind, Int)
    }

    /// The song playing without a break. A loop goes round and round in it.
    private struct Run {
        let begin, speed: Double
        let loop: Range<Double>?
        /// How many seconds of the song were played at a time of the clock,
        /// and how often it had faltered until then.
        var samples: [(time: Double, played: Double, stutters: Int)]

        func isIn(_ time: Double) -> Bool { time > samples[0].time - 0.1 && time < samples[samples.count - 1].time + 0.1 }

        /// The position of the player is known in steps of some milliseconds,
        /// so several say it better than one.
        func played(at time: Double) -> Double {
            var (low, high) = (0, samples.count)
            while low < high {
                let middle = (low + high) / 2
                if samples[middle].time < time { low = middle + 1 } else { high = middle }
            }
            let stutters = samples[max(0, low - 1)].stutters
            let near = samples[max(0, low - 15)..<min(samples.count, max(low + 15, 30))].filter { $0.stutters == stutters }.map { $0.played - $0.time * speed }.sorted()
            return near[near.count / 2] + time * speed
        }

        func place(_ played: Double) -> Double {
            let place = begin + played
            guard let loop, begin < loop.upperBound, place >= loop.upperBound else { return place }
            return loop.lowerBound + (place - loop.lowerBound).truncatingRemainder(dividingBy: loop.upperBound - loop.lowerBound)
        }
    }

    /// A pause that is longer ends what belongs together.
    static let pause = 4.0
    static let longest = 600.0
    /// On a busy Mac the sound can falter, and the song goes on later or leaves
    /// something out. A jump that is not longer is no new beginning.
    static let stutter = 1.0
    private static let most = 50_000

    private var events: [(time: Double, event: Event)] = []
    private var runs: [Run] = []
    private var isRunning = false

    public init() {}

    public var isEmpty: Bool { !events.contains { if case .note(_, let velocity) = $0.event { velocity > 0 } else { false } } }

    public mutating func forget() { self = PlayedMemory() }

    /// Something was played at a time of a clock that never stops, in seconds.
    public mutating func add(_ event: Event, at time: Double) {
        if case .control(let kind, _) = event, !kind.isKept { return }
        events.append((time, event))
        if events.count > Self.most { events.removeFirst(Self.most / 10) }
        if let first = events.first, first.time < time - Self.longest { events.removeAll { $0.time < time - Self.longest } }
    }

    /// Where the song is now; called again and again. `position` is nil while
    /// it stands still.
    public mutating func follow(time: Double, position: Double?, speed: Double = 1, loop: Range<Double>? = nil) {
        guard let position else { return isRunning = false }
        if let run = runs.last, let last = run.samples.last, isRunning || time - last.time < Self.stutter, run.speed == speed, run.loop == loop {
            let expected = last.played + (time - last.time) * speed
            var late = position - run.place(expected)
            var most = Self.stutter
            if let loop {
                late = late.remainder(dividingBy: loop.upperBound - loop.lowerBound)
                most = min(most, max(0.15, (loop.upperBound - loop.lowerBound) / 4))
            }
            if abs(late) < most, expected + late >= 0 {
                runs[runs.count - 1].samples.append((time, expected + late, last.stutters + (abs(late) < 0.15 ? 0 : 1)))
                isRunning = true
                if run.samples[0].time < time - Self.longest - 60 { runs[runs.count - 1].samples.removeFirst(30 * 60) }
                return
            }
        }
        isRunning = true
        runs.append(Run(begin: position, speed: speed, loop: loop, samples: [(time, 0, 0)]))
        runs.removeAll { $0.samples[$0.samples.count - 1].time < time - Self.longest }
    }

    /// What belongs together at the end, with times in seconds of the song from
    /// `start` on; nil if nothing was played.
    struct Phrase {
        struct Tone { var start, end: Double; let pitch, velocity: Int }
        /// In the order in which they were played.
        var tones: [Tone]
        var controls: [(time: Double, kind: Control.Kind, value: Int)]
        /// Where the song was at 0. nil if it stood still.
        var start: Double?
        var loop: Range<Double>?
        var end: Double { tones.map(\.end).max() ?? 0 }
        /// When its first key was pressed, by the clock.
        var began: Double

        /// What was played without a long pause.
        var pieces: [[Tone]] {
            var pieces: [[Tone]] = [], end = -Double.infinity
            for tone in tones {
                if tone.start - end < PlayedMemory.pause { pieces[pieces.count - 1].append(tone) } else { pieces.append([tone]) }
                end = max(end, tone.end)
            }
            return pieces
        }
    }

    /// Lets go what the last phrase had, so that the one before it is next.
    public mutating func forgetPhrase(now: Double) {
        guard let began = phrase(now: now)?.began else { return forget() }
        var held: Set<Int> = []
        events.removeAll { time, event in
            guard case .note(let pitch, let velocity) = event else { return time >= began }
            if time < began { if velocity > 0 { held.insert(pitch) } else { held.remove(pitch) } }
            // A key that was down already is let go meanwhile.
            return time >= began && (velocity > 0 || held.remove(pitch) == nil)
        }
    }

    /// When a key was pressed for the last time.
    public var lastKey: Double? {
        events.last { if case .note(_, let velocity) = $0.event { velocity > 0 } else { false } }?.time
    }

    func phrase(now: Double) -> Phrase? {
        var tones: [Phrase.Tone] = [], held: [Int: Int] = [:]
        for (time, event) in events {
            guard case .note(let pitch, let velocity) = event else { continue }
            if let index = held.removeValue(forKey: pitch) { tones[index].end = time }
            guard velocity > 0 else { continue }
            held[pitch] = tones.count
            tones.append(.init(start: time, end: max(now, time), pitch: pitch, velocity: velocity))
        }
        guard let last = tones.last else { return nil }
        let all = events.compactMap { time, event in if case .control(let kind, let value) = event { (time: time, kind: kind, value: value) } else { nil } }

        if let run = runs.last(where: { $0.isIn(last.start) }) ?? runBefore(tones) {
            // The last chord often comes when the song has just stopped. In a
            // loop it would be a round of its own, so it is left out.
            let end = run.samples[run.samples.count - 1].time
            let own = tones.filter { run.isIn($0.start) || run.loop == nil && last.start >= end && $0.start >= end }
            var phrase = Phrase(tones: own, controls: all, start: run.begin, loop: run.loop.flatMap { run.begin < $0.upperBound ? $0 : nil }, began: own[0].start)
            for index in phrase.tones.indices {
                let tone = phrase.tones[index]
                (phrase.tones[index].start, phrase.tones[index].end) = (max(0, run.played(at: tone.start)), run.played(at: tone.end))
            }
            for index in phrase.controls.indices { phrase.controls[index].time = run.played(at: phrase.controls[index].time) }
            return phrase
        }

        // Backwards to the last pause, or to when the song was played.
        var first = tones.count - 1
        while first > 0, !runs.contains(where: { $0.isIn(tones[first - 1].start) }),
              tones[first].start - tones[..<first].map(\.end).max()! < Self.pause { first -= 1 }
        let start = tones[first].start
        return Phrase(tones: tones[first...].map { .init(start: $0.start - start, end: $0.end - start, pitch: $0.pitch, velocity: $0.velocity) },
                      controls: all.map { ($0.time - start, $0.kind, $0.value) }, began: start)
    }

    /// The last run, if somebody played to it and only a little after its end.
    /// After a loop it is sooner something new.
    private func runBefore(_ tones: [Phrase.Tone]) -> Run? {
        guard let run = runs.last, let end = run.samples.last?.time, let last = tones.last,
              last.start >= end, last.start < end + (run.loop == nil ? Self.pause : 1) else { return nil }
        return tones.contains { run.isIn($0.start) } ? run : nil
    }
}

extension Project {
    /// Puts what was played last on tracks as if it had been recorded: where it
    /// was heard if the song was playing, each round of a loop as a take. What
    /// was played without the song begins with the bar at `position`, or at the
    /// first place after it that is free. Returns the clips.
    public mutating func capture(_ memory: PlayedMemory, on wanted: [UUID], at position: Double, now: Double) -> Set<UUID> {
        guard let phrase = memory.phrase(now: now), !phrase.tones.isEmpty else { return [] }
        let map = tempoMap, quarter = tempo.quarter
        /// With times from `origin` on.
        func recorded(_ tones: [PlayedMemory.Phrase.Tone], from origin: Double, at start: Double, length: Double) -> Recorded {
            let controls = phrase.controls.map { Control($0.kind, at: ($0.time - origin) / quarter, $0.value) }
            return Recorded(notes: tones.map {
                Note(start: max(0, $0.start - origin) / quarter, length: max((min($0.end, origin + length) - max(origin, $0.start)) / quarter, Note.shortest), pitch: $0.pitch, velocity: $0.velocity)
            }, controls: ControlEditing.cut(ControlEditing.sorted(controls), from: 0, to: length / quarter), start: start, length: length)
        }

        /// Where the last bar ends. One in which only the last key was let go
        /// is none; a last chord that came a little too early has its bar.
        func lastBar(of tones: [PlayedMemory.Phrase.Tone], from origin: Double) -> Double {
            let last = origin + (tones.map(\.start).max() ?? 0), end = origin + (tones.map(\.end).max() ?? 0)
            let line = map.barStart(at: end)
            return line - last > max(0.03, end - line) && end - line < (map.barEnd(at: end) - line) / 4 ? line : map.barEnd(at: max(end, last + 0.01))
        }

        guard let start = phrase.start else {
            var place = map.barStart(at: max(0, position))
            func end() -> Double { lastBar(of: phrase.tones, from: place) }
            let clips = tracks.filter { wanted.contains($0.id) }.flatMap(\.clips).sorted { $0.start < $1.start }
            for clip in clips where clip.end > place + 0.001 && clip.start < end() - 0.001 { place = map.barEnd(at: clip.end) }
            let part = recorded(phrase.tones, from: 0, at: place, length: end() - place)
            return Set(wanted.compactMap { addTake(part.notes, controls: part.controls, on: $0, start: part.start, length: part.length) })
        }
        var clips: Set<UUID> = []
        // Where the loop begins, counted from the start.
        let before = phrase.loop.map { $0.lowerBound - start } ?? .infinity
        let rounds = phrase.loop == nil ? [] : phrase.tones.filter { $0.start >= before - 0.05 }
        if let loop = phrase.loop, !rounds.isEmpty {
            // To the end of the last round that has a note. The first one is
            // whole too, if the song began in its middle.
            let span = loop.upperBound - loop.lowerBound
            let count = max(1, ((rounds.map(\.start).max()! - before + 0.001) / span).rounded(.up))
            let part = recorded(rounds, from: before, at: loop.lowerBound, length: count * span)
            clips.formUnion(wanted.compactMap { addTakes([part], on: $0, loop: loop) })
        }
        // Each piece has the bars in which it was played, so that what is
        // between them stays as it is.
        var parts: [(tones: [PlayedMemory.Phrase.Tone], bars: Range<Double>)] = []
        for piece in phrase.pieces {
            let piece = phrase.loop == nil ? piece : piece.filter { $0.start < before - 0.05 }
            guard let first = piece.first else { continue }
            // Nobody hits the one exactly.
            let from = map.barStart(at: start + first.start + 0.03)
            let to = min(lastBar(of: piece, from: start), phrase.loop?.lowerBound ?? .infinity)
            guard to - from >= Loop.shortest else { continue }
            if let past = parts.last, past.bars.upperBound > from + 0.001 {
                parts[parts.count - 1] = (past.tones + piece, past.bars.lowerBound..<max(to, past.bars.upperBound))
            } else {
                parts.append((piece, from..<to))
            }
        }
        for (tones, bars) in parts {
            let part = recorded(tones, from: bars.lowerBound - start, at: bars.lowerBound, length: bars.upperBound - bars.lowerBound)
            clips.formUnion(wanted.compactMap { punch(part, on: $0, into: bars) })
        }
        return clips
    }
}
