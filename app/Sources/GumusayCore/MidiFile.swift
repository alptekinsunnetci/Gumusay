// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of a Standard MIDI File, by instrument.
public struct MidiFile: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public var name: String
        /// One of General MIDI, from 0; nil if the file does not say.
        public var program: Int?
        public var isDrums: Bool
        public var notes: [Note]
        public var controls: [Control]

        public init(name: String, program: Int? = nil, isDrums: Bool = false, notes: [Note], controls: [Control] = []) {
            (self.name, self.program, self.isDrums, self.notes, self.controls) = (name, program, isDrums, notes, controls)
        }
    }

    public var parts: [Part]
    /// The first tempo and signature; nil if there is none.
    public var tempo: Tempo?
    /// The later ones.
    public var tempoChanges: [TempoChange] = []
    /// Where the sections of the song begin.
    public var marks: [Mark]

    public struct Mark: Equatable, Sendable {
        /// In quarter notes.
        public var time: Double
        public var name: String

        public init(time: Double, name: String) { (self.time, self.name) = (time, name) }
    }

    public init(parts: [Part], tempo: Tempo? = nil, tempoChanges: [TempoChange] = [], marks: [Mark] = []) {
        (self.parts, self.tempo, self.tempoChanges, self.marks) = (parts, tempo, tempoChanges, marks)
    }

    public struct Unreadable: Error {}
    private static let ticks = 480
    private static let drumChannel = 9

    // MARK: Reading

    private struct Reader {
        let bytes: [UInt8]
        var at = 0
        var end: Int

        init(_ bytes: [UInt8]) { (self.bytes, end) = (bytes, bytes.count) }

        mutating func byte() throws -> Int {
            guard at < end else { throw Unreadable() }
            defer { at += 1 }
            return Int(bytes[at])
        }

        mutating func number(_ count: Int) throws -> Int { try (0..<count).reduce(0) { sum, _ in try sum << 8 | byte() } }

        /// Seven bits in each byte; the last one has no eighth.
        mutating func variable() throws -> Int {
            var value = 0
            for _ in 0..<4 {
                let next = try byte()
                value = value << 7 | next & 0x7f
                if next < 0x80 { return value }
            }
            throw Unreadable()
        }

        mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count <= end - at else { throw Unreadable() }
            defer { at += count }
            return bytes[at..<at + count]
        }
    }

    public init(data: Data) throws {
        var file = Reader([UInt8](data))
        guard try file.take(4).elementsEqual("MThd".utf8) else { throw Unreadable() }
        let header = try file.number(4)
        guard header >= 6 else { throw Unreadable() }
        _ = try file.number(4) // the format, and how many tracks there should be
        let division = try file.number(2)
        _ = try file.take(header - 6)
        // Files that count in frames of a film have no beats.
        guard division > 0, division < 0x8000 else { throw Unreadable() }

        parts = []
        marks = []
        var bpm: [(tick: Int, value: Double)] = []
        var signature: [(tick: Int, beats: Int, unit: Int)] = []
        while file.end - file.at >= 8 {
            let isTrack = try file.take(4).elementsEqual("MTrk".utf8)
            // Some files are cut off; what is there counts.
            let length = min(try file.number(4), file.end - file.at)
            var track = Reader(file.bytes)
            (track.at, track.end) = (file.at, file.at + length)
            file.at += length
            if isTrack { try? Self.read(&track, division, &parts, &marks, &bpm, &signature) }
        }
        marks.sort { $0.time < $1.time }
        // At one time the signature comes first, because the bars go by it.
        bpm.sort { $0.tick < $1.tick }
        signature.sort { $0.tick < $1.tick }
        guard !bpm.isEmpty || !signature.isEmpty else { return }
        var found = TempoCollector(Tempo(bpm: bpm.first?.value ?? 120, beats: signature.first?.beats ?? 4, unit: signature.first?.unit ?? 4))
        var signatures = signature.dropFirst()
        func add(before tick: Int) {
            while let next = signatures.first, next.tick <= tick {
                found.add(at: Double(next.tick) / Double(division), signature: (next.beats, next.unit))
                signatures.removeFirst()
            }
        }
        for next in bpm.dropFirst() {
            add(before: next.tick)
            found.add(at: Double(next.tick) / Double(division), bpm: next.value)
        }
        add(before: .max)
        (tempo, tempoChanges) = (found.tempo, found.changes)
    }

    private static func read(_ track: inout Reader, _ division: Int, _ parts: inout [Part], _ marks: inout [Mark], _ bpm: inout [(tick: Int, value: Double)],
                             _ signature: inout [(tick: Int, beats: Int, unit: Int)]) throws {
        var tick = 0, status = 0, name = ""
        var programs: [Int: Int] = [:]
        var open: [Int: [(tick: Int, velocity: Int)]] = [:]
        var notes: [Int: [Note]] = [:]
        var controls: [Int: [Control]] = [:]
        func end(_ channel: Int, _ pitch: Int) {
            guard let start = open[channel << 7 | pitch]?.first else { return }
            open[channel << 7 | pitch]?.removeFirst()
            let length = max(Double(tick - start.tick) / Double(division), Note.shortest)
            notes[channel, default: []].append(Note(start: Double(start.tick) / Double(division), length: length, pitch: pitch, velocity: start.velocity))
        }
        // Also when the track breaks off in the middle.
        defer {
            for (key, starts) in open { for _ in starts { end(key >> 7, key & 0x7f) } }
            for (channel, notes) in notes.sorted(by: { $0.key < $1.key }) {
                parts.append(Part(name: name, program: programs[channel], isDrums: channel == drumChannel,
                                  notes: notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }, controls: controls[channel] ?? []))
            }
        }
        while track.at < track.end {
            tick += try track.variable()
            var first = try track.byte()
            if first >= 0x80 {
                if first < 0xf0 { status = first }
            } else {
                // The status is the one of the event before.
                guard status != 0 else { throw Unreadable() }
                track.at -= 1
                first = status
            }
            let channel = first & 0x0f
            switch first & 0xf0 {
            case 0x80, 0x90:
                let pitch = try track.byte() & 0x7f, velocity = try track.byte() & 0x7f
                if first & 0xf0 == 0x90, velocity > 0 {
                    open[channel << 7 | pitch, default: []].append((tick, velocity))
                } else {
                    end(channel, pitch)
                }
            case 0xc0:
                let program = try track.byte() & 0x7f
                if programs[channel] == nil { programs[channel] = program }
            case 0xd0: _ = try track.byte()
            case 0xa0: _ = try track.number(2)
            case 0xb0, 0xe0:
                let low = try track.byte() & 0x7f, high = try track.byte() & 0x7f
                let isWheel = first & 0xf0 == 0xe0, kind = isWheel ? Control.Kind.bend : Control.Kind(rawValue: low)
                if kind.isKept { controls[channel, default: []].append(Control(kind, at: Double(tick) / Double(division), isWheel ? high << 7 | low : high)) }
            default:
                guard first == 0xff else {
                    _ = try track.take(track.variable())
                    continue
                }
                let kind = try track.byte()
                let data = Array(try track.take(track.variable()))
                var text: String {
                    (String(bytes: data, encoding: .utf8) ?? String(bytes: data, encoding: .isoLatin1) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
                }
                switch kind {
                case 0x03 where name.isEmpty: name = text
                case 0x06 where !text.isEmpty: marks.append(Mark(time: Double(tick) / Double(division), name: text))
                case 0x51 where data.count == 3:
                    let microseconds = data.reduce(0) { $0 << 8 | Int($1) }
                    if microseconds > 0 { bpm.append((tick, (60_000_000_000 / Double(microseconds)).rounded() / 1000)) }
                case 0x58 where data.count >= 2 && data[1] < 7:
                    signature.append((tick, Int(data[0]), 1 << Int(data[1])))
                case 0x2f: return
                default: break
                }
            }
        }
    }

    // MARK: Writing

    /// A file of format 1: the tempo with its changes, and a track for each
    /// part.
    public var data: Data {
        var first: [(Int, [UInt8])] = TempoMap(tempo ?? Tempo(), tempoChanges).parts.flatMap { part in
            let tick = Int((part.quarter * Double(Self.ticks)).rounded()), microseconds = Int((60_000_000 / part.tempo.bpm).rounded())
            return [
                (tick, [0xff, 0x51, 3] + Self.number(microseconds, 3)),
                (tick, [0xff, 0x58, 4, UInt8(part.tempo.beats), UInt8(part.tempo.unit.trailingZeroBitCount), 24, 8]),
            ]
        }
        for mark in marks {
            let name = Array(mark.name.utf8)
            first.append((max(0, Int((mark.time * Double(Self.ticks)).rounded())), [0xff, 0x06] + Self.variable(name.count) + name))
        }
        var file = Array("MThd".utf8) + Self.number(6, 4) + Self.number(1, 2) + Self.number(parts.count + 1, 2) + Self.number(Self.ticks, 2)
        file += Self.track(&first)
        // Every part has a channel, if there are enough.
        let channels = (0..<16).filter { $0 != Self.drumChannel }
        var next = 0
        for part in parts {
            let channel = part.isDrums ? Self.drumChannel : channels[next % channels.count]
            if !part.isDrums { next += 1 }
            let name = Array(part.name.utf8)
            var events: [(Int, [UInt8])] = [(0, [0xff, 0x03] + Self.variable(name.count) + name)]
            if let program = part.program { events.append((0, [0xc0 | UInt8(channel), UInt8(program & 0x7f)])) }
            for note in part.notes {
                let start = max(0, Int((note.start * Double(Self.ticks)).rounded()))
                let end = max(start + 1, Int((note.end * Double(Self.ticks)).rounded()))
                events.append((start, [0x90 | UInt8(channel), UInt8(note.pitch), UInt8(note.velocity)]))
                events.append((end, [0x80 | UInt8(channel), UInt8(note.pitch), 0]))
            }
            for control in part.controls {
                let time = max(0, Int((control.time * Double(Self.ticks)).rounded()))
                events.append((time, control.kind == .bend ? [0xe0 | UInt8(channel), UInt8(control.value & 0x7f), UInt8(control.value >> 7)]
                    : [0xb0 | UInt8(channel), UInt8(control.kind.rawValue), UInt8(control.value)]))
            }
            file += Self.track(&events)
        }
        return Data(file)
    }

    private static func track(_ events: inout [(Int, [UInt8])]) -> [UInt8] {
        // At one time a note ends before a pedal goes down, and that before the
        // next note begins.
        let order = { (event: [UInt8]) in event[0] >= 0xf0 || event[0] & 0xf0 == 0xc0 ? 0 : event[0] < 0x90 ? 1 : event[0] >= 0xb0 ? 2 : 3 }
        events.sort { ($0.0, order($0.1)) < ($1.0, order($1.1)) }
        var bytes: [UInt8] = [], tick = 0
        for (time, event) in events {
            bytes += variable(time - tick) + event
            tick = time
        }
        bytes += [0, 0xff, 0x2f, 0]
        return Array("MTrk".utf8) + number(bytes.count, 4) + bytes
    }

    private static func number(_ value: Int, _ count: Int) -> [UInt8] {
        (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private static func variable(_ value: Int) -> [UInt8] {
        var bytes = [UInt8(value & 0x7f)], rest = value >> 7
        while rest > 0 {
            bytes.insert(UInt8(rest & 0x7f | 0x80), at: 0)
            rest >>= 7
        }
        return bytes
    }
}

extension Project {
    /// What a MIDI file of the project contains: each track with notes as it
    /// sounds, without what is muted.
    public var midiFile: MidiFile {
        let map = tempoMap
        return MidiFile(parts: tracks.compactMap { track in
            guard let instrument = track.instrument else { return nil }
            let notes = track.clips.filter { !$0.mute }.flatMap { clip in
                clip.heardNotes(map).map {
                    Note(start: map.quarters(at: clip.start + $0.start), length: quarters($0.length, after: clip.start + $0.start, map), pitch: $0.pitch, velocity: $0.velocity)
                }
            }
            let controls = track.clips.filter { !$0.mute }.flatMap { clip in
                clip.heardControls(map).map { Control($0.kind, at: map.quarters(at: clip.start + $0.time), $0.value) }
            }
            return notes.isEmpty ? nil : MidiFile.Part(name: track.name, program: instrument.likeGeneralMidi, isDrums: instrument.isDrums, notes: notes, controls: controls)
        }, tempo: tempo, tempoChanges: tempoChanges, marks: sections.map { .init(time: map.quarters(at: $0.start), name: $0.name) })
    }

    /// Adds a track for each part. A project without tracks takes the tempo
    /// of the file.
    public mutating func add(_ midi: MidiFile, name: String, instrument: (MidiFile.Part) -> Effect) {
        if tracks.isEmpty {
            if let tempo = midi.tempo { keepingBars { ($0.tempo, $0.tempoChanges) = (tempo, midi.tempoChanges) } }
            if sections.isEmpty { for mark in midi.marks { addSection(mark.name, at: tempoMap.seconds(at: mark.time)) } }
        }
        let map = tempoMap
        for part in midi.parts {
            let instrument = instrument(part)
            let id = addTrack(name: !part.name.isEmpty ? part.name : midi.parts.count == 1 ? name : instrument.name, instrument: instrument)
            guard let end = part.notes.map(\.end).max(),
                  let clip = addClip(on: id, start: 0, length: max(map.start(ofBar: 1), map.barEnd(at: map.seconds(at: end)))) else { continue }
            setNotes(part.notes, of: clip)
            setControls(part.controls, of: clip)
        }
    }

    /// Puts recorded notes on a track; their times are from `start` on, in
    /// quarter notes of the tempo at the beginning. Returns the clip.
    public mutating func addTake(_ notes: [Note], controls: [Control] = [], on track: UUID, start: Double, length: Double) -> UUID? {
        guard let clip = addClip(on: track, start: start, length: length) else { return nil }
        let map = tempoMap
        setNotes(map.isConstant ? notes : notes.map { note in
            var note = note
            let (from, long) = (note.start * tempo.quarter, note.length * tempo.quarter)
            (note.start, note.length) = (quarters(from, after: start, map), quarters(long, after: start + from, map))
            return note
        }, of: clip)
        setControls(map.isConstant ? controls : controls.map { Control($0.kind, at: quarters($0.time * tempo.quarter, after: start, map), $0.value) }, of: clip)
        return clip
    }
}

extension Project.Effect {
    /// The number of a sound of General MIDI.
    public var generalMidi: Int? { plugin.hasPrefix("GM:") ? Int(plugin.dropFirst(3)) : nil }
    /// The one that is most like it, for other programs; nil if none is.
    public var likeGeneralMidi: Int? {
        switch plugin {
        case "Gumusay:electric-piano": 4
        case "Gumusay:bells": 14
        case "Gumusay:organ": 16
        case "Gumusay:pluck": 24
        case "Gumusay:bass": 38
        case "Gumusay:sub-bass": 39
        case "Gumusay:strings": 48
        case "Gumusay:lead": 81
        case "Gumusay:pad": 89
        default: generalMidi
        }
    }
    public var isDrums: Bool { plugin == "GM:drums" || plugin.hasPrefix("Gumusay:") && plugin.hasSuffix("drums") }
}

/// Playing with the keys of the computer. The numbers of the keys are those
/// of their places, so it is the same row on every keyboard: A is a C, W the
/// black key next to it, as in Logic and GarageBand.
public enum TypingKeyboard {
    private static let places: [UInt16] = [0, 13, 1, 14, 2, 3, 17, 5, 16, 4, 32, 38, 40, 31, 37, 35, 41, 39]
    public static let octaves = 0...8

    public enum Action: Equatable, Sendable { case note(Int), lower, higher }

    /// What a key does. Octave 3 begins with the C in the middle.
    public static func action(ofKey code: UInt16, octave: Int) -> Action? {
        switch code {
        case 6: return .lower // Z
        case 7: return .higher // X
        default:
            guard let place = places.firstIndex(of: code) else { return nil }
            let pitch = 12 * (octave + 2) + place
            return pitch < 128 ? .note(pitch) : nil
        }
    }
}
