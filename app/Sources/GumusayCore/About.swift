// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What every version brought: the notes in docs/releases, with the titles of
/// the table in README.
public struct ReleaseHistory: Equatable, Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let version: AppVersion
        public let title: String?
        public let blocks: [Guide.Block]
        public var id: String { version.description }
    }

    /// The newest one first.
    public let entries: [Entry]

    /// `notes` has the text of 0.92.0.md under "0.92.0".
    public init(notes: [String: String], readme: String, inTurkish: Bool) {
        var titles: [String: String] = [:]
        for cells in Credits.rows(of: readme) where cells.count >= 3 && AppVersion(cells[0]) != nil { titles[cells[0]] = cells[1] }
        entries = notes.compactMap { name, text -> Entry? in
            guard let version = AppVersion(name) else { return nil }
            // The table says 0.92 for 0.92.0, and 0.3.1 for that.
            let short = name.hasSuffix(".0") ? String(name.dropLast(2)) : name
            return Entry(version: version, title: titles[name] ?? titles[short], blocks: Self.blocks(text, inTurkish: inTurkish))
        }
        .sorted { $0.version > $1.version }
    }

    /// The notes begin in English; how to install follows, and what is the
    /// same in Turkish, in one paragraph.
    static func blocks(_ text: String, inTurkish: Bool) -> [Guide.Block] {
        let turkish = "**Türkçe:**"
        var part = text.replacingOccurrences(of: "\r\n", with: "\n")
        if inTurkish, let start = part.range(of: turkish) {
            part = String(part[start.upperBound...])
            // What is in bold at the beginning of a sentence begins a new subject.
            for end in [". ", "! ", "? "] {
                part = part.replacingOccurrences(of: end + "**", with: end.trimmingCharacters(in: .whitespaces) + "\n**")
            }
        } else {
            for end in ["**From an earlier version", "**Install:**", "\n---", turkish] {
                if let range = part.range(of: end) { part = String(part[..<range.lowerBound]) }
            }
        }
        let lines = part.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return Guide(markdown: "## -\n" + lines.joined(separator: "\n"), chapters: 0..<1).topics.first?.blocks ?? []
    }
}

/// The projects in THIRD_PARTY.md.
public struct Credits: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        /// With [links](…), as in Markdown.
        public let name: String
        public let license: String
        /// What it is used for, or who made it; empty if the table doesn't say.
        public let detail: String
    }

    public struct Section: Identifiable, Equatable, Sendable {
        public let title: String
        public fileprivate(set) var entries: [Entry] = []
        public var id: String { title }
    }

    public private(set) var sections: [Section] = []

    public init(markdown: String) {
        var heads: [String]?
        for line in markdown.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("## ") {
                sections.append(Section(title: String(line.dropFirst(3))))
                heads = nil
            }
            guard let cells = Self.cells(line), !sections.isEmpty else {
                heads = nil
                continue
            }
            guard let names = heads else {
                heads = cells
                continue
            }
            guard !Self.isRule(cells) else { continue }
            func cell(_ head: String) -> String {
                names.firstIndex { $0.hasPrefix(head) }.flatMap { cells.indices.contains($0) ? cells[$0] : nil } ?? ""
            }
            let use = cell("Used for")
            sections[sections.count - 1].entries.append(Entry(name: cells[0], license: cell("License"), detail: use.isEmpty ? cell("Author") : use))
        }
        sections.removeAll { $0.entries.isEmpty }
    }

    private static func cells(_ line: String) -> [String]? {
        guard line.hasPrefix("|"), line.hasSuffix("|"), line.count > 2 else { return nil }
        return line.dropFirst().dropLast().split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The line below the heads.
    private static func isRule(_ cells: [String]) -> Bool { cells.allSatisfy { $0.allSatisfy { "-: ".contains($0) } } }

    static func rows(of markdown: String) -> [[String]] {
        markdown.split(whereSeparator: \.isNewline).compactMap { cells(String($0)) }.filter { !isRule($0) }
    }
}

/// The license texts that scripts/collect-licenses.py joins into one file.
public struct LicenseTexts: Equatable, Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: Int
        public let name, text: String
    }

    public let entries: [Entry]

    /// `own` is the license of Gümüşay, which comes first.
    public init(own: String, others: String) {
        let line = String(repeating: "═", count: 72)
        // Between two lines is a name, and after them its text.
        let pieces = others.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: line + "\n")
        let found = stride(from: 1, to: max(1, pieces.count - 1), by: 2).map {
            (pieces[$0].trimmingCharacters(in: .whitespacesAndNewlines), pieces[$0 + 1].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        entries = ([("Gümüşay", own)] + found).enumerated().map { Entry(id: $0.offset, name: $0.element.0, text: $0.element.1) }
    }
}
