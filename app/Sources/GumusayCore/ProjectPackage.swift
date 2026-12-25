// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

public enum ProjectError: LocalizedError, Equatable {
    case unreadable
    case newerFormat

    public var errorDescription: String? {
        switch self {
        case .unreadable: L("Bu bir Gümüşay projesi değil veya proje bozuk.")
        case .newerFormat: L("Bu proje Gümüşay'ın daha yeni bir sürümüyle kaydedilmiş. Açmak için uygulamayı güncelleyin.")
        }
    }
}

/// What is written to disk. The number goes up when older versions could not
/// read it any more.
struct ProjectDocument: Codable {
    /// 2 since version 0.3, for projects with instruments and notes; 3 since
    /// version 0.8, for those with clips that play faster or higher; 4 since
    /// version 0.22, for those with a sampler; 5 since version 0.24, for
    /// those with a sampler that has a sound for every key.
    static let currentFormat = 5
    var format: Int
    var project: Project

    init(project: Project) {
        format = project.hasPads ? 5 : project.hasSamples ? 4 : project.hasStretchedClips ? 3 : project.hasNotes ? 2 : 1
        self.project = project
    }

    static func decode(_ data: Data) throws -> ProjectDocument {
        struct Format: Decodable { let format: Int }
        guard let format = try? JSONDecoder().decode(Format.self, from: data) else { throw ProjectError.unreadable }
        guard format.format <= currentFormat else { throw ProjectError.newerFormat }
        guard let content = try? JSONSerialization.jsonObject(with: data), hasPossibleNumbers(content) else { throw ProjectError.unreadable }
        guard let document = try? JSONDecoder().decode(ProjectDocument.self, from: data) else { throw ProjectError.unreadable }
        return document
    }

    /// No project has a number like 1e300, and counting bars or MIDI ticks up
    /// to it would end the app. The largest real ones are dates, in seconds.
    private static func hasPossibleNumbers(_ value: Any) -> Bool {
        switch value {
        case let list as [Any]: list.allSatisfy(hasPossibleNumbers)
        case let object as [String: Any]: object.values.allSatisfy(hasPossibleNumbers)
        case let number as NSNumber: abs(number.doubleValue) < 1e10
        default: true
        }
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// A project on disk: a folder that the Finder shows as one file, with
/// project.json and all the audio in Audio/. It can be moved to another Mac.
public struct ProjectPackage: Sendable {
    public static let fileExtension = "gumusay"

    public let url: URL
    private var audio: URL { url.appending(path: "Audio") }
    var document: URL { url.appending(path: "project.json") }

    public init(url: URL) { self.url = url }

    public var name: String { url.deletingPathExtension().lastPathComponent }

    public func read() throws -> Project {
        guard let data = try? Data(contentsOf: document) else { throw ProjectError.unreadable }
        return try read(data)
    }

    func read(_ data: Data) throws -> Project {
        // Only the names count, so that a project cannot point elsewhere.
        try ProjectDocument.decode(data).project.withFiles {
            audio.appending(path: ($0.path as NSString).lastPathComponent).path
        }
    }

    /// Saves the project here. `current` is the package it was opened from or
    /// last saved to; if that is this one, only what is new is written.
    /// Another project that is here is replaced when the new one is complete.
    /// Returns the names of audio files that are gone: one of them must not
    /// keep the rest of the work from being saved.
    @discardableResult
    public func write(_ project: Project, current: ProjectPackage?) throws -> [String] {
        let files = FileManager.default
        if let current, isSamePlace(as: current), files.fileExists(atPath: document.path) {
            return try update(project, current: current)
        }
        let new = ProjectPackage(url: url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).\(Self.fileExtension)"))
        defer { try? files.removeItem(at: new.url) }
        let missing = try new.update(project, current: current)
        guard files.fileExists(atPath: url.path) else {
            try files.moveItem(at: new.url, to: url)
            return missing
        }
        let old = url.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).old")
        try files.moveItem(at: url, to: old)
        do {
            try files.moveItem(at: new.url, to: url)
        } catch {
            try? files.moveItem(at: old, to: url)
            throw error
        }
        try? files.removeItem(at: old)
        return missing
    }

    /// Also if only the case of a letter is another one, which most disks take
    /// for the same name.
    private func isSamePlace(as other: ProjectPackage) -> Bool {
        let paths = [url, other.url].map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        if paths[0] == paths[1] { return true }
        let numbers = paths.map { (try? FileManager.default.attributesOfItem(atPath: $0)).map { [$0[.systemNumber], $0[.systemFileNumber]].compactMap { ($0 as? NSNumber)?.uint64Value } } ?? [] }
        return numbers[0].count == 2 && numbers[0] == numbers[1]
    }

    /// The same project with its audio files where they are now, after the
    /// package `old` was moved here or got another name.
    public func moved(_ project: Project, from old: ProjectPackage) -> Project {
        var project = project
        let before = old.audio.path + "/"
        project.changePaths { $0.hasPrefix(before) ? audio.path + "/" + $0.dropFirst(before.count) : $0 }
        return project
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: document.path) }

