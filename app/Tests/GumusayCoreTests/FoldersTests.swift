// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class FoldersTests: XCTestCase {
    private func project(_ names: String = "abcdef") -> Project {
        var project = Project()
        project.tracks = names.map { Project.Track(name: String($0)) }
        return project
    }

    private func names(_ project: Project) -> String { project.tracks.map(\.name).joined() }
    private func id(_ name: String, _ project: Project) -> UUID { project.tracks.first { $0.name == name }!.id }
    /// "a[bc]d"
    private func text(_ project: Project) -> String {
        TrackRows(project).rows.map { row in
            switch row {
            case .track(let index): project.tracks[index].folder == nil ? project.tracks[index].name : project.tracks[index].name.uppercased()
            case .folder(let id, let tracks): project.folder(id)!.isClosed ? "[\(tracks.count)]" : "/"
            }
        }.joined()
    }

    func testMaking() throws {
        var project = project()
        let folder = try XCTUnwrap(project.addFolder(named: "x", of: [id("b", project), id("e", project)]))
        XCTAssertEqual(text(project), "a/BEcdf")
        XCTAssertEqual(project.tracks(in: folder), 1..<3)
        XCTAssertEqual(project.folder(ofTrack: id("e", project))?.name, "x")
        // Another one from within it is next to it.
        let other = try XCTUnwrap(project.addFolder(named: "y", of: [id("e", project), id("f", project)]))
        XCTAssertEqual(text(project), "a/EF/Bcd")
        project.put(track: id("a", project), into: other)
        XCTAssertEqual(text(project), "/EFA/Bcd")
        project.put(track: id("f", project), into: nil)
        XCTAssertEqual(text(project), "/EAf/Bcd")
        // The last one takes the folder with it.
        project.put(track: id("b", project), into: nil)
        XCTAssertEqual(text(project), "/EAfbcd")
        XCTAssertEqual(project.folders.map(\.name), ["y"])
        project.removeFolder(other)
        XCTAssertEqual(text(project), "eafbcd")
        XCTAssertNil(project.addFolder(named: "z", of: []))
    }

    func testTidying() throws {
        var project = project()
        let folder = try XCTUnwrap(project.addFolder(named: "x", of: [id("b", project), id("c", project)]))
        project.tracks.append(Project.Track(name: "g"))
        project.tracks[6].folder = folder
        project.tracks[0].folder = UUID()
        project.tidyFolders()
        XCTAssertEqual(text(project), "a/BCGdef")
        project.tracks.removeAll { $0.folder == folder }
        project.tidyFolders()
        XCTAssertEqual(project.folders, [])
    }

    func testMuting() throws {
        var project = project("abc")
        let folder = try XCTUnwrap(project.addFolder(named: "x", of: [id("b", project), id("c", project)]))
        project.tracks[1].mute = true
        project.toggleMute(ofFolder: folder)
        XCTAssertEqual(project.tracks.map(\.mute), [false, true, true])
        project.toggleMute(ofFolder: folder)
        XCTAssertEqual(project.tracks.map(\.mute), [false, false, false])
        project.toggleSolo(ofFolder: folder)
        XCTAssertEqual(project.tracks.map(\.solo), [false, true, true])
    }

    func testMovingRows() throws {
        var start = project()
        let folder = try XCTUnwrap(start.addFolder(named: "x", of: [id("b", start), id("c", start)]))
        XCTAssertEqual(text(start), "a/BCdef")
        func moved(_ from: Int, _ gap: Int) -> String {
            var project = start
            project.moveRow(from, to: gap)
            XCTAssertEqual(Set(project.tracks.map(\.id)), Set(start.tracks.map(\.id)))
            return text(project)
        }
        XCTAssertEqual(moved(0, 0), "a/BCdef")
        XCTAssertEqual(moved(0, 1), "a/BCdef")
        XCTAssertEqual(moved(0, 2), "/ABCdef", "below the name of the folder it is in it")
        XCTAssertEqual(moved(0, 3), "/BACdef")
        XCTAssertEqual(moved(0, 4), "/BCadef", "behind the last one it is not")
        XCTAssertEqual(moved(0, 7), "/BCdefa")
        XCTAssertEqual(moved(6, 0), "fa/BCde")
        XCTAssertEqual(moved(6, 1), "af/BCde")
        XCTAssertEqual(moved(2, 4), "a/CBdef", "its own folder keeps it")
        XCTAssertEqual(moved(3, 2), "a/CBdef")
        XCTAssertEqual(moved(2, 1), "ab/Cdef")
        XCTAssertEqual(moved(2, 5), "a/Cdbef")
        XCTAssertEqual(moved(1, 0), "/BCadef")
        XCTAssertEqual(moved(1, 3), "a/BCdef", "not into itself")
        XCTAssertEqual(moved(1, 5), "ad/BCef")
        XCTAssertEqual(moved(1, 7), "adef/BC")
        start.update(folder: folder) { $0.isClosed = true }
        XCTAssertEqual(text(start), "a[2]def")
        XCTAssertEqual(moved(0, 2), "[2]adef")
        XCTAssertEqual(moved(1, 5), "adef[2]")
        // One folder does not go into another.
        start.update(folder: folder) { $0.isClosed = false }
        _ = start.addFolder(named: "y", of: [id("e", start), id("f", start)])
        XCTAssertEqual(text(start), "a/BCd/EF")
        XCTAssertEqual(moved(5, 3), "a/BC/EFd")
        XCTAssertEqual(moved(1, 7), "ad/EF/BC")
    }

    func testRows() throws {
        var project = project()
        let folder = try XCTUnwrap(project.addFolder(named: "x", of: [id("b", project), id("c", project)]))
        var rows = TrackRows(project, track: 100, folder: 30)
        XCTAssertEqual(rows.tops, [0, 100, 130, 230, 330, 430, 530, 630])
        XCTAssertEqual(rows.height, 630)
        XCTAssertEqual((0..<6).map(rows.top(ofTrack:)), [0, 130, 230, 330, 430, 530])
        XCTAssertEqual(rows.tracks(from: 0, by: 40), 0)
        XCTAssertEqual(rows.tracks(from: 0, by: 90), 1)
        XCTAssertEqual(rows.tracks(from: 0, by: 9000), 5)
        XCTAssertEqual(rows.tracks(from: 3, by: -200), -2)
        XCTAssertEqual(rows.gap(for: 0, by: 10), 1)
        XCTAssertEqual(rows.gap(for: 0, by: -10), 0)
        XCTAssertEqual(rows.gap(for: 0, by: 40), 2)
        XCTAssertEqual(rows.gap(for: 4, by: 200), 7)
        XCTAssertEqual(rows.gap(for: 4, by: -200), 2)
        XCTAssertEqual(rows.gap(for: 6, by: -530), 0)
        project.update(folder: folder) { $0.isClosed = true }
        rows = TrackRows(project, track: 100, folder: 30)
        XCTAssertEqual(rows.tops, [0, 100, 130, 230, 330, 430])
        XCTAssertEqual((0..<6).map(rows.top(ofTrack:)), [0, 100, 100, 130, 230, 330])
        XCTAssertEqual((0..<6).map(rows.isShown), [true, false, false, true, true, true])
        // Clips go past the tracks that nobody sees.
        XCTAssertEqual(rows.tracks(from: 0, by: 110), 3)
        XCTAssertEqual(rows.tracks(from: 1, by: 110), 0)
        XCTAssertEqual(TrackRows(Project()).height, 0)
    }

    func testStemsAndFiles() throws {
        var project = Project()
        let song = project.addFile("/song.wav", length: 10)
        project.addTrack(name: "Song", file: song)
        project.addTrack(name: "Other", file: song)
        let stems = ["a", "b"].map { (name: $0, file: project.addFile("/\($0).wav", length: 10)) }
        project.addStems(stems, of: song.id, below: project.tracks[0].id, folder: "Stems")
        XCTAssertEqual(project.tracks.map(\.name), ["Song", "a", "b", "Other"])
        XCTAssertEqual(project.folders.map(\.name), ["Stems"])
        XCTAssertEqual(project.tracks(in: project.folders[0].id), 1..<3)
        // The stems of a stem stay in the same one.
        project.addStems([(name: "c", file: song)], of: stems[0].file.id, below: project.tracks[1].id, folder: "More")
        XCTAssertEqual(project.tracks.map(\.name), ["Song", "a", "c", "b", "Other"])
        XCTAssertEqual(project.folders.count, 1)
        let same = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(same, project)
        // Closing it is no change of the song.
        var closed = project
        closed.folders[0].isClosed = true
        XCTAssertTrue(closed.isSameSong(as: project))
        closed.folders[0].name = "x"
        XCTAssertFalse(closed.isSameSong(as: project))
        // Copies are next to the first.
        project.duplicate(project.tracks[3], withClips: true)
        project.tidyFolders()
        XCTAssertEqual(project.tracks(in: project.folders[0].id), 1..<5)
    }

    /// They are groups in the format of other programs.
    func testExchange() throws {
        var project = Project()
        let file = project.addFile("/song.wav", length: 10)
        for name in ["a", "b", "c", "d"] { project.addTrack(name: name, file: file) }
        project.tracks[1].volume = -6
        project.addFolder(named: "Both & more", of: [project.tracks[1].id, project.tracks[2].id])
        let audio = Dictionary(uniqueKeysWithValues: DAWProject.uses(of: project).map { ($0, DAWProject.Audio(path: "audio/song.wav", channels: 2, rate: 48000, length: 10)) })
        let xml = DAWProject.xml(project, version: "1", audio: audio)
        if let folder = ProcessInfo.processInfo.environment["DAWPROJECT_OUT"] {
            try xml.write(toFile: folder + "/folders.xml", atomically: true, encoding: .utf8)
        }
        let read = try DAWProject.read(Data(xml.utf8), plugins: [], instrument: { _ in Project.Effect(plugin: "piano", name: "Piano") }) { _, _ in ("/song.wav", 10) }.project
        XCTAssertEqual(read.tracks.map(\.name), ["a", "b", "c", "d"])
        XCTAssertEqual(read.folders.map(\.name), ["Both & more"])
        XCTAssertEqual(read.tracks(in: read.folders[0].id), 1..<3)
        XCTAssertEqual(read.tracks[1].volume, -6, accuracy: 0.01)
        XCTAssertEqual(read.buses.count, 0)
    }

    func testNothingGoesIntoAClosedFolder() throws {
        var project = Project()
        for name in ["A", "B", "C", "D"] { project.addTrack(name: name, file: project.addFile("/\(name).wav", length: 4)) }
        let ids = project.tracks.map(\.id), clip = project.tracks[0].clips[0].id
        let folder = try XCTUnwrap(project.addFolder(named: "F", of: [ids[1], ids[2]]))
        XCTAssertEqual(project.possibleMove(of: [clip], by: 0, tracks: 2).tracks, 2)
        project.update(folder: folder) { $0.isClosed = true }
        XCTAssertEqual(project.possibleMove(of: [clip], by: 0, tracks: 2).tracks, 0)
        XCTAssertEqual(project.possibleMove(of: [clip], by: 0, tracks: 3).tracks, 3)
    }
}
