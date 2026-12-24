// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Effects that make a sound together, in their order: the ready ones of the
/// app, and those that somebody kept.
public struct EffectChain: Codable, Equatable, Identifiable, Sendable {
    public var name: String
    public var effects: [Project.Effect]
    public var id: String { name }

    public init(name: String, effects: [Project.Effect]) { (self.name, self.effects) = (name, effects) }

    /// The one of a track. What it follows belongs to its project.
    public init(name: String, of strip: Project.Track) {
        self.init(name: name, effects: strip.effects.map { effect in
            var effect = effect
            effect.key = nil
            return effect
        })
    }

    /// What it is for.
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case voice, drums, bass, guitar, keys, song

        public var id: String { rawValue }

        public var name: String {
            switch self {
            case .voice: L("Vokal ve konuşma")
            case .drums: L("Davul")
            case .bass: L("Bas")
            case .guitar: L("Gitar ve saz")
            case .keys: L("Klavye ve synth")
            case .song: L("Tüm şarkı")
            }
        }

        /// What a track seems to be; nil if nothing says it.
        public init?(of strip: Project.Track) {
            if strip.id == Project.masterID {
                self = .song
                return
            }
            switch MixBalance.namedRole(of: strip) {
            case .vocals, .backing: self = .voice
            case .drums: self = .drums
            case .bass: self = .bass
            case .other, .none?, nil:
                let words = MixBalance.words(in: strip.name + " " + (strip.instrument?.name ?? ""))
                func has(_ beginnings: String...) -> Bool { words.contains { word in beginnings.contains { word.hasPrefix($0) } } }
                if has("gitar", "guitar", "saz", "baglama", "ud", "cura", "tambur", "mandolin", "banjo", "ukulele") {
                    self = .guitar
                } else if has("piyano", "piano", "keys", "klavye", "synth", "pad", "organ", "org", "arp", "lead", "strings", "yayli") {
                    self = .keys
                } else {
                    return nil
                }
            }
        }

        /// What the assistant calls its chains, in their order.
        var words: [String] {
            switch self {
            case .voice: ["clear_voice", "warm_voice", "rap_voice", "dreamy_voice", "podcast", "telephone"]
            case .drums: ["big_drums", "crushed_drums", "lofi_tape", "room_drums"]
            case .bass: ["solid_bass", "dirty_bass", "bass_amp"]
            case .guitar: ["acoustic", "clean_electric", "crunch", "rock_solo", "metal_rhythm"]
            case .keys: ["electric_piano", "wide_and_far", "piano_under_voice"]
            case .song: ["light_polish", "warm_and_loud", "safety"]
            }
        }

