// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The help of the app: what README.md says about using it, in topics that can
/// be searched. So there is one text and not two.
public struct Guide: Equatable, Sendable {
    public enum Block: Equatable, Sendable {
        /// With **bold**, `code` and [links](…), as in Markdown.
        case text(String)
        /// With "•" or "1." before it.
        case item(mark: String, String)
        case code(String)
    }

    public struct Topic: Identifiable, Equatable, Sendable {
        public let id: Int
        public let chapter, title: String
        public fileprivate(set) var blocks: [Block] = []

        /// What links in the text call it, as GitHub does: "less-noise".
        public var anchor: String {
            String(title.lowercased().compactMap { $0 == " " ? "-" : $0.isLetter || $0.isNumber || $0 == "-" ? $0 : nil })
        }

        /// What is in bold, which is how the commands are written: their name,
        /// some with the menus that lead to it before it.
        public var names: [[String]] {
            var found: [[String]] = []
            for block in blocks {
                let text: String
                switch block {
                case .text(let words), .item(_, let words): text = words
                case .code: continue
                }
                // Every other piece between two ** is bold.
                for (index, piece) in text.components(separatedBy: "**").enumerated() where !index.isMultiple(of: 2) {
                    let path = piece.components(separatedBy: " > ")
                    if !found.contains(path) { found.append(path) }
                }
            }
            return found
        }
    }

    public private(set) var topics: [Topic] = []

    /// Of README.md or README.tr.md: up to where installing begins.
    public init(readme: String) { self.init(markdown: readme, chapters: 0..<9) }

    /// The chapters from `first` on, by the number of their headings; the ones
    /// after `last` are not about using the app.
    public init(markdown: String, chapters: Range<Int>) {
        var chapter = "", number = -1, code: [String]?
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if line.hasPrefix("## ") {
                number += 1
                chapter = String(line.dropFirst(3))
                if chapters.contains(number) { topics.append(Topic(id: topics.count, chapter: chapter, title: chapter)) }
                continue
            }
            guard chapters.contains(number), !topics.isEmpty else { continue }
            func add(_ block: Block) { topics[topics.count - 1].blocks.append(block) }
            if line.hasPrefix("```") {
                if let lines = code { add(.code(lines.joined(separator: "\n"))) }
                code = code == nil ? [] : nil
            } else if code != nil {
                code?.append(line)
            } else if line.hasPrefix("### ") {
                topics.append(Topic(id: topics.count, chapter: chapter, title: String(line.dropFirst(4))))
            } else if line.hasPrefix("- ") {
                add(.item(mark: "•", String(line.dropFirst(2))))
            } else if let mark = line.split(separator: " ").first, mark.last == ".", Int(mark.dropLast()) != nil {
                add(.item(mark: String(mark), String(line.dropFirst(mark.count + 1))))
            } else if !line.isEmpty, !line.hasPrefix("!["), !line.hasPrefix("|"), !line.hasPrefix("<") {
                add(.text(line))
            }
        }
        topics.removeAll { $0.blocks.isEmpty }
    }

    /// Those in which every word is found, the best ones first; all of them if
    /// there is no word. "sus" finds "susturma".
    public func search(_ wanted: String) -> [Topic] {
        let words = Self.words(wanted)
        guard !words.isEmpty else { return topics }
        return topics.compactMap { topic -> (topic: Topic, worth: Int)? in
            let title = Self.words(topic.title), chapter = Self.words(topic.chapter)
            let text = topic.blocks.flatMap { block -> [String] in
                switch block {
                case .text(let words), .item(_, let words), .code(let words): Self.words(words)
                }
            }
            var worth = 0
            for word in words {
                func count(_ others: [String]) -> Int { others.count { $0.hasPrefix(word) } }
                let own = 20 * min(1, count(title)) + 5 * min(1, count(chapter)) + min(8, count(text))
                guard own > 0 else { return nil }
                worth += own
            }
            return (topic, worth)
        }
        .sorted { $0.worth == $1.worth ? $0.topic.id < $1.topic.id : $0.worth > $1.worth }.map(\.topic)
    }

    /// What to search for when somebody says these words: what is not found is
    /// left out, or found without its ending ("kayıtlar" by "kayıt").
    public func search(about wanted: String) -> String {
        let said = Self.words(wanted), long = said.filter { $0.count > 2 }
        let words = (long.isEmpty ? said : long).compactMap { word -> String? in
            (min(3, word.count)...max(1, word.count)).reversed().lazy.map { String(word.prefix($0)) }.first { !search($0).isEmpty }
        }
        let all = words.joined(separator: " ")
        if !search(all).isEmpty { return all }
        // Not all together: the one that says the most.
        return words.min { search($0).count < search($1).count } ?? ""
    }

    private static func words(_ text: String) -> [String] { MixBalance.words(in: text) }
}
