// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class RemarksTests: XCTestCase {
    private func song() -> Project {
        var project = Project() // of 120 to the minute
        let piano = project.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano"))
        _ = project.addClip(on: piano, start: 0, length: 16)
        project.addRemark("Louder here", at: 9)
        project.addRemark(" Softer ", at: 3)
        project.addRemark("For Ella", at: nil)
        return project
    }

    func testOrder() throws {
        var project = song()
        XCTAssertEqual(project.remarks.map(\.text), ["For Ella", "Softer", "Louder here"])
        XCTAssertNil(project.addRemark(" \n", at: 1))
        project.update(remark: project.remarks[1].id) { $0.isDone = true }
        let read = try ProjectDocument.decode(ProjectDocument(project: project).encoded()).project
        XCTAssertEqual(read.remarks, project.remarks)
        XCTAssertFalse(read.isSameSong(as: song()))
        project.removeRemarks([project.remarks[1].id])
        XCTAssertEqual(project.remarks.map(\.text), ["For Ella", "Louder here"])
        XCTAssertEqual(project.asTemplate.remarks, [])
    }

    func testTheyStayInTheirBars() {
        var project = song()
        project.setTempo(Tempo(bpm: 60))
        XCTAssertEqual(project.remarks.map(\.start), [nil, 6, 18])
    }

    func testTheSongIsArrangedAnew() {
        var project = song()
        project.arrange([0..<2, 8..<Double.infinity])
        // The bar that it was about has gone.
        XCTAssertEqual(project.remarks.map(\.start), [nil, 2, 3])
        project = song()
        project.arrange([8..<16, 0..<8, 0..<8])
        XCTAssertEqual(project.remarks.map(\.text), ["For Ella", "Louder here", "Softer"])
        XCTAssertEqual(project.remarks.map(\.start), [nil, 1, 11])
        project = song()
        project.arrange([0..<8])
        XCTAssertEqual(project.remarks.map(\.start), [nil, 3, 8])
    }

    func testThoseOfAFriend() {
        let mine = song()
        var theirs = mine, project = mine
        XCTAssertEqual(OtherProject(theirs, for: mine).extras, [])
        theirs.update(remark: theirs.remarks[1].id) { $0.isDone = true }
        theirs.addRemark("A guitar?", at: 5)
        project.addRemark("Mine", at: 1)
        let other = OtherProject(theirs, for: project)
        XCTAssertEqual(other.extras, [.remarks])
        project.add([], of: other, replacing: false, extras: [.remarks])
        XCTAssertEqual(project.remarks.map(\.text), ["For Ella", "Mine", "Softer", "A guitar?", "Louder here"])
        XCTAssertEqual(project.remarks.map(\.isDone), [false, false, true, false, false])
        XCTAssertEqual(OtherProject(theirs, for: project).extras, [])
        // The one that was changed later is right, whoever adds the other.
        project.update(remark: mine.remarks[1].id, now: Date(timeIntervalSinceNow: 60)) { $0.text = "Much softer" }
        XCTAssertEqual(OtherProject(theirs, for: project).extras, [])
        theirs.addRemark("And a choir", at: nil)
        project.add([], of: OtherProject(theirs, for: project), replacing: false, extras: [.remarks])
        XCTAssertEqual(project.remarks.map(\.text), ["For Ella", "And a choir", "Mine", "Much softer", "A guitar?", "Louder here"])
    }
}
