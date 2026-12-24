// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// An earlier state of a project, which is kept in its package. The audio is
/// there only once, as nothing is removed from it.
public struct ProjectVersion: Equatable, Identifiable, Sendable {
    /// Its file.
    public let id: String
    public let date: Date
    /// Only those that the user named have one. They stay until the user
    /// removes them.
    public let name: String?
    public let tracks: Int
    /// In seconds.
    public let length: Double
}

/// What is in the file besides the project.
private struct VersionDocument: Codable {
    var name: String?
    var format: Int
    var project: Project
}

extension ProjectPackage {
    private var folder: URL { url.appending(path: "Versions") }

    /// Between two states that are kept without being asked.
    static let versionPause = 600.0

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter
    }()

    private static func date(of file: String) -> Date? { stamp.date(from: String(file.prefix(19))) }

    /// "2026-12-24 18.30.05 4F1A named.json": the date tells which comes first,
    /// and what has a name is seen without opening it.
    private static func fileName(_ date: Date, named: Bool) -> String {
        "\(stamp.string(from: date)) \(UUID().uuidString.prefix(4))\(named ? " named" : "").json"
    }

    private func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".json") && Self.date(of: $0) != nil }.sorted()
    }

    /// The newest first. Those that cannot be read are left out.
    public func versions() -> [ProjectVersion] {
        files().reversed().compactMap { file in
            guard let data = try? Data(contentsOf: folder.appending(path: file)), let date = Self.date(of: file),
                  let document = try? JSONDecoder().decode(VersionDocument.self, from: data) else { return nil }
            return ProjectVersion(id: file, date: date, name: document.name, tracks: document.project.tracks.count, length: document.project.length)
        }
    }

    /// The project as it was then.
    public func read(_ version: ProjectVersion) throws -> Project {
        guard let data = try? Data(contentsOf: folder.appending(path: version.id)) else { throw ProjectError.unreadable }
        return try read(data)
    }

    /// Keeps what was saved last under a name.
    public func keepVersion(named name: String, now: Date = Date()) throws { try keep(name: name, date: now) }

    public func remove(_ version: ProjectVersion) throws { try FileManager.default.removeItem(at: folder.appending(path: version.id)) }

    /// Before the project is saved again: keeps what is there, if it was there
    /// for some time or the last version is that long ago.
    func keepOldVersion(now: Date = Date()) throws {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: document.path))?[.modificationDate] as? Date else { return }
        let last = files().last.flatMap(Self.date)
        guard now.timeIntervalSince(date) >= Self.versionPause || date.timeIntervalSince(last ?? .distantPast) >= Self.versionPause else { return }
        try keep(name: nil, date: date)
        for file in Self.superfluous(files(), now: now) { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
    }

    private func keep(name: String?, date: Date) throws {
        let old = try ProjectDocument.decode(Data(contentsOf: document))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(VersionDocument(name: name, format: old.format, project: old.project))
            .write(to: folder.appending(path: Self.fileName(date, named: name != nil)), options: .atomic)
    }

    /// Of the versions without a name all of the last day stay, the last one of
    /// each day for a month, and then the last one of each month.
    static func superfluous(_ files: [String], now: Date) -> [String] {
        var seen: Set<String> = []
        return files.filter { !$0.hasSuffix(" named.json") }.sorted().reversed().filter { file in
            guard let date = date(of: file) else { return false }
            let age = now.timeIntervalSince(date) / 86400
            return age > 1 && !seen.insert(String(file.prefix(age > 31 ? 7 : 10))).inserted
        }
    }
}
