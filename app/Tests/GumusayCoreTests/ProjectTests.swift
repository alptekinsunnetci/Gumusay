// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ProjectTests: XCTestCase {
    /// Two tracks, each with a file of ten seconds.
    private func song() -> Project {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 10))
        project.addTrack(name: "B", file: project.addFile("/b.wav", length: 10), start: 5)
        return project
    }

    /// The clips of a track as "start+offset:length".
    private func row(_ project: Project, _ track: Int) -> [String] {
        project.tracks[track].clips.map { String(format: "%g+%g:%g", $0.start, $0.offset, $0.length) }
    }

    func testSnap() {
        XCTAssertEqual(TimelineMath.snap(1.05, to: [0, 1, 2], pointsPerSecond: 100), 1)
        XCTAssertEqual(TimelineMath.snap(1.2, to: [0, 1, 2], pointsPerSecond: 100), 1.2)
        XCTAssertEqual(TimelineMath.snap(1.2, to: [0, 1, 2], pointsPerSecond: 10), 1)
        XCTAssertEqual(TimelineMath.snap(1.2, to: [], pointsPerSecond: 10), 1.2)
        // A clip from 1 to 3 near 5 and 8: its end, its start, neither.
        XCTAssertEqual(TimelineMath.snapMove(from: 1, length: 2, by: 1.95, to: [5, 8], pointsPerSecond: 100), 2)
        XCTAssertEqual(TimelineMath.snapMove(from: 1, length: 2, by: 7.05, to: [5, 8], pointsPerSecond: 100), 7)
        XCTAssertEqual(TimelineMath.snapMove(from: 1, length: 2, by: 0.5, to: [5, 8], pointsPerSecond: 100), 0.5)
    }

    func testTrim() {
        var project = song()
        let clip = project.tracks[1].clips[0].id // from 5 to 15
        project.trimClip(clip, .leading, to: 7)
        XCTAssertEqual(row(project, 1), ["7+2:8"])
        project.trimClip(clip, .trailing, to: 9)
        XCTAssertEqual(row(project, 1), ["7+2:2"])
        project.trimClip(clip, .trailing, to: 99)
        XCTAssertEqual(row(project, 1), ["7+2:8"], "no further than the file")
        project.trimClip(clip, .leading, to: 0)
        XCTAssertEqual(row(project, 1), ["5+0:10"], "back to its beginning")
        project.trimClip(clip, .leading, to: 99)
        XCTAssertEqual(project.clip(clip)?.length ?? 0, Project.shortestClip, accuracy: 1e-9)
    }

    func testSplitAndRemove() {
        var project = song()
        project.splitClips([], at: 6)
        XCTAssertEqual(row(project, 0), ["0+0:6", "6+6:4"])
        XCTAssertEqual(row(project, 1), ["5+0:1", "6+1:9"])
        XCTAssertEqual(Set(project.clips.map(\.id)).count, 4)
        project.splitClips([], at: 6)
        XCTAssertEqual(project.clips.count, 4, "nothing to cut at an edge")
        project.splitClips([project.tracks[0].clips[0].id], at: 2)
        XCTAssertEqual(row(project, 0), ["0+0:2", "2+2:4", "6+6:4"])
        project.removeClips([project.tracks[0].clips[1].id])
        XCTAssertEqual(row(project, 0), ["0+0:2", "6+6:4"])
        XCTAssertEqual(project.length, 15)
    }

    func testMove() {
        var project = song()
        let (a, b) = (project.tracks[0].clips[0].id, project.tracks[1].clips[0].id)
        project.moveClips([b], by: -99, tracks: 0)
        XCTAssertEqual(row(project, 1), ["0+0:10"], "not before the beginning")
        project.moveClips([a, b], by: 3, tracks: 1)
        XCTAssertEqual([row(project, 0), row(project, 1)], [["3+0:10"], ["3+0:10"]], "both stay on their tracks")
        project.moveClips([a], by: 4, tracks: 5)
        XCTAssertEqual([row(project, 0), row(project, 1)], [[], ["3+0:4", "7+0:10"]], "the moved clip covers the other")
        XCTAssertEqual(project.trackIndex(ofClip: a), 1)
    }

    func testOverlaps() {
        var project = song()
        let b = project.tracks[1].clips[0].id
        project.trimClip(b, .trailing, to: 7) // two seconds
        project.moveClips([b], by: -1, tracks: -1) // into the middle of the other
        XCTAssertEqual(row(project, 0), ["0+0:4", "4+0:2", "6+6:4"])
        XCTAssertEqual(Set(project.clips.map(\.id)).count, 3)
        let first = project.tracks[0].clips[0].id
        project.trimClip(first, .trailing, to: 5)
        XCTAssertEqual(row(project, 0), ["0+0:5", "5+1:1", "6+6:4"], "it covers the beginning of the next")
        project.moveClips([project.tracks[0].clips[2].id], by: -6, tracks: 0)
        XCTAssertEqual(row(project, 0), ["0+6:4", "4+4:1", "5+1:1"])
    }

    func testDuplicate() {
        var project = song()
        let ids = Set(project.clips.map(\.id)) // together from 0 to 15
        let copies = project.duplicateClips(ids)
        XCTAssertEqual([row(project, 0), row(project, 1)], [["0+0:10", "15+0:10"], ["5+0:10", "20+0:10"]])
        XCTAssertEqual(copies.count, 2)
        XCTAssertTrue(copies.isDisjoint(with: ids))
        XCTAssertEqual(project.duplicateClips([]), [])
    }

    func testMuteAndTrackOrder() {
        var project = song()
        let ids = project.clips.map(\.id)
        project.toggleMute(clips: [ids[0]])
        project.toggleMute(clips: Set(ids))
        XCTAssertEqual(project.clips.map(\.mute), [true, true])
        project.toggleMute(clips: Set(ids))
        XCTAssertEqual(project.clips.map(\.mute), [false, false])
        project.moveTrack(project.tracks[0].id, by: 1)
        XCTAssertEqual(project.tracks.map(\.name), ["B", "A"])
        project.moveTrack(project.tracks[0].id, by: -1)
        XCTAssertEqual(project.tracks.map(\.name), ["B", "A"])
    }

    func testStems() {
        var project = song()
        let song = project.tracks[0], file = project.files[0].id
        project.update(track: song.id) { $0.volume = -6 }
        project.splitClips([song.clips[0].id], at: 4)
        project.moveClips([project.tracks[0].clips[1].id], by: 2, tracks: 0)
        let stems = ["Vocals", "Drums"].map { (name: $0, file: project.addFile("/\($0).wav", length: 10)) }
        var mixed = project
        project.addStems(stems, of: file, below: song.id)
        XCTAssertEqual(project.tracks.map(\.name), ["A", "Vocals", "Drums", "B"])
        XCTAssertEqual([row(project, 1), row(project, 2)], [["0+0:4", "6+4:6"], ["0+0:4", "6+4:6"]], "cut like the song")
        XCTAssertEqual(project.tracks.map(\.volume), [-6, -6, -6, 0])
        XCTAssertEqual(project.tracks.map(\.mute), [true, false, false, false])

        // With something else on the track only the clips of the song are muted.
        mixed.moveClips([mixed.tracks[1].clips[0].id], by: 20, tracks: -1)
        mixed.addStems(stems, of: file, below: song.id)
        XCTAssertFalse(mixed.tracks[0].mute)
        XCTAssertEqual(mixed.tracks[0].clips.map(\.mute), [true, true, false])
    }

    func testHistory() {
        var history = History()
        var project = song()
        let states = [project]
        XCTAssertNil(history.undo(from: project))
        for volume in [-1.0, -2, -3] { // one movement of a fader
            history.record(project, gesture: "volume")
            project.tracks[0].volume = volume
        }
        history.endGesture()
        history.record(project, gesture: "volume")
        project.tracks[0].volume = -9
        project = history.undo(from: project)!
        XCTAssertEqual(project.tracks[0].volume, -3)
        project = history.undo(from: project)!
        XCTAssertEqual(project, states[0])
        XCTAssertFalse(history.canUndo)
        project = history.redo(from: project)!
        XCTAssertEqual(project.tracks[0].volume, -3)
        history.record(project)
        XCTAssertFalse(history.canRedo, "a new change ends redoing")
    }
}

