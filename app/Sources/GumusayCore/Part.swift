// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What the AI can add to a song. The raw value is the name the model has
/// learned.
public enum PartInstrument: String, CaseIterable, Identifiable, Sendable {
    case drums, percussion, bass, guitar, keyboard, synth, strings, brass, woodwinds, vocals
    case backingVocals = "backing_vocals"

    /// It needs lyrics.
    public var sings: Bool { self == .vocals || self == .backingVocals }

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
        case .vocals: L("Vokal")
        case .backingVocals: L("Geri vokal")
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
        case .vocals: "clear warm lead vocal with a catchy melody that fits the chords"
        case .backingVocals: "soft backing vocal harmonies that fit the chords"
        }
    }
}

/// The key of a song.
public struct Key: Hashable, Codable, Sendable {
    public static let notes = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    public static let all = [false, true].flatMap { minor in notes.indices.map { Key(note: $0, minor: minor) } }

    /// 0 is C, 11 is B.
    public let note: Int
    public let minor: Bool

    public init(note: Int, minor: Bool) {
        self.note = note
        self.minor = minor
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let note = try values.decode(Int.self, forKey: .note)
        self.init(note: (note % 12 + 12) % 12, minor: try values.decode(Bool.self, forKey: .minor))
    }

    public var name: String { minor ? L("%@ minör", Self.notes[note]) : L("%@ majör", Self.notes[note]) }
    /// "Am" or "Eb".
    public var symbol: String { Self.notes[note] + (minor ? "m" : "") }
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
    /// Only for those that sing, and the language they are in: a code such as
    /// "en".
    public var lyrics = "", language = "en"
    /// nil if the model is to hear it.
    public var key: Key?
    /// The part of the song that it hears and plays along with, in seconds.
    public var start, length: Double
    public var tempo: Tempo
    /// Another number gives another part.
    public var seed: UInt32
    /// In a part that is there already only this is to be new, in seconds.
    /// The rest between `start` and the end is what the model goes by.
    public private(set) var passage: Range<Double>?

    public init(instrument: PartInstrument, description: String = "", key: Key? = nil, start: Double, length: Double, tempo: Tempo, seed: UInt32) {
        self.instrument = instrument
        self.description = description
        self.key = key
        self.start = start
        self.length = length
        self.tempo = tempo
        self.seed = seed
    }

    /// Rewrites a passage of a part. The model hears this much before and
    /// after it, if the song is as long.
    public static let surroundings = 16.0

    public static func rewriting(_ passage: Range<Double>, songLength: Double, instrument: PartInstrument, description: String = "",
                                 key: Key? = nil, tempo: Tempo, seed: UInt32) -> PartRequest {
        let start = max(0, passage.lowerBound - surroundings), end = max(passage.upperBound, min(songLength, passage.upperBound + surroundings))
        var request = PartRequest(instrument: instrument, description: description, key: key, start: start, length: end - start, tempo: tempo, seed: seed)
        request.passage = passage
        return request
    }

    /// For the AI service.
    var arguments: [String] {
        let words = description.trimmingCharacters(in: .whitespacesAndNewlines)
        var arguments = ["part", "--instrument", instrument.rawValue, "--description", words.isEmpty ? instrument.description : words,
                         "--seed", String(seed), "--from", String(start), "--length", String(length), "--tempo", String(Int(tempo.bpm.rounded()))]
        // The model knows only these, and what they are beats of does not matter.
        if [2, 3, 4, 6].contains(tempo.beats) { arguments += ["--beats", String(tempo.beats)] }
        if let key { arguments += ["--key", key.text] }
        let sung = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        if instrument.sings, !sung.isEmpty { arguments += ["--lyrics", sung, "--language", language] }
        if let passage { arguments += ["--new-from", String(passage.lowerBound), "--new-length", String(passage.upperBound - passage.lowerBound)] }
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
    /// This much before and after a new passage is of the new file too. The
    /// AI service lets the old sound turn into the new one there.
    static let seam = 0.75

    /// Puts a part whose passage is new in the place of the old one. The file
    /// begins at the start of the request. Returns the new clip.
    public mutating func rewrite(_ request: PartRequest, on track: UUID, with file: AudioFile) -> UUID? {
        guard let passage = request.passage, let row = tracks.firstIndex(where: { $0.id == track }), tracks[row].instrument == nil else { return nil }
        let start = max(request.start, passage.lowerBound - Self.seam)
        let end = min(request.start + file.length, passage.upperBound + Self.seam)
        guard end - start >= Self.shortestClip else { return nil }
        var clip = Clip(file: file.id, start: start, offset: start - request.start, length: end - start)
        let old = tracks[row].clips.first { $0.start < start + 0.000_1 && $0.end > end - 0.000_1 }
        if let old, old.file != nil, !old.isStretched, old.gain == 0 {
            // What was there stays a take, and so do its own takes.
            var takes = old.takes.isEmpty ? [Clip.Take(file: old.file, origin: old.offset)] : old.takes
            let passage = old.start - old.offset + takes[old.take].origin
            takes.append(Clip.Take(file: file.id, origin: passage - request.start))
            (clip.takes, clip.take) = (takes, takes.count - 1)
        }
        place(clip, on: row)
        return clip.id
    }

    /// Puts what the AI wrote on a new track at the end. If it wrote several,
    /// they are takes, and the first is heard. Returns the new clip.
    @discardableResult
    public mutating func addParts(_ files: [AudioFile], name: String, start: Double) -> UUID? {
        guard let first = files.first else { return nil }
        var clip = Clip(file: first.id, start: start, length: files.map(\.length).max() ?? 0)
        if files.count > 1 { clip.takes = files.map { Clip.Take(file: $0.id) } }
        tracks.append(Track(name: name, clips: [clip]))
        return clip.id
    }
}
