// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A version such as 0.1.2; "v0.1.2" (a git tag) is read too.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    private let parts: [Int]
    public let description: String

    public init?(_ text: String) {
        let plain = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let fields = plain.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(fields.count) else { return nil }
        var parts: [Int] = []
        for field in fields {
            guard !field.isEmpty, field.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(field) else {
                return nil
            }
            parts.append(number)
        }
        while parts.count < 4 { parts.append(0) } // 1.2 equals 1.2.0
        self.parts = parts
        description = plain
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { a.parts == b.parts }
    public static func < (a: AppVersion, b: AppVersion) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}
