// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Another tempo or signature from the beginning of a bar on.
public struct TempoChange: Codable, Equatable, Identifiable, Sendable {
    /// Counted from 0, so it is at least 1.
    public internal(set) var bar: Int
    public internal(set) var tempo: Tempo
    public var id: Int { bar }

    public init(bar: Int, tempo: Tempo) { (self.bar, self.tempo) = (bar, tempo) }
}

/// Where the bars, beats and quarter notes of a song are, in seconds. The
/// tempo only changes where a bar begins, and from one moment to the next.
public struct TempoMap: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public let tempo: Tempo
        /// Where it begins: its first bar, counted from 0, in quarter notes
        /// and in seconds.
        public let bar: Int
        public let quarter: Double
        public let time: Double

        func quarters(at time: Double) -> Double { quarter + (time - self.time) / tempo.quarter }
        func seconds(at quarters: Double) -> Double { time + (quarters - quarter) * tempo.quarter }
        func start(ofBar bar: Int) -> Double { time + Double(bar - self.bar) * tempo.bar }
        /// In quarter notes.
        var barLength: Double { Double(tempo.beats) * 4 / Double(tempo.unit) }
    }

    /// At least one, in order.
    public let parts: [Part]

    public init(_ tempo: Tempo, _ changes: [TempoChange] = []) {
        var parts = [Part(tempo: tempo, bar: 0, quarter: 0, time: 0)]
        for change in changes {
            let last = parts[parts.count - 1]
            guard change.bar > last.bar else { continue }
            parts.append(Part(tempo: change.tempo, bar: change.bar, quarter: last.quarter + Double(change.bar - last.bar) * last.barLength,
                              time: last.start(ofBar: change.bar)))
        }
        self.parts = parts
    }

    /// Whether the tempo stays the same all the time.
    public var isConstant: Bool { parts.count == 1 }

    /// What is a hair before a part because of rounding belongs to it.
    public func part(at time: Double) -> Part { parts.last { $0.time <= time + 0.000_01 } ?? parts[0] }
    public func part(atQuarter quarter: Double) -> Part { parts.last { $0.quarter <= quarter + 0.000_01 } ?? parts[0] }
    public func tempo(at time: Double) -> Tempo { part(at: time).tempo }
    /// Where the next part begins.
    public func end(of part: Part) -> Part? { parts.first { $0.bar > part.bar } }

    // MARK: Quarter notes

    /// Before the beginning the first tempo goes on.
    public func quarters(at time: Double) -> Double { part(at: time).quarters(at: time) }
    public func seconds(at quarters: Double) -> Double { part(atQuarter: quarters).seconds(at: quarters) }

    // MARK: Bars and beats

    /// The bar that a time is in, counted from 0.
    public func bar(at time: Double) -> Int {
        let part = part(at: time)
        return part.bar + Int(((time - part.time) / part.tempo.bar + 0.000_1).rounded(.down))
    }

    public func start(ofBar bar: Int) -> Double { (parts.last { $0.bar <= bar } ?? parts[0]).start(ofBar: bar) }
    /// The beginning of the bar that a time is in.
    public func barStart(at time: Double) -> Double { start(ofBar: bar(at: time)) }
    /// Where the first bar begins that is not before a time.
    public func barEnd(at time: Double) -> Double {
        let bar = bar(at: time), start = start(ofBar: bar)
        return time - start < 0.000_1 * tempo(at: time).bar ? start : self.start(ofBar: bar + 1)
    }

    public func nearestBar(to time: Double) -> Double {
        let bar = bar(at: time), (a, b) = (start(ofBar: bar), start(ofBar: bar + 1))
        return time - a < b - time ? a : b
    }

    /// How many bars a step is, if it is more than one.
    private func bars(_ step: Double, _ tempo: Tempo) -> Int? {
        let bars = (step / tempo.bar).rounded()
        return bars > 1 && abs(bars * tempo.bar - step) < step * 0.001 ? Int(bars) : nil
    }

    /// The nearest line of those that are so many seconds apart in the part
    /// that a time is in, beginning where it begins. Several bars are counted
    /// from the beginning of the song, whatever the tempo does.
    public func line(near time: Double, step: (Tempo) -> Double) -> Double {
        let part = part(at: time), step = step(part.tempo)
        if let bars = bars(step, part.tempo) {
            let line = bar(at: max(0, time)) / bars * bars, (a, b) = (start(ofBar: line), start(ofBar: line + bars))
            return time - a < b - time ? a : b
        }
        let line = part.time + max(0, ((time - part.time) / step).rounded()) * step
        return min(line, end(of: part)?.time ?? .infinity)
    }

    public func nearestBeat(to time: Double) -> Double { line(near: time) { $0.beat } }

    /// The same in quarter notes, for notes; `step` too is in quarter notes.
    public func line(nearQuarter quarter: Double, step: Double, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Double {
        let part = part(atQuarter: quarter)
        let line = part.quarter + ((quarter - part.quarter) / step).rounded(rule) * step
        return min(line, end(of: part)?.quarter ?? .infinity)
    }

    /// All lines between two times that are so many seconds apart.
    public func lines(from: Double, to: Double, step: (Tempo) -> Double) -> [Double] {
        parts.flatMap { part -> [Double] in
            let step = step(part.tempo)
            if let bars = bars(step, part.tempo) {
                let end = end(of: part)?.bar ?? .max
                var line = (max(part.bar, part.bar + Int(((from - part.time) / part.tempo.bar - 0.001).rounded(.up))) + bars - 1) / bars * bars
                var lines: [Double] = []
                while line < end, part.start(ofBar: line) <= to + step * 0.001 {
                    lines.append(part.start(ofBar: line))
                    line += bars
                }
                return lines
            }
            let last = min(to, end(of: part).map { $0.time - step * 0.01 } ?? .infinity)
            let first = max(0, ((from - part.time) / step - 0.001).rounded(.up))
            guard step > 0, part.time + first * step <= last else { return [] }
            return (Int(first)...Int(((last - part.time) / step + 0.001).rounded(.down))).map { part.time + Double($0) * step }
        }
    }

    /// A mark of the ruler: a line with a text, if there is room for it, and
    /// the tempo that begins there, if there is room for that too.
    public struct Mark: Equatable, Sendable {
        public let time: Double
        public let isChange: Bool
        public let text: String?
        public let tempo: Tempo?

        public init(time: Double, isChange: Bool, text: String?, tempo: Tempo? = nil) {
            (self.time, self.isChange, self.text, self.tempo) = (time, isChange, text, tempo)
        }
    }

    /// `changeWidth` is the room that a mark with a tempo needs, `width` that
    /// of one without.
    public func marks(from: Double, to: Double, pointsPerSecond scale: Double, changeWidth: Double = 104, width: Double = 30) -> [Mark] {
        let changes = parts.dropFirst()
        /// How far the change after a time is.
        func room(_ time: Double) -> Double { (changes.first { $0.time > time + 0.000_01 }.map { $0.time - time } ?? .infinity) * scale }
        /// Those that are too near to the one before only have a line.
        func isShown(_ part: Part) -> Bool { room(part.time) >= changeWidth }
        let ends = to + changeWidth / scale
        let marked = changes.filter { from <= $0.time && $0.time <= ends }.map { Mark(time: $0.time, isChange: true, text: isShown($0) ? rulerText($0.time) : nil,
                                                                                     tempo: isShown($0) ? $0.tempo : nil) }
        let lines = lines(from: from, to: to) { $0.rulerStep(pointsPerSecond: scale) }.compactMap { time -> Mark? in
            let part = part(at: time), isStart = part.bar > 0 && abs(part.time - time) < 0.000_1
            if isStart, isShown(part) { return nil }
            // The new tempo needs the room of others.
            let isCovered = part.bar > 0 && isShown(part) && (time - part.time) * scale < changeWidth
            let next = changes.first { $0.time > time + 0.000_1 && isShown($0) }
            let hasRoom = next.map { ($0.time - time) * scale >= width } ?? true
            return Mark(time: time, isChange: isStart, text: isCovered || !hasRoom ? nil : rulerText(time))
        }
        return (marked.filter { $0.time <= to && !($0.text == nil && lines.map(\.time).contains($0.time)) } + lines).sorted { $0.time < $1.time }
    }

    /// Bar, beat and sixteenth, as Tempo.position.
    public func position(_ seconds: Double) -> String {
        let part = part(at: seconds)
        return part.tempo.position(seconds - part.time, firstBar: part.bar)
    }

    /// "3" where the third bar begins, "3.2" at its second beat.
    public func rulerText(_ seconds: Double) -> String {
        let part = part(at: seconds)
        return part.tempo.rulerText(seconds - part.time, firstBar: part.bar)
    }
}