final class ProjectPackageTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func source(_ name: String, _ text: String) throws -> URL {
        let url = folder.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func song() throws -> Project {
        var project = Project()
        // Two different files with the same name.
        for (place, text) in [("x", "one"), ("y", "two")] {
            let file = project.addFile(try source("\(place)/Çalgı.wav", text).path, length: 3)
            project.addTrack(name: place, file: file)
        }
        project.addFile(try source("unused.wav", "unused").path, length: 1)
        var effect = Project.Effect(plugin: "AudioUnit:Effects/aufx,lpas,appl", name: "AULowpass")
        effect.state = "123.abc"
        project.tracks[0].effects = [effect]
        return project
    }

    private func texts(_ project: Project) throws -> [String] {
        try project.files.map { try String(contentsOf: $0.url, encoding: .utf8) }
    }

    func testSaveAndOpen() throws {
        let project = try song()
        let package = ProjectPackage(url: folder.appending(path: "Şarkı.gumusay"))
        try package.write(project, current: nil)
        // It has to work without the originals, and at another place.
        for name in ["x", "y", "unused.wav"] { try FileManager.default.removeItem(at: folder.appending(path: name)) }
        let moved = ProjectPackage(url: folder.appending(path: "Moved.gumusay"))
        try FileManager.default.moveItem(at: package.url, to: moved.url)
        let opened = try moved.read()
        XCTAssertEqual(opened.tracks, project.tracks)
        XCTAssertEqual(try texts(opened), ["one", "two"], "only the files in use")
        XCTAssertTrue(opened.files.allSatisfy { $0.path.hasPrefix(moved.url.path) })
        XCTAssertEqual(moved.name, "Moved")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Moved.gumusay"], "nothing is left over")
    }

