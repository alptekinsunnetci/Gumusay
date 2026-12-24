// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A new song that the AI is to write from words. The model is the one that
/// also writes parts (PartModel).
public struct SongWish: Equatable, Sendable {
    public static let lengths = [30.0, 60, 90, 120, 180, 240]

    /// How it sounds; the model knows English best.
    public var description: String
    /// Nobody sings if there are none.
    public var lyrics: String
    /// What the lyrics are in: a code such as "en".
    public var language: String
    /// In seconds.
    public var length: Double
    /// nil if the model is to choose.
    public var tempo: Tempo?
    public var key: Key?
    /// Another number gives another song.
    public var seed: UInt32

    public init(description: String, lyrics: String = "", language: String = "en", length: Double, tempo: Tempo? = nil, key: Key? = nil, seed: UInt32) {
        (self.description, self.lyrics, self.language, self.length) = (description, lyrics, language, length)
        (self.tempo, self.key, self.seed) = (tempo, key, seed)
    }

    /// Those that the model can sing in.
    public static let languages = [
        "ar", "az", "bg", "bn", "ca", "cs", "da", "de", "el", "en", "es", "fa", "fi", "fr", "he", "hi", "hr", "ht", "hu", "id", "is", "it", "ja", "ko",
        "la", "lt", "ms", "ne", "nl", "no", "pa", "pl", "pt", "ro", "ru", "sa", "sk", "sr", "sv", "sw", "ta", "te", "th", "tl", "tr", "uk", "ur", "vi",
        "yue", "zh",
    ]

    /// A beginning for the description.
    public enum Style: String, CaseIterable, Identifiable, Sendable {
        case pop, rock, anatolian, electronic, hipHop, lofi, jazz, acoustic, cinematic

        public var id: String { rawValue }

        public var name: String {
            switch self {
            case .pop: L("Pop")
            case .rock: L("Rock")
            case .anatolian: L("Anadolu rock")
            case .electronic: L("Elektronik")
            case .hipHop: L("Hip hop")
            case .lofi: L("Lo-fi")
            case .jazz: L("Caz")
            case .acoustic: L("Akustik")
            case .cinematic: L("Film müziği")
            }
        }

        public var description: String {
            switch self {
            case .pop: "warm modern pop, clear vocal, bright piano, electric bass, punchy drums, catchy chorus, hopeful"
            case .rock: "energetic rock, distorted electric guitars, driving bass, powerful live drums, raw vocal"
            case .anatolian: "Anatolian rock, Turkish psychedelic folk, electric saz, fuzz guitar, funky bass, live drums, emotional vocal"
            case .electronic: "melodic house, warm synth pads, plucked lead, deep bass, four on the floor kick, uplifting"
            case .hipHop: "modern hip hop, deep 808 bass, crisp drums, dark piano melody, confident rap vocal"
            case .lofi: "lofi hip hop, dusty drums, mellow electric piano, warm bass, relaxed, nostalgic"
            case .jazz: "smooth jazz trio, upright bass, brushed drums, warm piano, late night club"
            case .acoustic: "intimate acoustic ballad, fingerpicked guitar, soft strings, breathy vocal"
            case .cinematic: "cinematic orchestral, slow strings, french horns, deep percussion, building to an epic climax"
            }
        }
    }

    /// For the AI service.
    var arguments: [String] {
        let words = description.trimmingCharacters(in: .whitespacesAndNewlines), sung = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        var arguments = ["song", "--description", words.isEmpty ? Style.pop.description : words, "--seed", String(seed), "--length", String(length)]
        if !sung.isEmpty { arguments += ["--lyrics", sung, "--language", language] }
        if let tempo {
            arguments += ["--tempo", String(Int(tempo.bpm.rounded()))]
            if [2, 3, 4, 6].contains(tempo.beats) { arguments += ["--beats", String(tempo.beats)] }
        }
        if let key { arguments += ["--key", key.text] }
        return arguments
    }
}
