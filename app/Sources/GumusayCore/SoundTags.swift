// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Title, artist, cover and the like inside a sound file, where players and
/// music shops look for them. The sound itself is not touched.
public struct SoundTags: Equatable, Sendable {
    public var details = SongDetails()
    public var bpm: Double?
    /// Such as "F#m".
    public var key: String?
    public var lyrics: String?

    public init() {}

    enum Problem: Error { case unknownFile }

    /// Writes them into a complete WAV, FLAC or M4A file. If something goes
    /// wrong, the file still plays as before.
    public func write(to file: URL) throws {
        guard self != SoundTags() else { return }
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        let start = try handle.read(upToCount: 12) ?? Data()
        if start.starts(with: Data("RIFF".utf8)), start.suffix(4) == Data("WAVE".utf8) {
            try writeWAV(handle)
        } else if start.starts(with: Data("fLaC".utf8)) {
            try writeFLAC(handle, file)
        } else if start.count == 12, start[4..<8] == Data("ftyp".utf8) {
            try writeM4A(handle)
        } else {
            throw Problem.unknownFile
        }
    }

    // MARK: WAV

    /// Two lists at the end: the old one of WAV, and that of MP3 files, which
    /// has room for a picture.
    private func writeWAV(_ handle: FileHandle) throws {
        let end = try handle.seekToEnd()
        var new = Data(count: Int(end % 2))
        var info = Data("INFO".utf8)
        for (name, text) in [("INAM", details.title), ("IART", details.artist), ("IPRD", details.album), ("ICRD", details.year), ("IGNR", details.genre)] where !text.isEmpty {
            info += Self.chunk(name, Data(text.utf8) + [0])
        }
        if info.count > 4 { new += Self.chunk("LIST", info) }
        new += Self.chunk("id3 ", id3)
        let size = end + UInt64(new.count) - 8
        guard size < UInt64(UInt32.max) else { throw Problem.unknownFile }
        try handle.write(contentsOf: new)
        try handle.seek(toOffset: 4)
        try handle.write(contentsOf: Self.little(Int(size)))
    }

    private static func chunk(_ name: String, _ content: Data) -> Data {
        Data(name.utf8) + little(content.count) + content + Data(count: content.count % 2)
    }

    /// ID3 2.3, which more programs read than 2.4.
    var id3: Data {
        func text(_ string: String) -> Data { Data([0xFF, 0xFE]) + string.utf16.reduce(into: Data()) { $0 += [UInt8($1 & 255), UInt8($1 >> 8)] } }
        func frame(_ name: String, _ content: Data) -> Data { Data(name.utf8) + Self.big(content.count, 4) + [0, 0] + content }
        var frames = Data()
        let year = String(details.year.prefix(4))
        let texts = [("TIT2", details.title), ("TPE1", details.artist), ("TALB", details.album), ("TYER", year.allSatisfy(\.isNumber) ? year : ""),
                     ("TCON", details.genre), ("TBPM", bpm.map { String(Int($0.rounded())) } ?? ""), ("TKEY", key ?? "")]
        for (name, value) in texts where !value.isEmpty { frames += frame(name, [1] + text(value)) }
        if let lyrics { frames += frame("USLT", [1] + Data("und".utf8) + text("") + [0, 0] + text(lyrics)) }
        if let cover = details.cover, let size = PictureSize(cover) {
            frames += frame("APIC", [0] + Data((size.isPNG ? "image/png" : "image/jpeg").utf8) + [0, 3, 0] + cover)
        }
        // Seven bits in each byte of the size.
        let size = (0..<4).map { UInt8(frames.count >> (7 * (3 - $0)) & 127) }
        return Data("ID3".utf8) + [3, 0, 0] + size + frames
    }

    // MARK: FLAC