    func testSaveAgain() throws {
        var project = try song()
        let package = ProjectPackage(url: folder.appending(path: "Song.gumusay"))
        try package.write(project, current: nil)
        try FileManager.default.removeItem(at: folder.appending(path: "x")) // it is in the package
        project.tracks[0].name = "new name"
        project.addTrack(name: "z", file: project.addFile(try source("z.wav", "three").path, length: 1))
        try package.write(project, current: package)
        let opened = try package.read()
        XCTAssertEqual(opened.tracks, project.tracks)
        XCTAssertEqual(try texts(opened), ["one", "two", "three"])

        // Under a new name, from what is open and from what was opened.
        for (index, state) in [project, opened].enumerated() {
            let copy = ProjectPackage(url: folder.appending(path: "Copy \(index).gumusay"))
            try copy.write(state, current: package)
            XCTAssertEqual(try texts(copy.read()), ["one", "two", "three"])
        }
    }

    func testReplaceAnotherProject() throws {
        let package = ProjectPackage(url: folder.appending(path: "Song.gumusay"))
        try package.write(try song(), current: nil)
        var other = Project()
        other.addTrack(name: "other", file: other.addFile(try source("other.wav", "other").path, length: 1))
        try package.write(other, current: nil)
        XCTAssertEqual(try package.read().tracks, other.tracks)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: package.url.appending(path: "Audio").path).count, 1)
    }

    func testMissingAudioDoesNotKeepTheRestFromBeingSaved() throws {
        var project = try song()
        let package = ProjectPackage(url: folder.appending(path: "Song.gumusay"))
        XCTAssertEqual(try package.write(project, current: nil), [])
        let gone = folder.appending(path: "gone.wav")
        project.addTrack(name: "gone", file: project.addFile(gone.path, length: 1))
        XCTAssertEqual(try package.write(project, current: package), ["gone.wav"])
        XCTAssertEqual(try package.read().tracks.map(\.name), project.tracks.map(\.name))
        // When it is there again, the next save takes it along.
        try Data("sound".utf8).write(to: gone)
        XCTAssertEqual(try package.write(project, current: package), [])
        let read = try package.read(), file = try XCTUnwrap(read.files.last)
        XCTAssertEqual(try Data(contentsOf: file.url), Data("sound".utf8))
        XCTAssertEqual(try ProjectPackage(url: folder.appending(path: "New.gumusay")).write(project, current: package), [])
    }

    func testMovedPackage() throws {
        let old = ProjectPackage(url: folder.appending(path: "Song.gumusay")), new = ProjectPackage(url: folder.appending(path: "Other name.gumusay"))
        try old.write(try song(), current: nil)
        var project = try old.read()
        XCTAssertFalse(project.files.isEmpty)
        try FileManager.default.moveItem(at: old.url, to: new.url)
        XCTAssertFalse(old.exists)
        XCTAssertTrue(new.exists)
        project = new.moved(project, from: old)
        for file in project.files { XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), file.path) }
        XCTAssertEqual(try new.write(project, current: new), [])
        XCTAssertEqual(try new.read(), project)
        // What is elsewhere stays there.
        var other = Project()
        other.addTrack(name: "a", file: other.addFile("/elsewhere/a.wav", length: 1))
        XCTAssertEqual(new.moved(other, from: old), other)
    }

    func testLongNames() throws {
        for name in [String(repeating: "x", count: 240), String(repeating: "ş", count: 120)] {
            let source = folder.appending(path: name + ".wav")
            try Data("sound".utf8).write(to: source)
            var project = Project()
            project.addTrack(name: "a", file: project.addFile(source.path, length: 1))
            let package = ProjectPackage(url: folder.appending(path: "Long.gumusay"))
            XCTAssertEqual(try package.write(project, current: nil), [])
            // It keeps its name from then on.
            let read = try package.read()
            XCTAssertEqual(try package.write(read, current: package), [])
            XCTAssertEqual(try package.read(), read)
        }
    }

    func testRefusesWhatItCannotRead() throws {
        let package = ProjectPackage(url: folder.appending(path: "Song.gumusay"))
        XCTAssertThrowsError(try package.read()) { XCTAssertEqual($0 as? ProjectError, .unreadable) }
        for (text, error) in [("no json", ProjectError.unreadable), (#"{"format": 1}"#, .unreadable), (#"{"format": 99, "new": 1}"#, .newerFormat)] {
            _ = try source("Song.gumusay/project.json", text)
            XCTAssertThrowsError(try package.read()) { XCTAssertEqual($0 as? ProjectError, error) }
        }
    }

    func testRecovery() throws {
        let store = RecoveryStore(folder: folder.appending(path: "Recovery"))
        XCTAssertNil(store.read())
        let project = try song(), package = folder.appending(path: "Song.gumusay")
        try store.write(project, package: package)
        XCTAssertEqual(store.read()?.project, project)
        XCTAssertEqual(store.read()?.package?.path, package.path)
        try store.write(project, package: nil)
        XCTAssertNil(store.read()?.package)
        store.clear()
        XCTAssertNil(store.read())

        // Without waiting: the last one stays, and none comes after the end.
        var other = project
        for name in ["one", "two", "three"] {
            other.tracks[0].name = name
            store.writeSoon(other, package: nil)
        }
        store.wait()
        XCTAssertEqual(store.read()?.project.tracks[0].name, "three")
        store.writeSoon(other, package: nil)
        store.clear()
        store.wait()
        XCTAssertNil(store.read())
    }

    func testUnreadableRecovery() throws {
        let store = RecoveryStore(folder: folder.appending(path: "Recovery")), project = try song()
        try store.write(project, package: nil)
        let file = store.folder.appending(path: "project.json")
        let good = try Data(contentsOf: file)
        // Of a newer version: it stays when another copy is written.
        try "{}".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertNil(store.read())
        XCTAssertTrue(store.exists)
        store.setAside()
        try store.write(Project(), package: nil)
        XCTAssertEqual(store.read()?.project, Project())
        store.clear()
        XCTAssertTrue(store.exists)
        XCTAssertNil(store.read())
        // The newer version is there and finds it.
        let old = try XCTUnwrap(try FileManager.default.contentsOfDirectory(at: store.folder, includingPropertiesForKeys: nil).first)
        try good.write(to: old)
        XCTAssertEqual(store.read()?.project, project)
        XCTAssertEqual(store.read()?.project, project)
        store.clear()
        XCTAssertFalse(store.exists)
    }

    func testInterruptedLoading() {
        let store = RecoveryStore(folder: folder.appending(path: "Recovery")), package = folder.appending(path: "Song.gumusay")
        XCTAssertNil(store.interruptedLoading())
        store.beginLoading(package: package)
        store.endLoading()
        XCTAssertNil(store.interruptedLoading())
        store.beginLoading(package: package)
        XCTAssertEqual(store.interruptedLoading()?.package?.path, package.path)
        XCTAssertNil(store.interruptedLoading()) // says it once
        store.beginLoading(package: nil)
        XCTAssertEqual(store.interruptedLoading(), .init(package: nil))
    }
}