        public var chains: [EffectChain] {
            switch self {
            case .voice: [
                .ready(L("Açık ve net"), [("eq", "lowCut=90;lowFrequency=220;lowGain=-2;secondFrequency=3500;secondGain=2.5;secondWidth=0.8;highFrequency=10000;highGain=3"),
                                          ("compressor", "threshold=-24;ratio=3.5;attack=6;release=90;gain=7.5"), ("de-esser", "frequency=6000;threshold=-7;range=-8")]),
                .ready(L("Sıcak ve yakın"), [("eq", "lowCut=70;lowFrequency=180;lowGain=1.5;firstFrequency=400;firstGain=-2;highFrequency=9000;highGain=1.5"),
                                            ("compressor", "threshold=-26;ratio=3;attack=12;release=140;gain=8"), ("drive", "drive=5;warmth=0.6;tone=12000;mix=0.4"),
                                            ("de-esser", "frequency=6000;threshold=-7;range=-6")]),
                .ready(L("Rap: önde ve sıkı"), [("eq", "lowCut=100;firstFrequency=300;firstGain=-3;secondFrequency=4000;secondGain=3;highFrequency=11000;highGain=2"),
                                                ("compressor", "threshold=-28;ratio=6;attack=2;release=60;gain=11.5"), ("de-esser", "frequency=5500;threshold=-8;range=-9"),
                                                ("drive", "drive=6;warmth=0.3;tone=14000;mix=0.3")]),
                .ready(L("Rüya gibi"), [("eq", "lowCut=130;highFrequency=10000;highGain=4"), ("compressor", "threshold=-24;ratio=3;attack=8;release=120;gain=8.5"),
                                       ("de-esser", "frequency=6000;threshold=-8;range=-9"), ("chorus", "speed=0.35;depth=0.35;mix=0.25"),
                                       ("delay", "note=7;feedback=0.35;tone=3500;lowCut=250;mix=0.2"), ("reverb", "decay=2.8;before=40;tone=7000;lowCut=250;mix=0.3")]),
                .ready(L("Konuşma ve podcast"), [("gate", "threshold=-50;range=-12;attack=1;hold=300;release=300"),
                                                ("eq", "lowCut=80;lowFrequency=150;lowGain=1.5;firstFrequency=350;firstGain=-2;secondFrequency=3500;secondGain=2"),
                                                ("compressor", "threshold=-24;ratio=4;attack=5;release=120;gain=8"), ("de-esser", "frequency=5500;threshold=-7;range=-8"),
                                                ("limiter", "push=0;ceiling=-1;release=100")]),
                .ready(L("Telefon"), [("eq", "lowCut=450;firstFrequency=1200;firstGain=6;highCut=3200"), ("drive", "drive=14;warmth=0.2;tone=5000;mix=0.6;gain=-3")]),
            ]
            case .drums: [
                .ready(L("Dolgun ve parlak"), [("eq", "lowFrequency=70;lowGain=3;firstFrequency=400;firstGain=-3;highFrequency=9000;highGain=2.5"),
                                              ("compressor", "threshold=-20;ratio=4;attack=25;release=80;gain=3")]),
                .ready(L("Ezilmiş"), [("compressor", "threshold=-38;ratio=10;attack=1;release=80;gain=18;mix=0.45"), ("drive", "drive=8;warmth=0.4;tone=12000;mix=0.5")]),
                .ready(L("Eski bant (lo-fi)"), [("eq", "lowCut=60;highCut=7000"), ("drive", "drive=12;warmth=0.5;tone=5000;gain=-2"),
                                               ("compressor", "threshold=-24;ratio=4;attack=10;release=150;gain=9.5")]),
                .ready(L("Büyük oda"), [("compressor", "threshold=-20;ratio=3;attack=20;release=120;gain=4"), ("reverb", "decay=0.9;before=8;tone=7000;lowCut=200;mix=0.22")]),
            ]
            case .bass: [
                .ready(L("Düz ve sağlam"), [("eq", "lowCut=35;lowFrequency=90;lowGain=2;firstFrequency=300;firstGain=-3;secondFrequency=900;secondGain=2"),
                                           ("compressor", "threshold=-24;ratio=4;attack=15;release=150;gain=6.5")]),
                .ready(L("Kirli, küçük hoparlörde de duyulur"), [("compressor", "threshold=-24;ratio=5;attack=10;release=120;gain=6.5"), ("drive", "drive=16;warmth=0.5;tone=4000;mix=0.5;gain=-2")]),
                .ready(L("Bas amfisi"), [("compressor", "threshold=-22;ratio=3;attack=12;release=140;gain=3"), ("amp", "drive=14;bass=3;middle=1;cabinet=2")]),
            ]
            case .guitar: [
                .ready(L("Akustik gitar veya saz"), [("eq", "lowCut=90;firstFrequency=220;firstGain=-3;secondFrequency=5000;secondGain=2;highFrequency=11000;highGain=2.5"),
                                                    ("compressor", "threshold=-20;ratio=2.5;attack=15;release=150;gain=4.5"), ("reverb", "decay=1.2;before=15;tone=7000;lowCut=200;mix=0.15")]),
                .ready(L("Temiz elektro"), [("gate", "threshold=-55;range=-40;attack=1;hold=200;release=400"), ("amp", "drive=8;treble=3;cabinet=0"),
                                           ("chorus", "speed=0.9;depth=0.35;mix=0.35"), ("reverb", "decay=1.4;before=10;tone=6000;lowCut=200;mix=0.18")]),
                .ready(L("Hafif kırık (crunch)"), [("gate", "threshold=-50;range=-60;attack=1;hold=200;release=400"), ("amp", "drive=26;middle=2;cabinet=0;gain=-9.5"),
                                                  ("delay", "note=0;time=110;feedback=0.05;tone=5000;mix=0.2")]),
                .ready(L("Rock solo"), [("gate", "threshold=-50;range=-60;attack=1;hold=200;release=400"), ("amp", "drive=38;bass=-1;middle=4;treble=1;cabinet=1;gain=-12"),
                                       ("delay", "note=7;feedback=0.3;tone=3500;lowCut=250;mix=0.22"), ("reverb", "decay=2;before=25;tone=5500;lowCut=200;mix=0.18")]),
                .ready(L("Metal ritim"), [("gate", "threshold=-46;range=-70;attack=0.5;hold=60;release=120"), ("eq", "lowCut=80"), ("amp", "drive=50;bass=4;middle=-6;treble=4;cabinet=1;gain=-12")]),
            ]
            case .keys: [
                .ready(L("Elektrikli piyano"), [("drive", "drive=6;warmth=0.6;tone=9000;mix=0.5;gain=6"), ("phaser", "speed=0.6;depth=0.5;feedback=0.2;width=1"),
                                               ("tremolo", "speed=4;depth=0.3;sides=1")]),
                .ready(L("Geniş ve uzak"), [("eq", "lowCut=150"), ("chorus", "speed=0.35;depth=0.5;mix=0.5"), ("reverb", "decay=3.5;before=30;tone=6000;lowCut=200;mix=0.32"),
                                           ("width", "width=1.4;monoBelow=140")]),
                .ready(L("Vokale yer bırakan piyano"), [("eq", "lowCut=100;firstFrequency=350;firstGain=-3;secondFrequency=3000;secondGain=-2.5;secondWidth=1"),
                                                       ("compressor", "threshold=-22;ratio=2.5;attack=20;release=150;gain=5")]),
            ]
            case .song: [
                .ready(L("Hafif cila"), [("eq", "lowFrequency=100;lowGain=1;highFrequency=10000;highGain=1"), ("compressor", "threshold=-16;ratio=1.8;attack=30;release=200;gain=1"),
                                        ("limiter", "push=0;ceiling=-1;release=150")]),
                .ready(L("Sıcak ve yüksek"), [("drive", "drive=4;warmth=0.5;tone=16000;mix=0.4"), ("compressor", "threshold=-18;ratio=2;attack=30;release=180;gain=2"),
                                             ("width", "width=1.1;monoBelow=120"), ("limiter", "push=5;ceiling=-1;release=100")]),
                .ready(L("Yalnızca güvenlik"), [("limiter", "push=0;ceiling=-0.5;release=80")]),
            ]
            }
        }
    }

    /// The ready one that the assistant calls so.
    public static func named(_ word: String) -> EffectChain? {
        for kind in Kind.allCases { if let index = kind.words.firstIndex(of: word) { return kind.chains[index] } }
        return nil
    }

    private static func ready(_ name: String, _ effects: [(kind: String, settings: String)]) -> EffectChain {
        EffectChain(name: name, effects: effects.map { kind, settings in
            let plugin = "Gumusay:" + kind
            var effect = Project.Effect(plugin: plugin, name: Plugin.name(ofBuiltIn: plugin) ?? "")
            effect.state = settings
            return effect
        })
    }
}

