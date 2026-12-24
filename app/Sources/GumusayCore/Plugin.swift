// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// An effect or an instrument of this Mac.
public struct Plugin: Hashable, Sendable {
    /// The same on every Mac; begins with the format, as in "VST3:1a2b3c".
    public let identifier: String
    public let name: String
    public let maker: String
    public let isInstrument: Bool

    public init(identifier: String, name: String, maker: String, isInstrument: Bool = false) {
        (self.identifier, self.name, self.maker, self.isInstrument) = (identifier, name, maker, isInstrument)
    }

    /// It comes with the app or with macOS, and has no window of its own.
    public var isBuiltIn: Bool { identifier.hasPrefix("Gumusay:") || identifier.hasPrefix("GM:") }

    var format: String { identifier.hasPrefix("VST3:") ? "VST3" : "AU" }

    /// The effects and instruments that come with the app. The project knows
    /// their settings, so that changing them can be undone.
    public static func isOwn(_ identifier: String) -> Bool { identifier.hasPrefix("Gumusay:") }

    /// The names of what comes with the app.
    public static func name(ofBuiltIn identifier: String) -> String? {
        switch identifier {
        case "Gumusay:drums": L("Davul seti")
        case "Gumusay:deep-drums": L("Elektronik davul")
        case "Gumusay:hand-drums": L("El davulları (darbuka, bendir…)")
        case "Gumusay:electric-piano": L("Elektrikli piyano")
        case "Gumusay:organ": L("Org")
        case "Gumusay:bells": L("Çanlar")
        case "Gumusay:pluck": L("Tını (pluck)")
        case "Gumusay:bass": L("Synth bas")
        case "Gumusay:sub-bass": L("Alt bas (sub)")
        case "Gumusay:lead": L("Solo synth")
        case "Gumusay:strings": L("Yaylılar")
        case "Gumusay:pad": L("Sıcak zemin (pad)")
        case "Gumusay:sampler": L("Örnekleyici")
        case "Gumusay:eq": L("Ekolayzer")
        case "Gumusay:compressor": L("Kompresör")
        case "Gumusay:reverb": L("Reverb")
        case "Gumusay:delay": L("Delay")
        case "Gumusay:chorus": L("Chorus")
        case "Gumusay:drive": L("Drive")
        case "Gumusay:gate": L("Gate")
        case "Gumusay:de-esser": L("De-esser (sert s sesleri)")
        case "Gumusay:ducker": L("Ducker (başka kanala yer aç)")
        case "Gumusay:amp": L("Gitar amfisi")
        case "Gumusay:limiter": L("Limiter")
        case "Gumusay:tremolo": L("Tremolo")
        case "Gumusay:phaser": L("Phaser")
        case "Gumusay:width": L("Stereo genişliği")
        default: nil
        }
    }

    public struct Group: Equatable, Sendable {
        public let maker: String
        public let plugins: [Entry]
    }

    public struct Entry: Equatable, Sendable {
        /// With the format if there are two of this name.
        public let title: String
        public let plugin: Plugin
    }

    /// For a menu: by maker, and those without one at the end.
    public static func groups(_ plugins: [Plugin]) -> [Group] {
        // One maker can write itself differently in different formats.
        let makers = Dictionary(grouping: plugins) { $0.maker.trimmingCharacters(in: .whitespaces).lowercased() }
        return makers
            .sorted { ($0.key.isEmpty ? 1 : 0, $0.key) < ($1.key.isEmpty ? 1 : 0, $1.key) }
            .map { _, plugins in
                let names = Dictionary(grouping: plugins, by: \.name)
                return Group(maker: plugins[0].maker.trimmingCharacters(in: .whitespaces), plugins: plugins.map {
                    Entry(title: names[$0.name]!.count > 1 ? "\($0.name) (\($0.format))" : $0.name, plugin: $0)
                })
            }
    }
}
