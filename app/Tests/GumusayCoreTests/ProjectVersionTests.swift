// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class ProjectVersionTests: XCTestCase {
    private var folder: URL!
    private var package: ProjectPackage { ProjectPackage(url: folder.appending(path: "Song.gumusay")) }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func project(_ tracks: Int) -> Project {
        var project = Project()
        for i in 0..<tracks {
            let track = project.addTrack(name: "T\(i)", instrument: Project.Effect(plugin: "Gumusay:organ", name: ""))
            _ = project.addClip(on: track, start: 0, length: Double(i + 1))
        }
        return project
    }

    /// As if the project had been saved some time ago.
    private func age(_ seconds: Double) throws {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -seconds)], ofItemAtPath: package.document.path)
    }

    func testEverySaveKeepsWhatWasThere() throws {
        try package.write(project(1), current: nil)
        XCTAssertEqual(package.versions(), [])
        try age(3600)
        try package.write(project(2), current: package)
        var versions = package.versions()
        XCTAssertEqual(versions.map(\.tracks), [1])
        XCTAssertEqual(versions[0].length, 1)
        XCTAssertNil(versions[0].name)
        XCTAssertEqual(versions[0].date.timeIntervalSinceNow, -3600, accuracy: 5)
        // The last version is an hour old.
        try package.write(project(3), current: package)
        XCTAssertEqual(package.versions().map(\.tracks), [2, 1])
        // Now it is new, and the third was there for a moment only.
        try package.write(project(3), current: package)
        XCTAssertEqual(package.versions().map(\.tracks), [2, 1])
        // But what was there for longer is kept, however near the last one is.
        try age(700)
        try package.write(project(4), current: package)
        versions = package.versions()
        XCTAssertEqual(versions.map(\.tracks).sorted(), [1, 2, 3])
        XCTAssertEqual(try versions.map { try package.read($0).tracks.count }, versions.map(\.tracks))
        XCTAssertEqual(try package.read().tracks.count, 4)
    }

    func testNames() throws {
        XCTAssertThrowsError(try package.keepVersion(named: "Before"))
        try package.write(project(1), current: nil)
        try package.keepVersion(named: "Eski miks / 1")
        try package.keepVersion(named: "Eski miks / 1")
        XCTAssertEqual(package.versions().map(\.name), ["Eski miks / 1", "Eski miks / 1"])
        try package.remove(package.versions()[0])
        XCTAssertEqual(package.versions().count, 1)
        XCTAssertEqual(try package.read(package.versions()[0]), try package.read())
    }

    /// The audio of an old version is still there when the project does not use
    /// it any more, and is found at its new place.
    func testAudio() throws {
        let sound = folder.appending(path: "a.wav")
        try Data("sound".utf8).write(to: sound)
        var project = Project()
        project.addTrack(name: "A", file: project.addFile(sound.path, length: 3))
        try package.write(project, current: nil)
        try age(3600)
        try package.write(Project(), current: package)
        let moved = ProjectPackage(url: folder.appending(path: "Moved.gumusay"))
        try FileManager.default.moveItem(at: package.url, to: moved.url)
        let old = try moved.read(try XCTUnwrap(moved.versions().first))
        let file = try XCTUnwrap(old.usedFiles.first)
        XCTAssertTrue(file.path.hasPrefix(moved.url.path))
        XCTAssertEqual(try Data(contentsOf: file.url), Data("sound".utf8))
    }

    func testBrokenOnesAreLeftOut() throws {
        try package.write(project(1), current: nil)
        try package.keepVersion(named: "x")
        let versions = package.url.appending(path: "Versions")
        try Data("{".utf8).write(to: versions.appending(path: "2026-01-01 00.00.00 AAAA.json"))
        try Data("{}".utf8).write(to: versions.appending(path: "notes.json"))
        XCTAssertEqual(package.versions().map(\.name), ["x"])
    }

    func testWhatStays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
        let files = ["2026-10-02 10.00.00 AAAA.json", "2026-10-20 10.00.00 AAAA.json", "2026-10-20 09.00.00 AAAA named.json",
                     "2027-01-10 08.00.00 AAAA.json", "2027-01-10 21.00.00 AAAA.json", "2027-01-14 09.00.00 AAAA.json", "2027-01-14 23.00.00 AAAA.json", "2027-01-15 07.00.00 AAAA.json"]
        XCTAssertEqual(Set(ProjectPackage.superfluous(files.shuffled(), now: now)), ["2026-10-02 10.00.00 AAAA.json", "2027-01-10 08.00.00 AAAA.json"])
        XCTAssertEqual(ProjectPackage.superfluous([], now: now), [])
    }

    /// A plug-in of another maker keeps the settings that it has, unless it is
    /// loaded anew.
    func testGoingBackBringsTheSettingsOfPlugIns() throws {
        var old = project(1)
        let track = old.tracks[0].id
        var plugin = Project.Effect(plugin: "VST3:x", name: "X"), same = Project.Effect(plugin: "VST3:y", name: "Y"), own = Project.Effect(plugin: "Gumusay:eq", name: "EQ")
        (plugin.state, same.state, own.state) = ("then", "always", "a=1")
        old.update(track: track) { $0.effects = [plugin, same, own] }
        old.update(track: track) { $0.set(Automation(target: .effect(plugin.id, parameter: "gain"), points: [.init(time: 0, value: 1)])) }
        var now = old
        now.update(track: track) { ($0.effects[0].state, $0.effects[2].state) = ("now", "a=2") }
        let back = old.loadedAnew(over: now), effects = back.tracks[0].effects
        XCTAssertNotEqual(effects[0].id, plugin.id)
        XCTAssertEqual(effects.map(\.state), ["then", "always", "a=1"])
        XCTAssertEqual(effects.dropFirst().map(\.id), [same.id, own.id])
        XCTAssertNotNil(back.tracks[0].automation(of: .effect(effects[0].id, parameter: "gain")))
        XCTAssertNil(back.tracks[0].automation(of: .effect(plugin.id, parameter: "gain")))
        XCTAssertEqual(old.loadedAnew(over: old), old)
    }

    func testTheSameFolderWithASlash() throws {
        try package.write(project(1), current: nil)
        try age(3600)
        try package.write(project(2), current: ProjectPackage(url: folder.appending(path: "Song.gumusay/", directoryHint: .isDirectory)))
        XCTAssertEqual(package.versions().map(\.tracks), [1])
    }

    func testKnobsAreAChange() {
        var linked = project(1)
        linked.link(Knob(channel: 1, number: 21), to: .volume(linked.tracks[0].id))
        XCTAssertFalse(linked.isSameSong(as: project(0)))
        var without = linked
        without.link(nil, to: .volume(linked.tracks[0].id))
        XCTAssertFalse(linked.isSameSong(as: without))
    }
}