extension Project {
    /// Puts a chain in place of the effects of a track, a bus or the master.
    public mutating func setChain(_ chain: EffectChain, of strip: UUID) {
        let follows = likelyKey(for: strip)
        update(track: strip) { strip in
            for effect in strip.effects { strip.removeEffect(effect.id) }
            strip.effects = chain.effects.map { old in
                var effect = Effect(plugin: old.plugin, name: old.name)
                (effect.state, effect.on) = (old.state, old.on)
                if effect.plugin == Plugin.ducker { effect.key = follows }
                return effect
            }
        }
    }
}

/// The chains that somebody kept, in a file of the app.
public struct ChainStore: Sendable {
    private let file: URL

    public init(file: URL) { self.file = file }

    /// By name. None if there is no file, or one that cannot be read.
    public var all: [EffectChain] {
        ((try? read()) ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func read() throws -> [EffectChain] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([EffectChain].self, from: Data(contentsOf: file))
    }

    /// One of the same name is replaced.
    public func save(_ chain: EffectChain) throws { try write(read().filter { $0.name != chain.name } + [chain]) }
    public func remove(_ name: String) throws { try write(read().filter { $0.name != name }) }

    private func write(_ chains: [EffectChain]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(chains).write(to: file, options: .atomic)
    }
}
