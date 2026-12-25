// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What helps to find a mistake in the app, as a text that somebody reads
/// before sending it. Nothing in it says who they are or what they work on.
public struct ProblemReport: Equatable, Sendable {
    /// What macOS wrote down when the app, or its AI, stopped unexpectedly.
    public struct Crash: Equatable, Sendable, Identifiable {
        public let id: String
        public let date: Date
        /// The version of the app that crashed.
        public let version: String
        /// The reason, and the functions of the thread in which it happened,
        /// the last one first.
        public let reason: String
        public let calls: [String]

        /// The name of the program, such as "Gumusay".
        public let program: String
    }

    public var version = "", system = "", machine = "", language = ""
    /// In GB.
    public var memory = 0
    /// Such as "tracks: 5".
    public var project: [String] = []
    /// The identifiers of plug-ins of other companies in the project.
    public var plugins: [String] = []
    public var crash: Crash?

    public init() {}

    /// For GitHub, in Markdown and in English.
    public func text(whatHappened: String) -> String {
        var lines = ["**What happened**", "", whatHappened.trimmingCharacters(in: .whitespacesAndNewlines), "", "**Where**", ""]
        if lines[2].isEmpty { lines[2] = "_…_" }
        lines += ["- Gümüşay \(version)", "- macOS \(system), \(machine), \(memory) GB, language: \(language)"]
        if !project.isEmpty { lines.append("- Project: \(project.joined(separator: ", "))") }
        if !plugins.isEmpty { lines.append("- Plug-ins: \(plugins.joined(separator: ", "))") }
        if let crash {
            lines += ["", "**Crash**", "", "\(crash.program) \(crash.version), \(crash.date.formatted(.iso8601.year().month().day()))", "", "```", crash.reason]
            lines += crash.calls + ["```"]
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Whether the address of a new issue has room for all of it.
    public static func fits(_ text: String, title: String, in repository: URL) -> Bool {
        let address = issue(in: repository, title: title, text: text)
        return URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems?.last?.value == text
    }

    /// Where a new issue is written with this text. An address cannot be of
    /// any length, so a long text loses its end.
    public static func issue(in repository: URL, title: String, text: String) -> URL {
        var text = text
        func address() -> URL {
            var parts = URLComponents(url: repository.appending(path: "issues/new"), resolvingAgainstBaseURL: false)!
            parts.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: text)]
            // A plus would be read as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            return parts.url!
        }
        while address().absoluteString.count > 7000, !text.isEmpty {
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            // The end of a block of code stays its end.
            if lines.count > 3, let last = lines.lastIndex(of: "```"), last > 1 { lines.remove(at: last - 1) } else { lines.removeLast() }
            let shorter = lines.joined(separator: "\n")
            text = lines.count > 3 && shorter.count < text.count ? shorter : String(text.prefix(text.count * 3 / 4))
        }
        return address()
    }
}

extension ProblemReport.Crash {
    /// Reads an .ips file: a line about the file, and then the report, both
    /// in JSON. nil if it is about something else.
    public init?(_ data: Data, name: String) {
        guard let end = data.firstIndex(of: UInt8(ascii: "\n")),
              let head = (try? JSONSerialization.jsonObject(with: data[..<end])) as? [String: Any],
              let body = (try? JSONSerialization.jsonObject(with: data[data.index(after: end)...])) as? [String: Any],
              let program = head["app_name"] as? String, program.lowercased().hasPrefix("gumusay"),
              let threads = body["threads"] as? [[String: Any]] else { return nil }
        // "2026-12-25 06:15:00.00 +0300"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SS Z"
        date = (head["timestamp"] as? String).flatMap(formatter.date) ?? .distantPast
        (id, self.program, version) = (name, program, head["app_version"] as? String ?? "?")

        let exception = body["exception"] as? [String: Any], termination = body["termination"] as? [String: Any]
        let parts = [exception?["type"], exception?["signal"], termination?["indicator"]].compactMap { $0 as? String }
        reason = parts.isEmpty ? "unknown" : Self.plain(parts.joined(separator: ", "))

        let images = (body["usedImages"] as? [[String: Any]] ?? []).map { $0["name"] as? String ?? "?" }
        let index = body["faultingThread"] as? Int ?? threads.firstIndex { $0["triggered"] as? Bool == true } ?? 0
        let frames = threads.indices.contains(index) ? threads[index]["frames"] as? [[String: Any]] ?? [] : []
        calls = frames.prefix(40).map { frame in
            let image = (frame["imageIndex"] as? Int).flatMap { images.indices.contains($0) ? images[$0] : nil } ?? "?"
            let place = frame["symbol"] as? String ?? "+\(frame["imageOffset"] as? Int ?? 0)"
            return Self.plain("\(image)  \(place)")
        }
    }

    /// Without the name of the user in a path, and on one line.
    static func plain(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").replacingOccurrences(of: "```", with: "'''")
        return String(line.replacingOccurrences(of: "/Users/[^/]+", with: "~", options: .regularExpression).prefix(300))
    }

    /// The last one in the folders where macOS keeps them, not older than some days.
    public static func last(in folder: URL, days: Double = 30, now: Date = Date()) -> Self? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let own = files.filter { $0.pathExtension == "ips" && $0.lastPathComponent.lowercased().hasPrefix("gumusay") }
        let crashes = own.compactMap { file in (try? Data(contentsOf: file)).flatMap { Self($0, name: file.lastPathComponent) } }
        return crashes.filter { $0.date > now.addingTimeInterval(-days * 86400) }.max { $0.date < $1.date }
    }
}

extension Project {
    /// How much there is of everything, and no names.
    public var counted: [String] {
        let clips = clips
        return [
            ("tracks", tracks.count), ("buses", buses.count), ("audio clips", clips.count { !$0.hasNotes }), ("note clips", clips.count(where: \.hasNotes)),
            ("effects", effects.count), ("minutes", Int((length / 60).rounded(.up))),
        ].filter { $0.1 > 0 }.map { "\($0.0): \($0.1)" }
    }

    /// Effects and instruments that are not from here, as those that are
    /// installed call themselves. A name in the project could be anybody's.
    public func foreignPlugins(of installed: [Plugin]) -> [String] {
        let names = Dictionary(installed.map { ($0.identifier, $0.name) }) { first, _ in first }
        let used = Set(effects.map(\.plugin).filter { !Plugin.isOwn($0) && !$0.hasPrefix("GM:") })
        return used.map { id in ProblemReport.Crash.plain(names[id] ?? "\(id.prefix { $0 != ":" }.prefix(20)), not installed") }.sorted()
    }
}
