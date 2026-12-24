// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// One way to play all notes of a track, for those who say it in words
/// instead of moving the sliders of `NoteShape`.
public enum NoteFeel: String, CaseIterable, Sendable {
    case onGrid = "on_grid", human, swing, softer, harder, smooth, short, strummed

    public var name: String {
        switch self {
        case .onGrid: L("ızgarada")
        case .human: L("insan çalmış gibi")
        case .swing: L("swing ile")
        case .softer: L("daha yumuşak")
        case .harder: L("daha sert")
        case .smooth: L("bağlı")
        case .short: L("kısa kısa")
        case .strummed: L("tıngırdatarak")
        }
    }

    /// These are nothing for a drum.
    var needsPitch: Bool { [.smooth, .short, .strummed].contains(self) }

    static let swung = 0.62

    /// `grid` gives the lines of the clip for steps and a swing.
    func applied(to notes: [Note], grid: (BeatGrid.Step, Double) -> BeatGrid, quarter: (Double) -> Double) -> [Note] {
        var shape = NoteShape(), step = BeatGrid.likelyStep(of: notes)
        if self == .swing {
            // Eighths swing where there are no sixteenths.
            let eighths = notes.count { abs($0.start * 2 - ($0.start * 2).rounded()) < 0.05 }
            if step == .sixteenth, Double(eighths) >= 0.95 * Double(notes.count) { step = .eighth }
            return grid(step, Self.swung).swung(notes)
        }
        let straight = grid(step, 0.5), own = grid(step, BeatGrid.swing(of: notes, on: straight) ?? 0.5)
        switch self {
        case .onGrid: shape.tightness = 1
        case .human: (shape.looseness, shape.liveliness) = (12, 12)
        case .swing: break
        case .softer: shape.loudness = -20
        case .harder: shape.loudness = 20
        case .smooth: shape.legato = true
        case .short: shape.length = 0.5
        case .strummed: shape.strum = 20
        }
        return shape.applied(to: notes, Set(notes.map(\.id)), grid: own, quarter: quarter)
    }
}

extension Project {
    /// The tracks among these that have notes for it.
    public func tracks(_ ids: [UUID], thatCanPlay feel: NoteFeel) -> [UUID] {
        tracks.filter { track in ids.contains(track.id) && track.clips.contains { !$0.notes.isEmpty } && !(feel.needsPitch && track.isDrums) }.map(\.id)
    }

    public mutating func play(_ ids: [UUID], _ feel: NoteFeel) {
        let map = tempoMap, wanted = tracks(ids, thatCanPlay: feel)
        for track in tracks where wanted.contains(track.id) {
            for clip in track.clips where !clip.notes.isEmpty {
                let origin = origin(of: clip)
                setNotes(feel.applied(to: clip.notes, grid: { beatGrid(for: clip, step: $0, swing: $1) }) { map.part(atQuarter: origin + $0).tempo.quarter }, of: clip.id)
            }
        }
    }
}