    private func update(_ project: Project, current: ProjectPackage?) throws -> [String] {
        let files = FileManager.default
        var missing: [String] = []
        try files.createDirectory(at: audio, withIntermediateDirectories: true)
        let stored = try project.withFiles { file in
            let name = Self.storedName(of: file)
            let target = audio.appending(path: name)
            if files.fileExists(atPath: target.path) { return name }
            // The original may be gone, but not what the last save copied.
            let sources = [file.url] + (current.map { [$0.audio.appending(path: name)] } ?? [])
            guard let source = sources.first(where: { files.fileExists(atPath: $0.path) }) else {
                // The project still knows it, and the next time it may be there.
                missing.append(file.url.lastPathComponent)
                return name
            }
            // On the same disk this takes neither time nor space (APFS).
            let partial = audio.appending(path: ".\(UUID().uuidString)")
            defer { try? files.removeItem(at: partial) }
            try files.copyItem(at: source, to: partial)
            try files.moveItem(at: partial, to: target)
            return name
        }
        // Without this the project can still be saved.
        try? keepOldVersion()
        try ProjectDocument(project: stored).encoded().write(to: document, options: .atomic)
        return missing
    }

    /// The copy of a file here; nil if there is none.
    public func stored(_ file: Project.AudioFile) -> URL? {
        let copy = audio.appending(path: Self.storedName(of: file))
        return FileManager.default.fileExists(atPath: copy.path) ? copy : nil
    }

    /// The name of the original and a part of the id, which keeps two files
    /// of the same name apart.
    static func storedName(of file: Project.AudioFile) -> String {
        let name = file.url.deletingPathExtension().lastPathComponent
        let mark = " " + file.id.uuidString.prefix(8)
        let type = file.url.pathExtension
        return (name.hasSuffix(mark) ? name : shortened(name) + mark) + (type.isEmpty ? "" : "." + type)
    }

    /// A name that leaves room for what is written behind it: no file can have
    /// one with more than 255 bytes.
    public static func shortened(_ name: String, bytes: Int = 180) -> String {
        guard name.utf8.count > bytes else { return name }
        var short = name
        while short.utf8.count > bytes { short.removeLast() }
        return short.trimmingCharacters(in: .whitespaces)
    }
}

/// A copy of the open project that is written while one works, for the time
/// after a crash. It is removed when the project is saved or closed.
public struct RecoveryStore: Sendable {
    private struct Entry: Codable {
        var package: URL?
        var document: ProjectDocument
        /// What was being recorded.
        var takes: [Take]?
    }

    public var folder: URL { file.deletingLastPathComponent() }
    private let file: URL
    private let queue = DispatchQueue(label: "recovery", qos: .utility)
    private let newest = Newest()

    /// Which copy is the last one that was asked for.
    private final class Newest: @unchecked Sendable {
        private let lock = NSLock()
        private var number = 0

        func next() -> Int { lock.withLock { number += 1; return number } }
        func isStill(_ old: Int) -> Bool { lock.withLock { number == old } }
    }

    public init(folder: URL) {
        file = folder.appending(path: "project.json")
    }

    /// The same as `write` without waiting for it: a big project takes a
    /// moment. Of several copies in a row only the last one is written.
    public func writeSoon(_ project: Project, package: URL?, takes: [Take] = []) {
        let number = newest.next()
        queue.async { if newest.isStill(number) { try? write(project, package: package, takes: takes) } }
    }

    /// Also if it cannot be read.
    public var exists: Bool { FileManager.default.fileExists(atPath: file.path) || !unreadable.isEmpty }

    /// Copies that a version before this one could not read.
    private var unreadable: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(Self.mark) }.sorted { $0.path < $1.path }
    }

    private static let mark = "unreadable "

    /// Until everything is written.
    func wait() { queue.sync {} }

    public func write(_ project: Project, package: URL?, takes: [Take] = []) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entry = Entry(package: package, document: ProjectDocument(project: project), takes: takes)
        try JSONEncoder().encode(entry).write(to: file, options: .atomic)
    }

    public func read() -> (project: Project, package: URL?, takes: [Take])? {
        if let copy = read(file) { return copy }
        for old in unreadable {
            guard let copy = read(old) else { continue }
            // From now on it is the copy like any other.
            setAside()
            try? FileManager.default.moveItem(at: old, to: file)
            return copy
        }
        return nil
    }

    private func read(_ file: URL) -> (project: Project, package: URL?, takes: [Take])? {
        guard let data = try? Data(contentsOf: file), let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.document.format <= ProjectDocument.currentFormat else { return nil }
        return (entry.document.project, entry.package, entry.takes ?? [])
    }

    /// Before another copy takes its place: keeps one that this version can't
    /// read, for one that can.
    public func setAside() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let old = file.deletingLastPathComponent().appending(path: "\(Self.mark)\(UUID().uuidString.prefix(8)).json")
        try? FileManager.default.moveItem(at: file, to: old)
    }

    /// Also what is still to be written.
    public func clear() {
        _ = newest.next()
        queue.sync { try? FileManager.default.removeItem(at: file) }
    }

    // MARK: While plug-ins are loaded

    /// Written before the plug-ins of a project are loaded and removed after
    /// that. If it is still there at the next start, one of them has taken the
    /// app down with it.
    private var loading: URL { file.deletingLastPathComponent().appending(path: "loading.json") }

    public struct Loading: Codable, Equatable, Sendable {
        /// The project, if it had been saved.
        public var package: URL?
        public init(package: URL?) { self.package = package }
    }

    public func beginLoading(package: URL?) {
        try? FileManager.default.createDirectory(at: loading.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Loading(package: package)).write(to: loading)
    }

    public func endLoading() { try? FileManager.default.removeItem(at: loading) }

    /// What was being loaded when the app ended. Says it once.
    public func interruptedLoading() -> Loading? {
        defer { endLoading() }
        return (try? Data(contentsOf: loading)).flatMap { try? JSONDecoder().decode(Loading.self, from: $0) }
    }
}
