// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What the name of a file says about its sound: "Funk Drums 104bpm.wav",
/// "bass_loop_120_F#m.aif".
public struct SoundName: Equatable, Sendable {
    public var bpm: Double?
    public var key: Key?

    /// With the length of the sound in seconds, a number alone is a tempo if
    /// the sound then is some beats long, to the hair.
    public init(_ name: String, length: Double? = nil) {
        let words = Self.words(name)
        for (index, word) in words.enumerated() {
            let lower = word.lowercased(), next = index + 1 < words.count ? words[index + 1].lowercased() : ""
            if bpm == nil, let number = Self.number(lower.hasSuffix("bpm") ? String(lower.dropLast(3)) : next == "bpm" ? lower : "") { bpm = number }
            // The last one: the words before it are the title.
            key = Self.key(word, next) ?? key
        }
        if bpm == nil, let length, length > 0.5 {
            bpm = words.lazy.compactMap(Self.number).first { bpm in
                let beats = length * bpm / 60
                return beats > 3.5 && abs(beats - (beats / 4).rounded() * 4) < 0.02
            }
        }
    }

    private static func words(_ name: String) -> [String] {
        name.split { !($0.isLetter || $0.isNumber || "#♯♭.".contains($0)) }.map { $0.trimmingCharacters(in: ["."]) }.filter { !$0.isEmpty }
    }

    private static func number(_ text: String) -> Double? {
        guard text.first?.isNumber ?? false, let number = Double(text), (40...240).contains(number) else { return nil }
        return number
    }

    /// "Am", "F#min", "Eb major". A letter without its kind is too little:
    /// "Take A" is no key.
    private static func key(_ word: String, _ next: String) -> Key? {
        guard let letter = word.first, let note = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][letter] else { return nil }
        var kind = String(word.dropFirst()), sign = 0
        if let first = kind.first, "#♯b♭".contains(first) {
            sign = "#♯".contains(first) ? 1 : -1
            kind.removeFirst()
        }
        let isMinor: Bool
        switch kind.isEmpty ? next : kind == "m" ? "min" : kind == "M" ? "maj" : kind.lowercased() {
        case "min", "minor": isMinor = true
        case "maj", "major": isMinor = false
        default: return nil
        }
        return Key(note: (note + sign + 12) % 12, minor: isMinor)
    }
}

/// The sounds in the folders that somebody chose, by their names.
public struct SoundLibrary: Equatable, Sendable {
    public struct Item: Hashable, Identifiable, Sendable {
        public let url: URL
        /// Without the extension.
        public let name: String
        /// The folder in the library, "Loops/Drums"; empty for the topmost.
        public let folder: String
        public let isMidi: Bool
        public var id: URL { url }
    }

    /// Sorted by folder and name.
    public private(set) var items: [Item]
    /// Lower case and without accents, to be searched.
    private let texts: [String]
    /// There were more.
    public let isCut: Bool

    public static let empty = SoundLibrary([], isCut: false)
    public static let extensions: Set<String> = ["wav", "wave", "aif", "aiff", "aifc", "caf", "flac", "mp3", "m4a", "ogg", "mid", "midi"]
    public static let most = 50_000

    private init(_ items: [Item], isCut: Bool) {
        self.items = items.sorted {
            let order = $0.folder.localizedStandardCompare($1.folder)
            return order == .orderedSame ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : order == .orderedAscending
        }
        self.isCut = isCut
        texts = self.items.map { Self.plain("\($0.folder) \($0.name)") }
    }

    /// Looks into the folders and all that are in them. It takes a moment.
    public init(folders: [URL], most: Int = SoundLibrary.most, goesOn: () -> Bool = { true }) {
        var items: [Item] = [], known: Set<String> = [], isCut = false
        for folder in folders {
            let root = folder.standardizedFileURL.path, parent = folder.lastPathComponent
            // Neither hidden files nor what is inside of programs and projects.
            guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let file as URL in files {
                guard goesOn() else { break }
                guard Self.extensions.contains(file.pathExtension.lowercased()), known.insert(file.standardizedFileURL.path).inserted else { continue }
                guard items.count < most else {
                    isCut = true
                    break
                }
                let inside = file.deletingLastPathComponent().standardizedFileURL.path.dropFirst(root.count).trimmingCharacters(in: ["/"])
                items.append(Item(url: file, name: file.deletingPathExtension().lastPathComponent, folder: inside.isEmpty ? parent : "\(parent)/\(inside)",
                                  isMidi: file.pathExtension.lowercased().hasPrefix("mid")))
            }
        }
        self.init(items, isCut: isCut)
    }

    /// Those that have all the words, wherever they are in the name or in that
    /// of the folder.
    public func search(_ text: String) -> [Item] {
        let words = Self.plain(text).split(separator: " ")
        guard !words.isEmpty else { return items }
        return items.indices.filter { index in words.allSatisfy { texts[index].contains($0) } }.map { items[$0] }
    }

    private static func plain(_ text: String) -> String {
        // The dotless i of Turkish is an i for whoever looks for it.
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en")).replacingOccurrences(of: "ı", with: "i")
    }
}

/// What a sound does to suit the song.
public struct SoundFit: Equatable, Sendable {
    /// The tempo of the sound, to be followed by the one of the song.
    public var bpm: Double?
    public var semitones = 0

    public init(bpm: Double? = nil, semitones: Int = 0) { (self.bpm, self.semitones) = (bpm, semitones) }

    public init(_ name: SoundName, tempo: Bool, key: Key?) {
        self.init(bpm: tempo ? name.bpm : nil, semitones: key.flatMap { key in name.key?.semitones(to: key) } ?? 0)
    }
}

extension Project {
    /// Puts a file on a track from a time on, or on a new one if there is none
    /// or something else is there already or it plays notes. Returns the clip.
    @discardableResult
    public mutating func addClip(_ file: AudioFile, named name: String, on track: UUID?, at time: Double, fit: SoundFit = SoundFit()) -> UUID? {
        addFile(file)
        var clip = Clip(file: file.id, start: max(0, time), length: file.length)
        if let bpm = fit.bpm {
            clip.change(speed: speed(following: bpm, at: clip.start))
            clip.tempo = bpm
        }
        clip.pitch = Double(fit.semitones)
        let isFree = track.flatMap { id in tracks.firstIndex { $0.id == id && $0.instrument == nil } }.map { row in
            tracks[row].clips.allSatisfy { $0.end <= clip.start + 0.001 || $0.start >= clip.end - 0.001 } ? row : nil
        } ?? nil
        if let isFree {
            tracks[isFree].clips.append(clip)
            tracks[isFree].clips.sort { $0.start < $1.start }
        } else {
            let new = Track(name: name, clips: [clip])
            if let row = track.flatMap({ id in tracks.firstIndex { $0.id == id } }) { insert([new], below: row) } else { tracks.append(new) }
        }
        return clip.id
    }
}
