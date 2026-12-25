// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// How the beats of a bar belong together: 9/8 as 2 + 2 + 2 + 3. The metronome
/// stresses where each group begins.
public struct BarGroups: Codable, Equatable, Sendable {
    /// The signature is their sum / `unit`.
    public let groups: [Int]
    public let unit: Int
    public var beats: Int { groups.reduce(0, +) }

    public init(_ groups: [Int], unit: Int) { (self.groups, self.unit) = (groups, unit) }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try values.decode([Int].self, forKey: .groups), unit: try values.decode(Int.self, forKey: .unit))
    }

    var isValid: Bool { groups.count > 1 && groups.allSatisfy { (1...16).contains($0) } && beats <= 32 && Tempo.units.contains(unit) }
    func fits(_ tempo: Tempo) -> Bool { beats == tempo.beats && unit == tempo.unit }

    /// "2 + 2 + 2 + 3".
    public static func text(_ groups: [Int]) -> String { groups.map(String.init).joined(separator: " + ") }

    /// A bit for each beat that begins a group, the first beat being bit 0.
    public var starts: UInt32 {
        var beat = 0, bits: UInt32 = 0
        for group in groups where beat < 31 {
            bits |= 1 << UInt32(beat)
            beat += group
        }
        return bits
    }

    /// The ways to count a bar in twos and threes, those with the longer
    /// groups at the end first; none for a bar that is counted beat by beat.
    public static func ways(_ tempo: Tempo) -> [[Int]] {
        guard (tempo.unit >= 8 || ![2, 3, 4, 6].contains(tempo.beats)), (5...16).contains(tempo.beats) else { return [] }
        func ways(_ left: Int) -> [[Int]] {
            if left == 0 { return [[]] }
            return [2, 3].filter { $0 <= left }.flatMap { group in ways(left - group).map { [group] + $0 } }
        }
        return ways(tempo.beats).sorted { $0.count == $1.count ? false : $0.count < $1.count }
    }
}

extension Rhythm {
    /// The usuls and others whose bars are not counted beat by beat.
    public var groups: BarGroups? {
        let groups: [Int]? = switch id {
        case "six-eight", "yuruk-semai": [3, 3]
        case "turk-aksagi": [2, 3]
        case "devr-i-hindi": [3, 2, 2]
        case "aksak": [2, 2, 2, 3]
        case "aksak-semai": [3, 2, 2, 3]
        default: nil
        }
        return groups.map { BarGroups($0, unit: unit) }
    }
}

extension Project {
    /// nil if its beats are counted one by one.
    public func groups(of tempo: Tempo) -> BarGroups? { barGroups.first { $0.fits(tempo) } }

    /// For all bars with that signature.
    public mutating func setGroups(_ groups: [Int]?, of tempo: Tempo) {
        barGroups.removeAll { $0.fits(tempo) }
        guard let groups else { return }
        let new = BarGroups(groups, unit: tempo.unit)
        if new.isValid, new.fits(tempo) { barGroups.append(new) }
    }

    /// Those of a rhythm, unless somebody has said how to count already.
    mutating func countLike(_ rhythm: Rhythm) {
        let tempo = Tempo(beats: rhythm.beats, unit: rhythm.unit)
        if groups(of: tempo) == nil { setGroups(rhythm.groups?.groups, of: tempo) }
    }
}

/// A loop that gets faster while somebody practises it.
public struct LoopTrainer: Equatable, Sendable {
    /// 1 is as fast as the song is.
    public var first = 0.7
    public var goal = 1.0
    /// How much faster it gets, and after how many rounds.
    public var step = 0.05
    public var rounds = 2

    public init(first: Double = 0.7, goal: Double = 1, step: Double = 0.05, rounds: Int = 2) {
        (self.first, self.goal, self.step, self.rounds) = (first, goal, step, rounds)
    }

    /// How fast it is after so many rounds.
    public func speed(after played: Int) -> Double {
        let speed = first + step * Double(max(0, played) / max(1, rounds))
        // 0.7 + 3 · 0.05 is not 0.85 to the last digit, and the files are made for each speed.
        return min(goal, (speed * 1000).rounded() / 1000)
    }

    /// All of them, in order.
    public var speeds: [Double] {
        guard step > 0, first < goal else { return [goal] }
        var speeds: [Double] = []
        for played in stride(from: 0, through: 100 * max(1, rounds), by: max(1, rounds)) {
            speeds.append(speed(after: played))
            if speeds.last == goal { break }
        }
        return speeds
    }
}
