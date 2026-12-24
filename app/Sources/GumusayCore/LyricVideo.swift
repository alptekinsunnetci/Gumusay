// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What a video with the words of a song shows, and when: pages of a few lines
/// in which each word fills with colour while it is sung.
public struct LyricVideo: Equatable, Sendable {
    public enum Shape: String, CaseIterable, Identifiable, Sendable {
        case wide, square, tall
        public var id: String { rawValue }
        public var size: (width: Int, height: Int) {
            switch self {
            case .wide: (1920, 1080)
            case .square: (1080, 1080)
            case .tall: (1080, 1920)
            }
        }
        /// How many lines there are on a page.
        var lines: Int {
            switch self {
            case .wide: 3
            case .square: 4
            case .tall: 5
            }
        }
    }

    public struct Word: Equatable, Sendable {
        public let text: String
        public let start, end: Double
        /// How much of it has been sung.
        func sung(at time: Double) -> Double { min(1, max(0, (time - start) / (end - start))) }
    }

    public struct Page: Equatable, Sendable {
        public let lines: [[Word]]
        /// When it is there.
        public internal(set) var from, to: Double
        /// Three dots count the seconds until it begins.
        public internal(set) var counts = false
        var start: Double { lines[0][0].start }
    }

    /// Everything that can be seen at a time. Two frames with the same scene
    /// are the same picture.
    public struct Scene: Equatable, Sendable {
        public var page: Int?
        /// From 0 to 1.
        public var alpha = 0.0
        /// How much of each word is sung, for each line.
        public var sung: [[Double]] = []
        public var dots = 0
        public var titleAlpha = 0.0
        public var chord, next: String?
    }

    public private(set) var pages: [Page] = []
    /// Until then only the title is there.
    public let titleEnd: Double
    private let chords: [(start: Double, name: String)]

    private static let fade = 0.25
    /// So long nobody sings before the dots count.
    private static let pause = 4.5
    private static let lead = 3.3

    public static func == (a: LyricVideo, b: LyricVideo) -> Bool { a.pages == b.pages && a.titleEnd == b.titleEnd && a.chords.map(\.name) == b.chords.map(\.name) && a.chords.map(\.start) == b.chords.map(\.start) }

    public init(_ project: Project, shape: Shape, withChords: Bool = false) {
        let all = project.lyrics, sections = project.sections.map(\.start)
        let lines = all.enumerated().map { index, line -> [Word] in
            let limit = index + 1 < all.count ? max(line.words.last!.start + 0.1, min(line.end, all[index + 1].start)) : line.end
            return line.words.enumerated().map { place, word in
                let next = place + 1 < line.words.count ? line.words[place + 1].start : limit
                return Word(text: word.text, start: word.start, end: max(word.start + 0.05, min(next, word.start + 3)))
            }
        }
        // Lines that belong together, in pages that are about as full.
        var blocks: [[[Word]]] = []
        for line in lines {
            if let last = blocks.last?.last, line[0].start - last.last!.end < 3, !sections.contains(where: { $0 > last[0].start + 0.3 && $0 <= line[0].start + 0.3 }) {
                blocks[blocks.count - 1].append(line)
            } else {
                blocks.append([line])
            }
        }
        for block in blocks {
            let count = (block.count + shape.lines - 1) / shape.lines
            var first = 0
            for index in 0..<count {
                let end = block.count * (index + 1) / count
                pages.append(Page(lines: Array(block[first..<end]), from: block[first][0].start, to: block[end - 1].last!.end))
                first = end
            }
        }
        for index in pages.indices {
            let start = pages[index].start, before = index > 0 ? pages[index - 1].to : 0
            if start - before > Self.pause || index == 0 && start > Self.lead {
                pages[index].from = start - Self.lead
                pages[index].counts = true
                if index > 0 { pages[index - 1].to += 1 }
            } else {
                let turn = index == 0 ? 0 : min(start, before + min(0.5, max(0, start - before) / 2))
                pages[index].from = turn
                if index > 0 { pages[index - 1].to = turn }
            }
        }
        if let last = pages.indices.last { pages[last].to += 1.5 }
        let first = pages.first?.from ?? .infinity
        titleEnd = first >= 1.5 ? min(first, 8) : 0
        chords = withChords ? project.chordSpans.map { (start: $0.start, name: $0.chord.name(in: project.key)) } : []
    }

    public func scene(at time: Double) -> Scene {
        var scene = Scene()
        func alpha(_ from: Double, _ to: Double) -> Double {
            // In steps, so that not every frame has to be drawn.
            (min(1, max(0, min(from <= 0 ? 1 : (time - from) / Self.fade, (to - time) / Self.fade))) * 8).rounded() / 8
        }
        if time < titleEnd { scene.titleAlpha = alpha(0, titleEnd) }
        if let index = pages.firstIndex(where: { time >= $0.from && time < $0.to }) {
            let page = pages[index]
            scene.page = index
            scene.alpha = alpha(page.from, page.to)
            // To a sixtieth of a word, which is less than a pixel or two.
            scene.sung = page.lines.map { $0.map { (60 * $0.sung(at: time)).rounded() / 60 } }
            if page.counts, time < page.start { scene.dots = min(3, Int((page.start - time).rounded(.up))) }
        }
        if let index = chords.lastIndex(where: { $0.start <= time + 0.02 }) {
            scene.chord = chords[index].name
            scene.next = index + 1 < chords.count ? chords[index + 1].name : nil
        } else {
            scene.next = chords.first?.name
        }
        return scene
    }

    /// The first moment at which there is something to see of the words.
    public var example: Double { pages.first.map { page in page.lines[0].count > 1 ? page.lines[0][page.lines[0].count / 2].end : page.start + 0.5 } ?? 1 }

    /// In a song whose singing has a track of its own, this is the music for
    /// others to sing to.
    public static func withoutVoice(_ project: Project) -> Project? {
        var song = project
        var found = false
        for index in song.tracks.indices where !song.tracks[index].mute && MixBalance.namedRole(of: song.tracks[index]) == .vocals && !song.tracks[index].clips.isEmpty {
            (song.tracks[index].mute, found) = (true, true)
        }
        return found && song.tracks.contains { !$0.mute && !$0.clips.isEmpty } ? song : nil
    }
}
