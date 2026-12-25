// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class SoundTagsTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    override func setUpWithError() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// One white point.
    private let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==")!

    private var tags: SoundTags {
        var tags = SoundTags()
        tags.details.title = "Gümüş ay"
        (tags.details.artist, tags.details.album, tags.details.year, tags.details.genre) = ("Demo", "Işık", "2026", "Pop")
        tags.details.cover = picture
        (tags.bpm, tags.key, tags.lyrics) = (99.6, "F#m", "Bir\nİki")
        return tags
    }

    private func put(_ data: Data, _ name: String) throws -> URL {
        let file = folder.appending(path: name)
        try data.write(to: file)
        return file
    }

    private func big(_ value: Int, _ count: Int = 4) -> Data { Data((0..<count).map { UInt8(value >> (8 * (count - 1 - $0)) & 255) }) }
    private func box(_ name: String, _ content: Data) -> Data { join([big(content.count + 8), Data(name.unicodeScalars.map { UInt8($0.value) }), content]) }
    /// Swift does not find out by itself which of the many + between bytes is meant.
    private func join(_ parts: [Data]) -> Data { parts.reduce(Data(), +) }

    func testWAV() throws {
        let sound = Data((0..<12).map { UInt8($0) })
        let before = join([Data("RIFF".utf8), Data([20, 0, 0, 0]), Data("WAVEdata".utf8), Data([12, 0, 0, 0]), sound])
        let file = try put(before, "a.wav")
        try tags.write(to: file)
        let after = try Data(contentsOf: file)
        XCTAssertEqual(after[8..<before.count], before[8...])
        XCTAssertEqual(after[4..<8].reversed().reduce(0) { $0 << 8 | Int($1) }, after.count - 8)
        // Every chunk ends where the next one begins.
        var place = 12, names: [String] = []
        while place < after.count {
            names.append(String(decoding: after[place..<(place + 4)], as: UTF8.self))
            let size = after[(place + 4)..<(place + 8)].reversed().reduce(0) { $0 << 8 | Int($1) }
            place += 8 + size + size % 2
        }
        XCTAssertEqual(place, after.count)
        XCTAssertEqual(names, ["data", "LIST", "id3 "])
        XCTAssertNotNil(after.range(of: Data("Işık".utf8)))
        XCTAssertNotNil(after.range(of: picture))
        XCTAssertNotNil(after.range(of: join([Data("TBPM".utf8), Data([0, 0, 0, 9, 0, 0, 1, 0xFF, 0xFE, 0x31, 0, 0x30, 0, 0x30, 0])])))
    }

    func testFLAC() throws {
        let stream = Data(repeating: 7, count: 34), seek = Data(repeating: 5, count: 18), sound = Data(repeating: 0xFF, count: 3_000_000)
        let old = join([Data("fLaC".utf8), Data([0, 0, 0, 34]), stream, Data([4, 0, 0, 3, 1, 2, 3, 3, 0, 0, 18]), seek, Data([129, 0, 0, 4, 0, 0, 0, 0])])
        let file = try put(old + sound, "a.flac")
        try tags.write(to: file)
        let after = try Data(contentsOf: file)
        XCTAssertEqual(after.prefix(42), old.prefix(42))
        XCTAssertEqual(after.suffix(sound.count), sound)
        var place = 4, kinds: [UInt8] = [], isLast = false
        while !isLast {
            isLast = after[place] & 128 != 0
            kinds.append(after[place] & 127)
            place += 4 + after[(place + 1)..<(place + 4)].reduce(0) { $0 << 8 | Int($1) }
        }
        XCTAssertEqual(kinds, [0, 3, 4, 6])
        XCTAssertEqual(place, after.count - sound.count)
        XCTAssertNotNil(after.range(of: Data("TITLE=Gümüş ay".utf8)))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["a.flac"])
    }

    func testM4A() throws {
        let gapless = box("----", box("name", join([big(0), Data("iTunSMPB".utf8)]))), oldName = box("©nam", box("data", join([big(1), big(0), Data("Old".utf8)])))
        let meta = box("meta", join([big(0), box("hdlr", Data(count: 25)), box("ilst", join([gapless, oldName]))]))
        let table = box("trak", Data("where the sound is".utf8))
        let start = box("ftyp", join([Data("M4A ".utf8), big(0)])), movie = box("moov", join([table, box("udta", meta)])), sound = box("mdat", Data(repeating: 9, count: 500))
        for (name, data) in [("last.m4a", join([start, sound, movie])), ("first.m4a", join([start, movie, sound]))] {
            let file = try put(data, name)
            try tags.write(to: file)
            let after = try Data(contentsOf: file)
            // Nothing before the new description moves.
            XCTAssertEqual(after.range(of: sound), data.range(of: sound), name)
            let place = try XCTUnwrap(data.range(of: Data("moov".utf8))).lowerBound
            XCTAssertEqual(after[place..<(place + 4)], Data("free".utf8), name)
            let new = after[data.count...]
            XCTAssertEqual(new.prefix(4).reduce(0) { $0 << 8 | Int($1) }, new.count, name)
            XCTAssertNotNil(new.range(of: table), name)
            XCTAssertNotNil(new.range(of: gapless), name)
            XCTAssertNil(new.range(of: Data("Old".utf8)), name)
            XCTAssertNotNil(new.range(of: Data("Gümüş ay".utf8)), name)
            XCTAssertNotNil(new.range(of: box("tmpo", box("data", join([big(21), big(0), Data([0, 100])])))), name)
        }
    }

    func testOtherFilesStayAsTheyAre() throws {
        let short = join([Data("fLaC".utf8), Data([0, 0, 0, 34, 1, 2])])
        let broken = join([box("ftyp", Data(count: 8)), big(5000), Data("moov1234567890".utf8)])
        for (name, data) in [("a.txt", Data("Not a sound at all".utf8)), ("b.flac", short), ("c.m4a", broken)] {
            let file = try put(data, name)
            XCTAssertThrowsError(try tags.write(to: file), name)
            XCTAssertEqual(try Data(contentsOf: file), data, name)
        }
        let file = try put(Data("RIFF".utf8), "empty.wav")
        XCTAssertNoThrow(try SoundTags().write(to: file))
    }

    func testPictureSize() {
        XCTAssertEqual(PictureSize(picture).map { [$0.width, $0.height] }, [1, 1])
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 1, 0xFF, 0xC0, 0, 17, 8, 2, 0, 3, 0, 3, 0, 0])
        XCTAssertEqual(PictureSize(jpeg).map { [$0.width, $0.height] }, [768, 512])
        XCTAssertNil(PictureSize(Data("GIF89a and more than that, much more".utf8)))
        XCTAssertNil(PictureSize(Data([0xFF, 0xD8, 0xFF])))
    }

    func testWhatAProjectSays() throws {
        var project = Project()
        XCTAssertEqual(project.tags(name: "Song").details.title, "Song")
        XCTAssertNil(project.tags(name: nil).bpm)
        project.key = Key(note: 6, minor: true)
        let track = project.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:piano", name: "Piano"))
        _ = project.addClip(on: track, start: 0, length: 4)
        project.setLyrics(text: "Bir\nİki")
        var details = SongDetails()
        (details.title, details.artist, details.cover) = (" My\nsong ", "Demo ", picture)
        project.setDetails(details)
        let tags = project.tags(name: "File")
        XCTAssertEqual([tags.details.title, tags.details.artist, tags.key, tags.lyrics], ["My song", "Demo", "F#m", "Bir\nİki"])
        XCTAssertEqual(tags.bpm, 120)
        XCTAssertEqual(project.tags(name: "File", track: "Piano").details.title, "My song – Piano")
        XCTAssertNil(project.tags(name: "File", track: "Piano").details.cover)
        let read = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(read, project)
        project.setDetails({ var new = project.details; new.withLyrics = false; return new }())
        XCTAssertNil(project.tags(name: nil).lyrics)
        XCTAssertEqual([project.asTemplate.details.artist, project.asTemplate.details.title], ["Demo", ""])
    }

    /// With files of another program: SOUNDS=<folder> has plain.wav, .flac, .m4a.
    func testRealFiles() throws {
        guard let folder = ProcessInfo.processInfo.environment["SOUNDS"] else { throw XCTSkip("no files") }
        let sounds = URL(filePath: folder)
        for kind in ["wav", "flac", "m4a"] {
            let file = sounds.appending(path: "tagged.\(kind)")
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.copyItem(at: sounds.appending(path: "plain.\(kind)"), to: file)
            try tags.write(to: file)
        }
    }
}