/// Puts together the tempo of a song from the changes that a file has. There
/// they can be anywhere, here only where a bar begins.
struct TempoCollector {
    var tempo: Tempo
    var changes: [TempoChange] = []
    /// Whether all of them were where a bar begins.
    var isExact = true

    init(_ tempo: Tempo) { self.tempo = tempo }

    /// One after the other, in order. Of several in the same bar the last one
    /// counts.
    mutating func add(at quarter: Double, bpm: Double? = nil, signature: (beats: Int, unit: Int)? = nil) {
        let last = TempoMap(tempo, changes).parts.last!, bars = max(0, (quarter - last.quarter) / last.barLength)
        let new = Tempo(bpm: bpm ?? last.tempo.bpm, beats: signature?.beats ?? last.tempo.beats, unit: signature?.unit ?? last.tempo.unit)
        guard new != last.tempo else { return }
        if abs(bars - bars.rounded()) > 0.001 { isExact = false }
        let bar = last.bar + Int(bars.rounded())
        if bar > last.bar {
            changes.append(TempoChange(bar: bar, tempo: new))
        } else if changes.isEmpty {
            tempo = new
        } else {
            changes[changes.count - 1].tempo = new
        }
    }
}

extension Project {
    public var tempoMap: TempoMap { TempoMap(tempo, tempoChanges) }
    public func tempo(at time: Double) -> Tempo { tempoMap.tempo(at: time) }

