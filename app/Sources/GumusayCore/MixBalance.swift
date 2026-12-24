// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// What a track sounds like without its fader.
public struct TrackSound: Equatable, Sendable {
    /// In LUFS.
    public var loudness: Double
    /// How much of its power is below 150 Hz, and how much is different on
    /// both sides; from 0 to 1.
    public var lows, width: Double

    public init(loudness: Double, lows: Double = 0, width: Double = 0) { (self.loudness, self.lows, self.width) = (loudness, lows, width) }

    public var isSilent: Bool { loudness <= LoudnessMeter.silence }

    /// Hears sound with two channels in turn, in blocks.
    public struct Listener {
        private var meter: LoudnessMeter
        private var cuts: (Biquad, Biquad)
        private var all = 0.0, highs = 0.0, sides = 0.0

        public init(rate: Double) {
            meter = LoudnessMeter(rate: rate)
            let cut = Biquad.lowCut(frequency: 150, rate: rate)
            cuts = (cut, cut)
        }

        public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
            meter.add(samples)
            var index = 0
            while index + 1 < samples.count {
                let left = Double(samples[index]), right = Double(samples[index + 1])
                index += 2
                let a = cuts.0.next(left), b = cuts.1.next(right)
                all += left * left + right * right
                highs += a * a + b * b
                sides += (left - right) * (left - right) / 2
            }
        }

        public var sound: TrackSound {
            all > 0 ? TrackSound(loudness: meter.integrated, lows: max(0, 1 - highs / all), width: min(1, sides / all)) : TrackSound(loudness: LoudnessMeter.silence)
        }
    }
}

/// A mix to begin with: how loud every track is beside the others, by what it
/// plays, and where it is between left and right.
public struct MixBalance: Sendable {
    public enum Role: String, CaseIterable, Identifiable, Sendable {
        case vocals, backing, drums, bass, other
        /// It stays as it is.
        case none

        public var id: String { rawValue }

        public var name: String {
            switch self {
            case .vocals: L("Vokal")
            case .backing: L("Geri vokal")
            case .drums: L("Davul")
            case .bass: L("Bas")
            case .other: L("Eşlik")
            case .none: L("Olduğu gibi kalsın")
            }
        }

        /// In dB beside the lead vocals. All tracks of a role together, so that
        /// five guitars are not five times as loud as one.
        var level: Double {
            switch self {
            case .vocals: 0
            case .drums: -1
            case .bass: -3
            case .other: -3
            case .backing: -7
            case .none: 0
            }
        }
    }

    public struct Heard: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let name: String
        public let sound: TrackSound
        public var role: Role
        /// In dB, and from -1 to 1.
        public let volume, pan: Double
        /// These are drawn as curves and stay.
        public let volumeMoves, panMoves: Bool

        public init(_ track: Project.Track, sound: TrackSound) {
            (id, name, self.sound, volume, pan) = (track.id, track.name, sound, track.volume, track.pan)
            volumeMoves = track.automation(of: .volume) != nil
            panMoves = track.automation(of: .pan) != nil
            role = volumeMoves || sound.isSilent ? .none : MixBalance.role(of: track, sound: sound)
        }

