// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore

/// Opens a big project and says how long the window does not answer while
/// something is done with it, for --measure.
@MainActor
enum Measure {
    static let tracks = 50, instruments = 10, clips = 100, notes = 100

    /// Fifty tracks with a hundred clips each. `file` is an audio file of at
    /// least ten seconds.
    static func bigProject(of file: URL) -> Project {
        var project = Project()
        let audio = project.addFile(file.path, length: 10)
        for number in 0..<tracks {
            var track = Project.Track(name: "Track \(number + 1)")
            if number % (tracks / instruments) == 0 {
                track.instrument = Project.Effect(plugin: "Gumusay:electric-piano", name: "Electric Piano")
                track.clips = (0..<clips).map { index in
                    let notes = (0..<notes).map { Note(start: Double($0) * 0.03, length: 0.1, pitch: 40 + ($0 * 7 + index) % 40) }
                    return Project.Clip(notes: notes, start: Double(index) * 3, length: 2.9)
                }
            } else {
                track.clips = (0..<clips).map { Project.Clip(file: audio.id, start: Double($0) * 3, offset: Double($0 % 7), length: 2.9) }
            }
            project.tracks.append(track)
        }
        return project
    }

    static func run(_ session: Session, file: URL) async {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let package = folder.appending(path: "Big.\(ProjectPackage.fileExtension)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try ProjectPackage(url: package).write(bigProject(of: file), current: nil)
        } catch { return print("measure: \(error)") }
        let watch = Watch()
        print("measure: \(tracks) tracks, \(tracks * clips) clips, \(instruments * clips * notes) notes")
        await show("open", watch, times: 1, for: 6) { _ in session.open([package]) }
        guard let first = session.project.tracks.dropFirst().first?.clips.first?.id else { return print("measure: nothing was opened") }
        await show("select a clip", watch) { session.selection = $0 % 2 == 0 ? [first] : [] }
        session.selection = [first]
        await show("mute a clip", watch) { _ in session.toggleMuteOfSelection() }
        await show("undo", watch) { _ in session.undo() }
        await show("move a fader", watch) { session.setVolume(-Double($0), of: session.project.tracks[1].id) }
        await show("copy for recovery", watch, for: 3) { _ in session.toggleMuteOfSelection() }
        await show("zoom", watch) { session.zoom(to: $0 % 2 == 0 ? 60 : 40) }
        let before = processorTime()
        await show("play for 5 seconds", watch, times: 1, for: 5) { _ in session.togglePlay() }
        print(String(format: "measure: %.0f %% of a processor while it plays", (processorTime() - before) / 5 * 100))
        exit(0)
    }

    /// The middle one of the longest times that the window did not answer.
    private static func show(_ name: String, _ watch: Watch, times: Int = 5, for seconds: Double = 0.7, _ action: (Int) -> Void) async {
        var all: [Double] = []
        for number in 0..<times {
            _ = watch.longest()
            action(number)
            try? await Task.sleep(for: .seconds(seconds))
            all.append(watch.longest())
        }
        print(String(format: "measure: %@: %.0f ms", name, all.sorted()[times / 2] * 1000))
        fflush(stdout)
    }

    private static func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    }

    /// Asks the main thread all the time and remembers its slowest answer.
    private final class Watch: @unchecked Sendable {
        private let lock = NSLock()
        private var slowest = 0.0

        init() {
            Thread.detachNewThread { [self] in
                let answered = DispatchSemaphore(value: 0)
                while true {
                    let asked = ProcessInfo.processInfo.systemUptime
                    DispatchQueue.main.async { answered.signal() }
                    answered.wait()
                    let time = ProcessInfo.processInfo.systemUptime - asked
                    lock.withLock { slowest = max(slowest, time) }
                    usleep(2000)
                }
            }
        }

        func longest() -> Double {
            lock.withLock {
                defer { slowest = 0 }
                return slowest
            }
        }
    }
}
