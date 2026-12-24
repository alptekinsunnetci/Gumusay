// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension DAWProject {
    /// What DAWproject itself knows of an equalizer, a compressor or a gate,
    /// so that programs without ours can use their own instead.
    struct StandardEffect: Equatable {
        struct Value: Equatable {
            let name: String
            let value: Double
            let unit: String
            var range: ClosedRange<Double> = 0...0
        }

        struct Band: Equatable {
            let type: String
            var on = true
            let values: [Value]
        }

        var bands: [Band] = []
        var values: [Value] = []

        /// A setting of one of our effects and what it is called in the
        /// format. scripts/check-presets.py compares the numbers with the
        /// engine.
        private struct Setting {
            let element, name, unit: String
            let range: ClosedRange<Double>
            let usual: Double
            init(_ element: String, _ name: String, _ unit: String, _ range: ClosedRange<Double>, _ usual: Double) {
                (self.element, self.name, self.unit, self.range, self.usual) = (element, name, unit, range, usual)
            }

            /// Ours are in milliseconds.
            var scale: Double { unit == "seconds" ? 0.001 : 1 }
            func value(_ settings: EffectSettings) -> Value {
                Value(name: element, value: (settings[name] ?? usual) * scale, unit: unit, range: range.lowerBound * scale...range.upperBound * scale)
            }
            func clamped(_ value: Double) -> Double { min(max(range.lowerBound, value), range.upperBound) }
        }

        // In the order of the format.
        private static let compressor = [
            Setting("Attack", "attack", "seconds", 0.1...200, 10),
            Setting("OutputGain", "gain", "decibel", -12...24, 0),
            Setting("Ratio", "ratio", "linear", 1...20, 3),
            Setting("Release", "release", "seconds", 10...1000, 120),
            Setting("Threshold", "threshold", "decibel", -60...0, -18),
        ]
        private static let gate = [
            Setting("Attack", "attack", "seconds", 0.1...50, 1),
            Setting("Range", "range", "decibel", -80...0, -40),
            Setting("Release", "release", "seconds", 5...2000, 150),
            Setting("Threshold", "threshold", "decibel", -80...0, -45),
        ]
        private static let equalizer: [(type: String, settings: [Setting])] = [
            ("highPass", [Setting("Freq", "lowCut", "hertz", 20...1000, 20)]),
            ("lowShelf", [Setting("Freq", "lowFrequency", "hertz", 30...500, 120), Setting("Gain", "lowGain", "decibel", -18...18, 0)]),
            ("bell", [Setting("Freq", "firstFrequency", "hertz", 60...8000, 400), Setting("Gain", "firstGain", "decibel", -18...18, 0),
                      Setting("Q", "firstWidth", "linear", 0.3...10, 1)]),
            ("bell", [Setting("Freq", "secondFrequency", "hertz", 200...16000, 2500), Setting("Gain", "secondGain", "decibel", -18...18, 0),
                      Setting("Q", "secondWidth", "linear", 0.3...10, 1)]),
            ("highShelf", [Setting("Freq", "highFrequency", "hertz", 1500...16000, 8000), Setting("Gain", "highGain", "decibel", -18...18, 0)]),
            ("lowPass", [Setting("Freq", "highCut", "hertz", 1000...20000, 20000)]),
        ]

        init(bands: [Band], values: [Value]) { (self.bands, self.values) = (bands, values) }

        /// One of our effects with its settings.
        init(_ kind: Device.Kind, _ settings: EffectSettings) {
            switch kind {
            case .equalizer:
                bands = Self.equalizer.map { type, band in
                    let gain = band.first { $0.element == "Gain" }
                    // A cut at the end of its range does nothing.
                    let on = gain.map { abs(settings[$0.name] ?? $0.usual) > 0.01 } ?? (settings[band[0].name].map { $0 != band[0].usual } ?? false)
                    return Band(type: type, on: on, values: band.map { $0.value(settings) })
                }
            case .compressor: values = Self.compressor.map { $0.value(settings) }
            case .gate: values = Self.gate.map { $0.value(settings) }
            default: break
            }
        }

        /// As settings of our effect, and whether that is all of it.
        func settings(_ kind: Device.Kind) -> (settings: EffectSettings, complete: Bool) {
            var settings = EffectSettings(""), complete = true
            func take(_ values: [Value], _ known: [Setting]) {
                for setting in known {
                    guard let value = values.first(where: { $0.name == setting.element }).flatMap({ Self.number($0, in: setting.unit) }) else { continue }
                    // How much a gate lowers: some write it with a sign, others without.
                    settings[setting.name] = setting.clamped(setting.element == "Range" ? -abs(value) : value / setting.scale)
                }
            }
            switch kind {
            case .compressor: take(values, Self.compressor)
            case .gate: take(values, Self.gate)
            case .equalizer:
                func used(_ band: Band) -> Bool {
                    guard band.on else { return false }
                    guard ["bell", "lowShelf", "highShelf"].contains(band.type) else { return true }
                    return band.values.contains { $0.name == "Gain" && abs(Self.number($0, in: "decibel") ?? 0) > 0.01 }
                }
                func frequency(_ band: Band) -> Double { band.values.first { $0.name == "Freq" }.flatMap { Self.number($0, in: "hertz") } ?? 0 }
                var rest = bands.filter(used).sorted { frequency($0) < frequency($1) }
                // A bell that is alone and high is the second one.
                let bells = rest.filter { $0.type == "bell" }, skipFirst = bells.count == 1 && frequency(bells[0]) > 1000
                for (place, band) in Self.equalizer.enumerated() {
                    if place == 2, skipFirst { continue }
                    guard let index = rest.firstIndex(where: { $0.type == band.type }) else { continue }
                    take(rest.remove(at: index).values, band.settings)
                }
                complete = rest.isEmpty
            default: break
            }
            return (settings, complete)
        }

        /// A value in the unit that ours has; nil if that makes no sense.
        private static func number(_ value: Value, in unit: String) -> Double? {
            let number = value.value
            let result: Double? = switch (value.unit, unit) {
            case (unit, _): number
            case ("linear", "decibel"), ("normalized", "decibel"): number > 0 ? 20 * log10(number) : -100
            case ("semitones", "hertz"): 440 * pow(2, (number - 69) / 12)
            case ("percent", "linear"): number < 100 ? 1 / (1 - max(0, number) / 100) : 100 // how much a compressor takes away
            default: nil
            }
            return result.flatMap { $0.isFinite ? $0 : nil }
        }
    }
}