    // MARK: - Changing the tempo

    /// Another tempo for the part of the song that a time is in: from the
    /// change before it to the next one.
    public mutating func setTempo(_ new: Tempo, at time: Double) {
        let bar = tempoMap.part(at: time).bar
        guard bar > 0 else { return setTempo(new) }
        keepingBars { project in
            if let index = project.tempoChanges.firstIndex(where: { $0.bar == bar }) { project.tempoChanges[index].tempo = new }
        }
    }

    /// Lets a new part begin at the bar nearest to a time, with the tempo that
    /// is there already. Returns where it begins, or nil if there is nothing
    /// to change: at the beginning, or where one begins.
    @discardableResult
    public mutating func addTempoChange(at time: Double) -> Double? {
        let map = tempoMap, bar = map.bar(at: map.nearestBar(to: time))
        guard bar > 0, !tempoChanges.contains(where: { $0.bar == bar }) else { return nil }
        let start = map.start(ofBar: bar)
        tempoChanges.append(TempoChange(bar: bar, tempo: map.tempo(at: start - 0.001)))
        tempoChanges.sort { $0.bar < $1.bar }
        return start
    }

    /// The tempo before it goes on.
    public mutating func removeTempoChange(bar: Int) {
        keepingBars { $0.tempoChanges.removeAll { $0.bar == bar } }
    }

    /// Changes the tempo so that what is in beats stays in its beats: notes,
    /// clips that follow the tempo and, with these, the sections, chords and lyrics.
    /// Other audio stays where it is, except with `movingAudio`: then it
    /// begins and ends at the same beats, but plays as fast as before.
    mutating func keepingBars(movingAudio: Bool = false, _ change: (inout Project) -> Void) {
        let old = tempoMap
        change(&self)
        let new = tempoMap
        guard new != old else { return }
        let ratio = tempo.bpm == 0 ? 1 : old.parts[0].tempo.bpm / new.parts[0].tempo.bpm
        let isSimple = old.isConstant && new.isConstant
        if isSimple, ratio == 1 { return }
        func moved(_ time: Double) -> Double { isSimple ? time * ratio : new.seconds(at: old.quarters(at: time)) }

        if movingAudio || hasNotes || clips.contains(where: { $0.tempo != nil }) {
            for index in sections.indices { sections[index].start = moved(sections[index].start) }
            for index in chords.indices { chords[index].start = moved(chords[index].start) }
            mapLyrics(moved)
            mapRemarks(moved)
        }
        for row in tracks.indices where tracks[row].instrument != nil {
            for index in tracks[row].clips.indices {
                let clip = tracks[row].clips[index], start = moved(clip.start)
                tracks[row].clips[index].offset = isSimple ? clip.offset * ratio : start - moved(clip.start - clip.offset)
                tracks[row].clips[index].length = isSimple ? clip.length * ratio : moved(clip.end) - start
                tracks[row].clips[index].start = start
            }
            tracks[row].mapAutomation(moved)
        }
        for row in tracks.indices where tracks[row].instrument == nil && (movingAudio || tracks[row].clips.contains(where: { $0.tempo != nil })) {
            for index in tracks[row].clips.indices {
                let own = tracks[row].clips[index].tempo
                guard movingAudio || own != nil else { continue }
                var clip = tracks[row].clips[index]
                let end = moved(clip.end)
                clip.start = moved(clip.start)
                if let own {
                    clip.change(speed: speed(following: own, at: clip.start))
                } else {
                    clip.length = min(end - clip.start, clip.file.flatMap(file).map { $0.length / clip.speed - clip.offset } ?? .infinity)
                    clip.fitFades()
                }
                tracks[row].clips[index] = clip
            }
            tracks[row].clips.sort { $0.start < $1.start }
            if movingAudio || tracks[row].clips.allSatisfy({ $0.tempo != nil }) { tracks[row].mapAutomation(moved) }
        }
        if movingAudio { for strip in buses.map(\.id) + [Self.masterID] { update(track: strip) { $0.mapAutomation(moved) } } }
    }

