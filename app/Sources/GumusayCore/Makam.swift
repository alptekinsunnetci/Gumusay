// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The notes of a makam of Turkish music, in commas: an octave has 53.
public struct Makam: Identifiable, Hashable, Sendable {
    /// What a project keeps.
    public let id: String
    public let name: String
    /// Above its last note, the karar, which is 0. Also those that change on
    /// the way down or up.
    public let commas: [Int]
    /// The karar as it is written: 7 for rast, 9 for dügâh, 11 for segâh.
    public let written: Int
    /// The signs at the beginning of a staff, in commas: "B-1" is a B that is
    /// one comma lower.
    let signature: String

    public static let comma = 1200.0 / 53

    /// How far the karar is from a piano, in cents: segâh is the third of rast,
    /// 17 commas above it, which is a little less than four semitones.
    var lift: Double { written == 11 ? 17 * Self.comma - 400 : 0 }

    private init(_ id: String, _ name: String, _ written: Int, _ signature: String, _ commas: [Int]) {
        (self.id, self.name, self.written, self.signature, self.commas) = (id, name, written, signature, commas)
    }

    public static let all = [
        Makam("rast", "Rast", 7, "B-1 F+4", [0, 9, 17, 22, 26, 31, 40, 44, 48]),
        Makam("ussak", "Uşşak", 9, "B-1", [0, 7, 13, 22, 31, 35, 44]),
        Makam("huseyni", "Hüseyni", 9, "B-1 F+4", [0, 8, 13, 22, 31, 35, 39, 44]),
        Makam("hicaz", "Hicaz", 9, "B-4 F+4 C+4", [0, 5, 17, 22, 31, 35, 39, 44]),
        Makam("hicazkar", "Hicazkâr", 7, "B-1 E-4 A-4 F+4", [0, 5, 17, 22, 31, 36, 44, 48]),
        Makam("kurdi", "Kürdi", 9, "B-5", [0, 4, 13, 22, 31, 35, 44]),
        Makam("nihavent", "Nihavent", 7, "B-5 E-5", [0, 9, 13, 22, 31, 35, 44, 48]),
        Makam("segah", "Segâh", 11, "B-1 E-1 F+4", [0, 5, 14, 22, 27, 31, 36, 45, 49]),
        Makam("huzzam", "Hüzzam", 11, "B-1 E-4 F+4", [0, 5, 14, 19, 31, 36, 45, 49]),
        Makam("saba", "Saba", 9, "B-1 D-4", [0, 7, 13, 19, 27, 31, 35, 44]),
        Makam("karcigar", "Karcığar", 9, "B-1 E-4 F+4", [0, 7, 13, 22, 28, 38, 44]),
        Makam("nikriz", "Nikriz", 7, "B-4 F+4 C+4", [0, 9, 14, 22, 26, 31, 40, 44]),
        Makam("mahur", "Mahur", 7, "F+5", [0, 9, 18, 22, 31, 40, 49]),
    ]
}

/// How far the notes of a project are from those of a piano.
public struct Intonation: Hashable, Codable, Sendable {
    /// nil if a later version has it.
    public var makam: Makam? { Makam.all.first { $0.id == id } }
    private let id: String
    /// The last note, from 0 for C to 11 for B.
    public let tonic: Int
    /// In cents, beginning with C.
    public private(set) var cents: [Double]
    /// Those of the makam, beginning with C.
    public let notes: Set<Int>

    public static let most = 50.0

    public init(_ makam: Makam, tonic: Int) {
        id = makam.id
        self.tonic = (tonic % 12 + 12) % 12
        var cents = [Double](repeating: 0, count: 12), notes: Set<Int> = []
        for commas in makam.commas {
            let place = Double(commas) * Makam.comma + makam.lift, key = (place / 100).rounded(), note = (self.tonic + Int(key)) % 12
            cents[note] = (10 * (place - 100 * key)).rounded() / 10
            notes.insert(note)
        }
        (self.cents, self.notes) = (cents, notes)
    }

    init(_ old: Intonation, tonic: Int, cents: [Double], notes: Set<Int>) { (id, self.tonic, self.cents, self.notes) = (old.id, tonic, cents, notes) }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        tonic = ((try values.decode(Int.self, forKey: .tonic)) % 12 + 12) % 12
        cents = try values.decode([Double].self, forKey: .cents).map { min(max($0, -Self.most), Self.most) }
        notes = try values.decode(Set<Int>.self, forKey: .notes)
        guard cents.count == 12 else { throw DecodingError.dataCorruptedError(forKey: .cents, in: values, debugDescription: "12 notes") }
    }

    private enum CodingKeys: String, CodingKey { case id = "makam", tonic, cents, notes }

    /// Whether every note is where the theory has it.
    public var isPlain: Bool { makam.map { Intonation($0, tonic: tonic).cents == cents } ?? false }

    public mutating func set(_ value: Double, of note: Int) { cents[note] = min(max(value, -Self.most), Self.most) }

    private static func wrapped(_ key: Int) -> Int { (key % 12 + 12) % 12 }

    /// Where a key sounds, as a key with fractions.
    public func place(of key: Int) -> Double { Double(key) + cents[Self.wrapped(key)] / 100 }

    public func contains(_ key: Int) -> Bool { notes.contains(Self.wrapped(key)) }

    /// The scale from its karar up to the next one.
    public func scale(from octave: Int) -> [Int] {
        let first = octave * 12 + tonic
        return (first...first + 12).filter(contains)
    }

    /// The key that sounds nearest to a pitch, and how far above it that is, in
    /// cents.
    public func nearest(to pitch: Double, onlyMakam: Bool = false) -> (key: Int, cents: Double) {
        let near = Int(pitch.rounded())
        let key = (near - 3...near + 3).filter { !onlyMakam || contains($0) }.min { abs(place(of: $0) - pitch) < abs(place(of: $1) - pitch) } ?? near
        return (key, 100 * (pitch - place(of: key)))
    }
}
