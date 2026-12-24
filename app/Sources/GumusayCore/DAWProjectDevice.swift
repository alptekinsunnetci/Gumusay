// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension DAWProject {
    /// An effect or an instrument as DAWproject files name it.
    public struct Device: Equatable, Sendable {
        /// The raw values are the names of the elements.
        public enum Kind: String, Sendable {
            case vst3 = "Vst3Plugin", audioUnit = "AuPlugin"
            /// It comes with the program that wrote the file.
            case builtIn = "BuiltinDevice"
            /// These the format knows with their settings.
            case equalizer = "Equalizer", compressor = "Compressor", gate = "NoiseGate"

            /// Our effect of this kind.
            var own: String? {
                switch self {
                case .equalizer: "Gumusay:eq"
                case .compressor: "Gumusay:compressor"
                case .gate: "Gumusay:gate"
                default: nil
                }
            }

            var fileExtension: String {
                switch self {
                case .vst3: "vstpreset"
                case .audioUnit: "aupreset"
                default: "txt"
                }
            }
        }

        public let kind: Kind
        /// For VST3 the class ID in 32 hex digits, for Audio Units
        /// "aufx,dely,appl".
        public let id: String

        /// nil if it cannot be named. A VST3 plug-in says who it is at the
        /// beginning of its preset.
        public init?(plugin: String, preset: Data?) {
            if plugin.hasPrefix("VST3:") {
                guard let id = preset.flatMap(Self.classID) else { return nil }
                (kind, self.id) = (.vst3, id)
            } else if plugin.hasPrefix("AudioUnit:") {
                (kind, id) = (.audioUnit, String(plugin.split(separator: "/").last ?? ""))
            } else {
                (kind, id) = ([.equalizer, .compressor, .gate].first { $0.own == plugin } ?? .builtIn, plugin)
            }
        }

        init?(element: String, id: String?, preset: Data?) {
            guard let kind = Kind(rawValue: element) else { return nil }
            self.kind = kind
            let written = id ?? ""
            switch kind {
            // Some programs write the ID with dashes or braces.
            case .vst3: self.id = preset.flatMap(Self.classID) ?? written.filter(\.isHexDigit).uppercased()
            case .audioUnit: self.id = preset.flatMap(Self.unit) ?? written
            default: self.id = written
            }
        }

        /// Whether it is this plug-in of the Mac.
        public func matches(_ plugin: String) -> Bool {
            switch kind {
            case .vst3:
                guard id.count == 32, plugin.hasPrefix("VST3:") else { return false }
                // The engine names plug-ins by this checksum.
                var sum: UInt32 = 0, rest = Substring(id)
                while !rest.isEmpty {
                    guard let word = UInt32(rest.prefix(8), radix: 16) else { return false }
                    sum = sum &* 31 &+ word
                    rest = rest.dropFirst(8)
                }
                return plugin == "VST3:" + String(sum, radix: 16)
            case .audioUnit: return plugin.hasPrefix("AudioUnit:") && plugin.hasSuffix("/" + id)
            case .builtIn: return plugin == id
            default: return plugin == kind.own
            }
        }

        private static func classID(_ preset: Data) -> String? {
            let head = [UInt8](preset.prefix(40))
            guard head.count == 40, head.starts(with: "VST3".utf8), let id = String(bytes: head[8...], encoding: .ascii), id.allSatisfy(\.isHexDigit) else { return nil }
            return id.uppercased()
        }

        /// A preset of an Audio Unit is a property list.
        private static func unit(_ preset: Data) -> String? {
            guard let values = try? PropertyListSerialization.propertyList(from: preset, format: nil) as? [String: Any] else { return nil }
            let codes = ["type", "subtype", "manufacturer"].compactMap { name -> String? in
                guard let number = (values[name] as? NSNumber)?.int64Value else { return nil }
                let code = UInt32(truncatingIfNeeded: number)
                return String(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, encoding: .isoLatin1)
            }
            return codes.count == 3 ? codes.joined(separator: ",") : nil
        }
    }
}

extension Project.Effect {
    /// With settings that another program wrote, or that it is to read. The
    /// engine takes them like its own.
    public init(plugin: String, name: String, preset: Data?) {
        self.init(plugin: plugin, name: name)
        guard let preset else { return }
        state = Plugin.isOwn(plugin) ? String(decoding: preset, as: UTF8.self) : "preset:" + preset.base64EncodedString()
    }
}