    /// The blocks before the sound are written anew, so the sound moves.
    private func writeFLAC(_ handle: FileHandle, _ file: URL) throws {
        var blocks: [(kind: UInt8, content: Data)] = [], isLast = false
        try handle.seek(toOffset: 4)
        while !isLast {
            guard let head = try handle.read(upToCount: 4), head.count == 4 else { throw Problem.unknownFile }
            let count = Self.number(head[1...])
            guard let content = count == 0 ? Data() : try handle.read(upToCount: count), content.count == count else { throw Problem.unknownFile }
            isLast = head[0] & 128 != 0
            // Not the empty room and what is written here.
            if ![1, 4, 6].contains(head[0] & 127) { blocks.append((head[0] & 127, content)) }
        }
        guard blocks.first?.kind == 0 else { throw Problem.unknownFile }

        let texts = [("TITLE", details.title), ("ARTIST", details.artist), ("ALBUM", details.album), ("DATE", details.year), ("GENRE", details.genre),
                     ("BPM", bpm.map { String(Int($0.rounded())) } ?? ""), ("INITIALKEY", key ?? ""), ("LYRICS", lyrics ?? "")].filter { !$0.1.isEmpty }
        func counted(_ text: String) -> Data { Self.little(text.utf8.count) + Data(text.utf8) }
        blocks.append((4, texts.reduce(counted("Gümüşay") + Self.little(texts.count)) { $0 + counted("\($1.0)=\($1.1)") }))
        if let cover = details.cover, let size = PictureSize(cover) {
            let kind = size.isPNG ? "image/png" : "image/jpeg"
            var picture = Self.big(3, 4) + Self.big(kind.utf8.count, 4)
            picture += Data(kind.utf8) + Self.big(0, 4)
            for value in [size.width, size.height, size.isPNG ? 32 : 24, 0, cover.count] { picture += Self.big(value, 4) }
            blocks.append((6, picture + cover))
        }
        blocks.removeAll { $0.content.count >= 1 << 24 }

        let new = file.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).flac")
        defer { try? FileManager.default.removeItem(at: new) }
        guard FileManager.default.createFile(atPath: new.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let output = try FileHandle(forWritingTo: new)
        try output.write(contentsOf: Data("fLaC".utf8))
        for (index, block) in blocks.enumerated() {
            try output.write(contentsOf: Data([block.kind | (index == blocks.count - 1 ? 128 : 0)]) + Self.big(block.content.count, 3) + block.content)
        }
        while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { try output.write(contentsOf: part) }
        try output.close()
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: new, to: file)
    }

    // MARK: M4A

    private struct Box {
        let kind: Data
        let content: Data
        var data: Data { SoundTags.big(content.count + 8, 4) + kind + content }

        init(_ kind: String, _ content: Data) { (self.kind, self.content) = (Data(kind.map { UInt8($0.unicodeScalars.first!.value) }), content) }
        init(kind: Data, content: Data) { (self.kind, self.content) = (kind, content) }

        func isKind(_ name: String) -> Bool { kind == Box(name, Data()).kind }

        static func all(in data: Data) throws -> [Box] {
            var boxes: [Box] = [], place = data.startIndex
            while data.endIndex - place >= 8 {
                let size = SoundTags.number(data[place..<(place + 4)])
                guard size >= 8, size <= data.endIndex - place else { throw Problem.unknownFile }
                boxes.append(Box(kind: Data(data[(place + 4)..<(place + 8)]), content: Data(data[(place + 8)..<(place + size)])))
                place += size
            }
            return boxes
        }
    }

    /// The new description of the file goes to its end, and the old one
    /// becomes free room. So the sound stays where the tables say it is.
    private func writeM4A(_ handle: FileHandle) throws {
        let end = try handle.seekToEnd()
        var place: UInt64 = 0, found: (place: UInt64, content: Data)?
        while place + 8 <= end {
            try handle.seek(toOffset: place)
            guard let head = try handle.read(upToCount: 16), head.count >= 8 else { throw Problem.unknownFile }
            var size = UInt64(Self.number(head[0..<4]))
            if size == 1, head.count == 16 { size = UInt64(Self.number(head[8..<16])) }
            guard size >= 8, place + size <= end else { throw Problem.unknownFile }
            if head[4..<8] == Data("moov".utf8) {
                guard Self.number(head[0..<4]) != 1, size < 1 << 28 else { throw Problem.unknownFile }
                try handle.seek(toOffset: place + 8)
                guard let content = try handle.read(upToCount: Int(size) - 8), content.count == Int(size) - 8 else { throw Problem.unknownFile }
                found = (place, content)
            }
            place += size
        }
        guard let found, place == end else { throw Problem.unknownFile }
        let new = Box("moov", try tagged(found.content)).data
        try handle.seek(toOffset: end)
        try handle.write(contentsOf: new)
        try handle.seek(toOffset: found.place + 4)
        try handle.write(contentsOf: Data("free".utf8))
    }

    private func tagged(_ movie: Data) throws -> Data {
        let boxes = try Box.all(in: movie)
        let user = try boxes.first { $0.isKind("udta") }.map { try Box.all(in: $0.content) } ?? []
        var old: [Box] = []
        if let meta = user.first(where: { $0.isKind("meta") })?.content, meta.count > 8 {
            // Some programs leave the version out.
            let isShort = meta[4..<8] == Data("hdlr".utf8)
            if let list = try Box.all(in: isShort ? meta : Data(meta.dropFirst(4))).first(where: { $0.isKind("ilst") }) { old = try Box.all(in: list.content) }
        }
        let mine = items
        // The encoder says there where the sound begins, for playing without a gap.
        let items = old.filter { item in !mine.contains { $0.kind == item.kind && !item.isKind("----") } } + mine
        let handler = Box("hdlr", Data(count: 8) + Data("mdirappl".utf8) + Data(count: 9))
        let meta = Box("meta", Data(count: 4) + handler.data + Box("ilst", items.reduce(Data()) { $0 + $1.data }).data)
        let all = boxes.filter { !$0.isKind("udta") } + [Box("udta", (user.filter { !$0.isKind("meta") } + [meta]).reduce(Data()) { $0 + $1.data })]
        return all.reduce(Data()) { $0 + $1.data }
    }

    private var items: [Box] {
        func item(_ name: String, _ kind: Int, _ value: Data) -> Box { Box(name, Box("data", Self.big(kind, 4) + Data(count: 4) + value).data) }
        var items = [("©nam", details.title), ("©ART", details.artist), ("©alb", details.album), ("©day", details.year), ("©gen", details.genre), ("©lyr", lyrics ?? "")]
            .filter { !$0.1.isEmpty }.map { item($0.0, 1, Data($0.1.utf8)) }
        if let bpm { items.append(item("tmpo", 21, Self.big(Int(bpm.rounded()), 2))) }
        if let key {
            let content = Box("mean", Data(count: 4) + Data("com.apple.iTunes".utf8)).data + Box("name", Data(count: 4) + Data("initialkey".utf8)).data
            items.append(Box("----", content + Box("data", Self.big(1, 4) + Data(count: 4) + Data(key.utf8)).data))
        }
        if let cover = details.cover, let size = PictureSize(cover) { items.append(item("covr", size.isPNG ? 14 : 13, cover)) }
        return items
    }

    // MARK: Numbers

    private static func little(_ value: Int) -> Data { Data((0..<4).map { UInt8(value >> (8 * $0) & 255) }) }
    private static func big(_ value: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8(value >> (8 * (count - 1 - $0)) & 255) }) }
    private static func number(_ bytes: Data) -> Int { bytes.reduce(0) { $0 << 8 | Int($1) } }
}