        /// Whether it can be given another role.
        public var isFixed: Bool { volumeMoves || sound.isSilent }
    }

    public struct Place: Equatable, Sendable {
        public var volume, pan: Double
    }

    /// In LUFS, before the master: loud enough, with room for the peaks.
    public static let loudness = -18.0

    /// What a track plays: by its instrument, or its name, or else by its
    /// sound.
    public static func role(of track: Project.Track, sound: TrackSound) -> Role {
        namedRole(of: track) ?? (sound.lows > 0.7 ? .bass : .other)
    }

    /// In small letters and without accents.
    static func words(in name: String) -> [String] {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "ı", with: "i").split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// The same without its sound; nil if nothing says it.
    static func namedRole(of track: Project.Track) -> Role? {
        if let instrument = track.instrument {
            if instrument.isDrums || instrument.sample?.pads != nil { return .drums }
            if instrument.plugin.hasPrefix("Gumusay:"), instrument.plugin.hasSuffix("bass") { return .bass }
        }
        let words = words(in: track.name)
        func has(_ beginnings: String...) -> Bool { words.contains { word in beginnings.contains { word.hasPrefix($0) } } }
        func isOne(of whole: String...) -> Bool { words.contains(where: whole.contains) }
        if has("backing", "koro", "choir", "harmon") || isOne(of: "bgv", "bv", "bvs") || has("geri") && has("vokal") { return .backing }
        if has("vocal", "vokal", "voice", "solist", "konusma", "sunucu", "anlatici", "speaker", "narrat") || isOne(of: "vox", "san", "ses", "konuk", "host", "guest", "speech") { return .vocals }
        if has("drum", "davul", "perc", "perk", "snare", "trampet", "hihat", "cymbal", "zil", "vurus", "clap", "darbuka", "bendir", "cajon", "kajon", "conga", "bongo", "shaker", "kudum") || isOne(of: "kick", "beat", "hat", "hats", "tom", "toms", "loop", "tef") { return .drums }
        if has("bass") || isOne(of: "bas", "808", "sub") { return .bass }
        return nil
    }

    public var tracks: [Heard]
    public var spreads = true

    public init(_ tracks: [Heard]) { self.tracks = tracks }

    /// Where the tracks go; without those that stay.
    public var places: [UUID: Place] {
        let heard = tracks.filter { $0.role != .none && !$0.isFixed }
        guard !heard.isEmpty else { return [:] }
        func power(_ db: Double) -> Double { pow(10, db / 10) }
        func db(_ power: Double) -> Double { 10 * log10(power) }

        // How loud each one is to be, beside the others.
        var wanted: [UUID: Double] = [:]
        for role in Role.allCases {
            let group = heard.filter { $0.role == role }
            if role == .drums || role == .backing {
                // A kit keeps the balance that it has.
                let now = db(group.reduce(0) { $0 + power($1.sound.loudness + $1.volume) })
                for track in group { wanted[track.id] = role.level + track.sound.loudness + track.volume - now }
            } else {
                for track in group { wanted[track.id] = role.level - db(Double(group.count)) }
            }
        }
        let all = db(wanted.values.reduce(0) { $0 + power($1) })
        var faders = Dictionary(uniqueKeysWithValues: heard.map { ($0.id, wanted[$0.id]! - all + Self.loudness - $0.sound.loudness) })
        // If one would have to go over the end of its fader, all go lower.
        let over = max(0, (faders.values.max() ?? 0) - Project.loudest)
        for id in faders.keys { faders[id] = max(Project.silence + 1, ((faders[id]! - over) * 10).rounded() / 10) }

        let pans = self.pans(heard)
        return Dictionary(uniqueKeysWithValues: heard.map { ($0.id, Place(volume: faders[$0.id]!, pan: pans[$0.id] ?? $0.pan)) })
    }

    /// Two by two to the left and the right. What has a place already, is wide
    /// by itself or is low stays where it is.
    private func pans(_ heard: [Heard]) -> [UUID: Double] {
        guard spreads else { return [:] }
        var result: [UUID: Double] = [:]
        for (role, first) in [(Role.other, 0.3), (.backing, 0.5)] {
            var free = heard.filter { $0.role == role && !$0.panMoves && $0.pan == 0 && $0.sound.width < 0.05 && $0.sound.lows < 0.5 }
            if !free.count.isMultiple(of: 2) { free.removeFirst() }
            for (index, track) in free.enumerated() {
                let far = min(0.8, first + 0.25 * Double(index / 2))
                result[track.id] = index.isMultiple(of: 2) ? -far : far
            }
        }
        return result
    }
}

extension Project {
    /// Only one track with its effects, as loud as it comes to its fader.
    public func beforeFader(_ track: UUID) -> Project {
        var project = alone(track)
        project.update(track: track) { track in
            (track.volume, track.pan, track.sends) = (0, 0, [])
            track.set(Automation(target: .volume, points: []))
            track.set(Automation(target: .pan, points: []))
        }
        return project
    }

    public mutating func apply(_ balance: MixBalance) {
        for (id, place) in balance.places { update(track: id) { ($0.volume, $0.pan) = (place.volume, place.pan) } }
    }
}
