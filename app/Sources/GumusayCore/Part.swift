// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What the AI can add to a song. The raw value is the name the model has
/// learned. It also knows vocals, but those need lyrics.
public enum PartInstrument: String, CaseIterable, Identifiable, Sendable {
    case drums, percussion, bass, guitar, keyboard, synth, strings, brass, woodwinds

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .drums: L("Davul")
        case .percussion: L("Perküsyon")
        case .bass: L("Bas")
        case .guitar: L("Gitar")
        case .keyboard: L("Klavye")
        case .synth: L("Synth")
        case .strings: L("Yaylılar")
        case .brass: L("Bakır üflemeliler")
        case .woodwinds: L("Tahta üflemeliler")
        }
    }

    /// What the model is told when the user says nothing, in the language it
    /// understands best.
    public var description: String {
        switch self {
        case .drums: "tight acoustic drum kit with kick, snare and hi-hat, steady groove"
        case .percussion: "light hand percussion with shaker and congas, steady groove"
        case .bass: "warm electric bass guitar that follows the root notes of the chords, steady groove"
        case .guitar: "clean electric guitar playing the chords of the song"
        case .keyboard: "electric piano playing the chords of the song"
        case .synth: "soft analog synth playing a simple melody that fits the chords"
        case .strings: "string section with long sustained chords"
        case .brass: "brass section with short accents that fit the chords"
        case .woodwinds: "flute playing a simple melody that fits the chords"
        }
    }
}

/// The key of a song.
public struct Key: Hashable, Sendable {
    public static let notes = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    public static let all = [false, true].flatMap { minor in notes.indices.map { Key(note: $0, minor: minor) } }

    /// 0 is C, 11 is B.
    public let note: Int
    public let minor: Bool

    public init(note: Int, minor: Bool) {
        self.note = note
        self.minor = minor
    }

    public var name: String { minor ? L("%@ minör", Self.notes[note]) : L("%@ majör", Self.notes[note]) }
    /// For the model.
    var text: String { "\(Self.notes[note]) \(minor ? "minor" : "major")" }
}

/// A part that the AI is to write for a song.
public struct PartRequest: Equatable, Sendable {
    /// In seconds; what is longer would take too much time and memory.
    public static let longest = 300.0

    public var instrument: PartInstrument
    /// How it is to play; may be empty.
    public var description: String
    /// nil if the model is to hear it.
    public var key: Key?
    /// The part of the song that it hears and plays along with, in seconds.
    public var start, length: Double
    public var tempo: Tempo
    /// Another number gives another part.
    public var seed: UInt32

    public init(instrument: PartInstrument, description: String = "", key: Key? = nil, start: Double, length: Double, tempo: Tempo, seed: UInt32) {
        self.instrument = instrument
        self.description = description
        self.key = key
        self.start = start
        self.length = length
        self.tempo = tempo
        self.seed = seed
    }

    /// For the AI service.
    var arguments: [String] {
        let words = description.trimmingCharacters(in: .whitespacesAndNewlines)
        var arguments = ["part", "--instrument", instrument.rawValue, "--description", words.isEmpty ? instrument.description : words,
                         "--seed", String(seed), "--from", String(start), "--length", String(length), "--tempo", String(Int(tempo.bpm.rounded()))]
        // The model knows only these, and what they are beats of does not matter.
        if [2, 3, 4, 6].contains(tempo.beats) { arguments += ["--beats", String(tempo.beats)] }
        if let key { arguments += ["--key", key.text] }
        return arguments
    }
}

/// ACE-Step 1.5, the model that writes parts. Its base model is the only one
/// that can add an instrument to a song it hears.
public enum PartModel {
    public static let author = "ACE Studio, StepFun"
    public static let license = "MIT"
    /// In bytes; the service checks the SHA-256 of each file.
    public static let downloadSize: Int64 = 6_669_355_440
    public static let source = URL(string: "https://huggingface.co/ACE-Music/acestep-v15-base")!
    public static let licenseSource = URL(string: "https://github.com/ace-step/ACE-Step-1.5/blob/main/LICENSE")!
}

extension Project {
    /// Puts what the AI wrote on new tracks at the end. If it wrote several,
    /// only the first is heard. Returns the new clips.
    @discardableResult
    public mutating func addParts(_ files: [AudioFile], name: String, start: Double) -> [UUID] {
        files.enumerated().map { index, file in
            let clip = Clip(file: file.id, start: start, length: file.length)
            var track = Track(name: files.count == 1 ? name : "\(name) \(index + 1)", clips: [clip])
            track.mute = index > 0
            tracks.append(track)
            return clip.id
        }
    }
}
