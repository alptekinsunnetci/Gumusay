// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import CryptoKit
import Foundation
import GumusayCore
import GumusayEngine
import Synchronization

/// Makes the files of the clips that play faster or higher, in the background.
/// The engine only plays files as they are. They can be made again at any
/// time, so they are not part of the project but of the caches.
@MainActor
final class Stretcher {
    /// Something was made that can be heard now, or, with the name of its
    /// original, could not be made.
    var changed: (_ failed: String?) -> Void = { _ in }
    private(set) var failed: Set<StretchedFile> = []
    private var made: [StretchedFile: Project.AudioFile] = [:]
    /// What the project needs, with the original files.
    private var wanted: [StretchedFile: URL] = [:]
    /// What will be needed next. Nobody waits for it.
    private var later: [StretchedFile: URL] = [:]
    private var running: [StretchedFile: Cancellation] = [:]
    private var start: Task<Void, Never>?
    private let store = StretchStore()
    /// One of these keeps a core busy.
    private static let atOnce = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 2))

    init() {
        let store = store
        Task.detached(priority: .background) { store.prune() }
    }

    /// What is still being made.
    var waiting: Set<StretchedFile> { Set(wanted.keys.filter { made[$0] == nil && !failed.contains($0) }) }

    /// Starts to make what the project needs and stops with the rest. After
    /// that it makes what the others need.
    func prepare(_ project: Project, then others: [Project] = []) {
        wanted = Self.files(of: project)
        later = others.reduce(into: [:]) { $0.merge(Self.files(of: $1)) { $1 } }.filter { wanted[$0.key] == nil }
        for (stretched, cancellation) in running where wanted[stretched] == nil && later[stretched] == nil { cancellation.cancel() }
        failed.formIntersection(Set(wanted.keys).union(later.keys))
        start?.cancel()
        guard !waiting.isEmpty || !next.isEmpty else { return }
        // While a tempo is being chosen there is another one all the time.
        start = Task {
            try? await Task.sleep(for: .seconds(0.25))
            if !Task.isCancelled { makeNext() }
        }
    }

    private var next: [StretchedFile] { later.keys.filter { made[$0] == nil && !failed.contains($0) }.sorted { $0.stretch.speed < $1.stretch.speed } }

    private static func files(of project: Project) -> [StretchedFile: URL] {
        Dictionary(uniqueKeysWithValues: project.stretchedFiles.compactMap { stretched in project.file(stretched.file).map { (stretched, $0.url) } })
    }

    /// The project as the engine can play it now.
    func baked(_ project: Project) -> Project { project.baked { made[$0] } }

    /// Waits until everything can be heard. False if something cannot, or if
    /// the task was cancelled.
    func finish(unless isStopped: () -> Bool = { false }) async -> Bool {
        while !waiting.isEmpty, !isStopped() {
            do { try await Task.sleep(for: .seconds(0.05)) } catch { return false }
        }
        return failed.isEmpty
    }

    private func makeNext() {
        for stretched in Array(waiting) + next where running[stretched] == nil && running.count < Self.atOnce {
            guard let source = wanted[stretched] ?? later[stretched] else { continue }
            let cancellation = Cancellation(), store = store
            running[stretched] = cancellation
            Task {
                let file = await Task.detached(priority: .userInitiated) { store.file(source, stretched.stretch, cancellation) }.value
                running[stretched] = nil
                if let file {
                    made[stretched] = file
                } else if !cancellation.isCancelled {
                    failed.insert(stretched)
                }
                if wanted[stretched] != nil { changed(failed.contains(stretched) ? source.lastPathComponent : nil) }
                makeNext()
            }
        }
    }
}

final class Cancellation: Sendable {
    private let flag = Atomic(false)
    var isCancelled: Bool { flag.load(ordering: .relaxed) }
    func cancel() { flag.store(true, ordering: .relaxed) }
}

/// ~/Library/Caches/Gumusay/Stretched, with a folder for each file that was
/// made, so that it can have the name of the original.
private struct StretchStore: Sendable {
    private let folder = URL.cachesDirectory.appending(path: "Gumusay/Stretched")
    private static let longestAge = 30.0 * 24 * 3600
    private static let mostBytes = 5_000_000_000

    /// Goes by what is in the original and not by where it is: a project may
    /// be moved.
    func file(_ source: URL, _ stretch: Stretch, _ cancellation: Cancellation) -> Project.AudioFile? {
        let files = FileManager.default
        guard let sum = checksum(of: source, cancellation) else { return nil }
        let place = folder.appending(path: String(format: "%@ %.6f %.4f", sum, stretch.speed, stretch.pitch))
        if let known = result(in: place) {
            try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: place.path)
            return known
        }
        let new = folder.appending(path: ".\(UUID().uuidString)")
        defer { try? files.removeItem(at: new) }
        do {
            try files.createDirectory(at: new, withIntermediateDirectories: true)
            let name = source.deletingPathExtension().lastPathComponent
            guard AudioEngine.stretch(source, to: new.appending(path: "\(name).wav"), stretch, while: { !cancellation.isCancelled }) else { return nil }
            // The same one may have been made by somebody else meanwhile.
            if !files.fileExists(atPath: place.path) { try files.moveItem(at: new, to: place) }
        } catch {
            if !files.fileExists(atPath: place.path) { return nil }
        }
        return result(in: place)
    }

    private func result(in place: URL) -> Project.AudioFile? {
        guard let name = try? FileManager.default.contentsOfDirectory(atPath: place.path).first(where: { $0.hasSuffix(".wav") }),
              let length = AudioEngine.fileLength(place.appending(path: name)) else { return nil }
        return Project.AudioFile(path: place.appending(path: name).path, length: length)
    }

    private func checksum(of file: URL, _ cancellation: Cancellation) -> String? {
        guard let input = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? input.close() }
        var sum = SHA256()
        while !cancellation.isCancelled {
            guard let data = try? input.read(upToCount: 1 << 20), !data.isEmpty else { break }
            sum.update(data: data)
        }
        return cancellation.isCancelled ? nil : sum.finalize().prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// Removes what was not used for a month, and more if it is too much.
    func prune() {
        let files = FileManager.default, keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let places = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var bytes = 0
        let dated = places.map { ($0, (try? $0.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast) }
        for (place, date) in dated.sorted(by: { $0.1 > $1.1 }) {
            let age = -date.timeIntervalSinceNow
            // Something half made; another copy of the app could still be at it.
            if place.lastPathComponent.hasPrefix(".") {
                if age > 24 * 3600 { try? files.removeItem(at: place) }
                continue
            }
            let inside = (try? files.contentsOfDirectory(at: place, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            bytes += inside.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
            // What was used an hour ago may be open right now.
            if age > Self.longestAge || (bytes > Self.mostBytes && age > 12 * 3600) { try? files.removeItem(at: place) }
        }
    }
}