    /// Puts a clip at another time. With notes it has as many beats there, and
    /// one that follows the tempo is as fast as that is there.
    func carried(_ clip: Clip, to start: Double) -> Clip {
        var new = clip
        new.start = start
        let map = tempoMap
        guard !map.isConstant else { return new }
        if clip.hasNotes {
            let first = map.quarters(at: clip.start), place = map.quarters(at: start)
            new.offset = start - map.seconds(at: place - (first - map.quarters(at: clip.start - clip.offset)))
            new.length = map.seconds(at: place + map.quarters(at: clip.end) - first) - start
        } else if let own = clip.tempo {
            new.change(speed: speed(following: own, at: start))
        }
        return new
    }

    /// Moves a clip along with others, the first of which begins at `first`. So
    /// that they keep their distance, that of what is in beats is in beats.
    func carried(_ clip: Clip, with first: Double, by shift: Double) -> Clip {
        let map = tempoMap
        guard !map.isConstant, clip.hasNotes || clip.tempo != nil else { return carried(clip, to: clip.start + shift) }
        return carried(clip, to: map.seconds(at: map.quarters(at: first + shift) + map.quarters(at: clip.start) - map.quarters(at: first)))
    }

    /// The tempo in the pieces that a song is put together from.
    mutating func arrangeTempo(_ places: [(part: Range<Double>, shift: Double)], _ old: TempoMap) {
        guard !old.isConstant, let first = places.first else { return }
        tempo = old.tempo(at: first.part.lowerBound)
        tempoChanges = []
        for (part, shift) in places {
            let starts = [part.lowerBound] + old.parts.map(\.time).filter { $0 > part.lowerBound + 0.000_1 && $0 < part.upperBound - 0.000_1 }
            for start in starts {
                let map = tempoMap, wanted = old.tempo(at: start), bar = map.bar(at: map.nearestBar(to: start + shift))
                if bar > (tempoChanges.last?.bar ?? 0), wanted != map.parts[map.parts.count - 1].tempo { tempoChanges.append(TempoChange(bar: bar, tempo: wanted)) }
            }
        }
    }

    // MARK: - Notes in it

    /// Where the notes of a clip are counted from, in quarter notes of the
    /// song. It can be before the beginning.
    public func origin(of clip: Clip) -> Double { tempoMap.quarters(at: clip.start - clip.offset) }

    /// What is heard of a clip, in the time of its notes.
    public func heardQuarters(of clip: Clip) -> ClosedRange<Double> {
        let map = tempoMap, start = clip.start - clip.offset
        return quarters(clip.offset, after: start, map)...quarters(clip.offset + clip.length, after: start, map)
    }

    /// Seconds after a time as quarter notes after it.
    func quarters(_ seconds: Double, after time: Double, _ map: TempoMap) -> Double {
        map.isConstant ? seconds / tempo.quarter : map.quarters(at: time + seconds) - map.quarters(at: time)
    }
}

extension Project.Track {
    mutating func mapAutomation(_ time: (Double) -> Double) {
        for automation in automation {
            set(Automation(target: automation.target, points: automation.points.map { .init(time: max(0, time($0.time)), value: $0.value) }))
        }
    }
}
