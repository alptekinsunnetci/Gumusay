// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// An effect that is installed on this Mac.
public struct Plugin: Hashable, Sendable {
    /// The same on every Mac; begins with the format, as in "VST3:1a2b3c".
    public let identifier: String
    public let name: String
    public let maker: String

    public init(identifier: String, name: String, maker: String) {
        (self.identifier, self.name, self.maker) = (identifier, name, maker)
    }

    var format: String { identifier.hasPrefix("VST3:") ? "VST3" : "AU" }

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
