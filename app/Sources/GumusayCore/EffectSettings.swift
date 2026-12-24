// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The settings of an effect or an instrument that comes with the app, by
/// their names and in their own units. As a text, which a project keeps, it is
/// "threshold=-20;ratio=4"; what is missing is as in a new effect.
public struct EffectSettings: Equatable, Sendable {
    public private(set) var values: [(name: String, value: Double)] = []

    public init(_ text: String) {
        for part in text.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2, let value = Double(pair[1].trimmingCharacters(in: .whitespaces)), value.isFinite else { continue }
            self[pair[0].trimmingCharacters(in: .whitespaces)] = value
        }
    }

    public subscript(name: String) -> Double? {
        get { values.first { $0.name == name }?.value }
        set {
            let index = values.firstIndex { $0.name == name }
            if let index, let newValue {
                values[index].value = newValue
            } else if let newValue {
                values.append((name, newValue))
            } else if let index {
                values.remove(at: index)
            }
        }
    }

    public var text: String { values.map { "\($0.name)=\($0.value)" }.joined(separator: ";") }

    public static func == (a: EffectSettings, b: EffectSettings) -> Bool { a.text == b.text }

    /// Settings to begin with.
    public struct Preset: Hashable, Sendable {
        public let name: String
        public let text: String
    }

    public static func presets(of plugin: String) -> [Preset] {
        switch plugin {
        case "Gumusay:eq": [
            Preset(name: L("Vokal: açık ve net"), text: "lowCut=90;lowFrequency=220;lowGain=-2;secondFrequency=3500;secondGain=2.5;secondWidth=0.8;highFrequency=10000;highGain=3"),
            Preset(name: L("Büyük davul"), text: "lowFrequency=70;lowGain=4;firstFrequency=350;firstGain=-5;secondFrequency=4000;secondGain=4"),
            Preset(name: L("Bas gitar"), text: "lowCut=35;lowFrequency=90;lowGain=2;firstFrequency=300;firstGain=-3;secondFrequency=900;secondGain=2.5"),
            Preset(name: L("Akustik gitar"), text: "lowCut=90;firstFrequency=220;firstGain=-3;secondFrequency=5000;secondGain=2;highFrequency=11000;highGain=2.5"),
            Preset(name: L("Telefon"), text: "lowCut=450;firstFrequency=1200;firstGain=6;highCut=3200"),
        ]
        case "Gumusay:compressor": [
            Preset(name: L("Vokal"), text: "threshold=-24;ratio=3.5;attack=6;release=90;gain=5"),
            Preset(name: L("Davul"), text: "threshold=-20;ratio=4;attack=25;release=80;gain=4"),
            Preset(name: L("Bas gitar"), text: "threshold=-24;ratio=4;attack=15;release=150;gain=6"),
            Preset(name: L("Tüm şarkı, hafifçe"), text: "threshold=-16;ratio=1.8;attack=30;release=200;gain=2"),
            Preset(name: L("Çok sıkı, kuru sesle karışık"), text: "threshold=-40;ratio=10;attack=1;release=80;gain=14;mix=0.4"),
        ]
        case "Gumusay:reverb": [
            Preset(name: L("Oda"), text: "decay=0.5;before=4;tone=8000;lowCut=150;mix=0.2"),
            Preset(name: L("Vokal"), text: "decay=1.6;before=30;tone=9000;lowCut=250;mix=0.22"),
            Preset(name: L("Salon"), text: "decay=2.6;before=25;tone=5500;lowCut=150;mix=0.28"),
            Preset(name: L("Katedral"), text: "decay=6;before=50;tone=4000;lowCut=120;mix=0.35"),
            Preset(name: L("Bus için (yalnızca yankı)"), text: "decay=1.8;before=20;mix=1"),
        ]
        case "Gumusay:delay": [
            Preset(name: L("Vokal"), text: "note=7;feedback=0.25;tone=3500;lowCut=250;mix=0.18"),
            Preset(name: L("Kısa ve tek (slapback)"), text: "note=0;time=110;feedback=0.05;tone=5000;mix=0.3"),
            Preset(name: L("Sağa sola"), text: "note=5;feedback=0.45;sides=1;mix=0.28"),
            Preset(name: L("Eski bant"), text: "note=4;feedback=0.6;tone=2200;lowCut=200;mix=0.3"),
        ]
        case "Gumusay:chorus": [
            Preset(name: L("Geniş ve yavaş"), text: "speed=0.35;depth=0.5;mix=0.6"),
            Preset(name: L("Gitar"), text: "speed=0.9;depth=0.35;mix=0.45"),
            Preset(name: L("Dönen hoparlör"), text: "speed=6;depth=0.6;mix=0.6"),
        ]
        case "Gumusay:drive": [
            Preset(name: L("Hafif sıcaklık"), text: "drive=6;warmth=0.5;tone=14000;mix=0.6"),
            Preset(name: L("Eski bant"), text: "drive=10;warmth=0.4;tone=9000"),
            Preset(name: L("Gitar amfisi"), text: "drive=28;warmth=0.3;tone=4500"),
            Preset(name: L("Kırık"), text: "drive=40;warmth=0;tone=8000;gain=-3"),
        ]
        case "Gumusay:gate": [
            Preset(name: L("Vokal"), text: "threshold=-42;range=-20;attack=1;hold=150;release=200"),
            Preset(name: L("Davul"), text: "threshold=-32;range=-50;attack=0.3;hold=40;release=90"),
            Preset(name: L("Gitar uğultusu"), text: "threshold=-50;range=-60;attack=1;hold=200;release=400"),
        ]
        case "Gumusay:de-esser": [
            Preset(name: L("Kadın vokal"), text: "frequency=6000;threshold=-7;range=-8"),
            Preset(name: L("Erkek vokal"), text: "frequency=4500;threshold=-7;range=-8"),
            Preset(name: L("Çok sert s sesleri"), text: "frequency=5000;threshold=-10;range=-15"),
        ]
        case "Gumusay:ducker": [
            Preset(name: L("Vokale veya konuşmaya yer aç"), text: "threshold=-36;range=-8;attack=40;hold=250;release=400"),
            Preset(name: L("Kick'e yer aç"), text: "threshold=-30;range=-9;attack=2;hold=30;release=140"),
            Preset(name: L("Kick ile pompala"), text: "threshold=-30;range=-24;attack=2;hold=50;release=280"),
            Preset(name: L("Radyo: konuşmacı müziği bastırsın"), text: "threshold=-40;range=-18;attack=120;hold=900;release=900"),
        ]
        default: []
        }
    }

    /// What a setting is called; nil if the plug-in is not one of the app's, or
    /// if it is none that its window shows.
    public static func name(of setting: String, in plugin: String) -> String? {
        guard Plugin.isOwn(plugin) else { return nil }
        return switch setting {
        case "filterFreq": L("Parlaklık")
        case "filterResonance": L("Rezonans")
        case "filterAmount": L("Filtre zarfı")
        case "filterDecay": L("Filtre: sönme")
        case "ampAttack": L("Atak")
        case "ampDecay": L("Sönme")
        case "ampSustain": L("Sürdürme")
        case "ampRelease": L("Bırakma")
        case "distortion": L("Şiddet")
        case "chorusMix": L("Chorus")
        case "delayMix": L("Delay")
        case "reverbMix": L("Reverb")
        case "reverbSize": L("Reverb: oda")
        case "masterLevel": L("Çıkış düzeyi")
        case "root": L("Kök nota")
        case "fine": L("İnce akort")
        case "whole": L("Sonuna kadar çal")
        case "level": L("Çıkış düzeyi")
        case "kick": L("Büyük davul")
        case "snare": L("Trampet")
        case "hats": L("Hi-hat")
        case "toms": L("Tomlar")
        case "cymbals": L("Ziller")
        case "others": L("Perküsyon")
        case "darbuka": L("Darbuka")
        case "bendir": L("Bendir")
        case "davul": L("Asma davul")
        case "bells": L("Ziller ve tef")
        case "congas": L("Bongo ve konga")
        case "tune": L("Akort")
        case "length": L("Uzunluk")
        case "room": L("Oda")
        case "frequency": L("Frekans")
        case "threshold": L("Eşik")
        case "ratio": L("Oran")
        case "attack": L("Atak")
        case "release": L("Bırakma")
        case "hold": L("Tutma")
        case "range": L("Kısma")
        case "gain": L("Çıkış düzeyi")
        case "mix": L("Karışım")
        case "decay": L("Sönme süresi")
        case "before": L("Ön gecikme")
        case "tone": L("Parlaklık")
        case "width": L("Genişlik")
        case "note": L("Nota değeri")
        case "time": L("Zaman")
        case "feedback": L("Tekrar")
        case "sides": L("Sağa sola")
        case "speed": L("Hız")
        case "depth": L("Derinlik")
        case "drive": L("Şiddet")
        case "warmth": L("Sıcaklık")
        case "lowCut": L("Bas kesme")
        case "highCut": L("Tiz kesme")
        case "lowFrequency": L("Bas: frekans")
        case "lowGain": L("Bas: düzey")
        case "firstFrequency": L("Orta 1: frekans")
        case "firstGain": L("Orta 1: düzey")
        case "firstWidth": L("Orta 1: darlık (Q)")
        case "secondFrequency": L("Orta 2: frekans")
        case "secondGain": L("Orta 2: düzey")
        case "secondWidth": L("Orta 2: darlık (Q)")
        case "highFrequency": L("Tiz: frekans")
        case "highGain": L("Tiz: düzey")
        default: nil
        }
    }
}

extension Project {
    /// Of an effect or an instrument that comes with the app.
    public mutating func setState(_ state: String, ofEffect id: UUID) {
        guard let strip = strips.first(where: { $0.chain.contains { $0.id == id } }) else { return }
        update(track: strip.id) { strip in
            if strip.instrument?.id == id { strip.instrument?.state = state }
            for index in strip.effects.indices where strip.effects[index].id == id { strip.effects[index].state = state }
        }
    }
}
