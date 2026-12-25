// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Draws something as wide as the project in pieces: a single drawing would be
/// larger than the graphics hardware allows. All pieces have the same width,
/// because a lazy stack puts pieces it has not made yet where they would be
/// if they were like the others.
struct Tiles: View {
    let width: Double
    /// Draws the piece that begins at the given distance.
    let draw: (GraphicsContext, CGSize, Double) -> Void
    private static let tile = 800.0

    var body: some View {
        LazyHStack(spacing: 0) {
            ForEach(0..<max(1, Int((width / Self.tile).rounded(.up))), id: \.self) { index in
                Canvas { context, size in draw(context, size, Double(index) * Self.tile) }.frame(width: Self.tile)
            }
        }
        .frame(width: width, alignment: .leading)
        .clipped()
    }
}

extension Tempo {
    /// "♩ = 90  3/4".
    var text: String { "♩ = \(bpm.formatted(.number.precision(.fractionLength(0...2))))  \(beats)/\(unit)" }
}

/// The sections, the chords, the words, the film, the loop, and bars or minutes. A click puts the playhead there.
struct Ruler: View {
    @EnvironmentObject private var session: Session
    let width: Double

    var body: some View {
        let scale = session.pointsPerSecond
        VStack(spacing: 0) {
            if !session.project.sections.isEmpty { SectionStrip(width: width) }
            if !session.project.chords.isEmpty { ChordStrip(width: width) }
            if !session.project.lyrics.isEmpty { LyricStrip(width: width) }
            if session.project.video != nil { FilmStrip(width: width) }
            LoopStrip(width: width).overlay(alignment: .topLeading) { RemarkMarks() }
            Tiles(width: width) { context, size, from in
                // The text of a mark can reach into the next tile.
                for mark in marks(from: (from - 104) / scale, to: (from + size.width) / scale) {
                    let x = mark.time * scale - from
                    context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(mark.isChange ? Theme.loop.opacity(0.6) : Theme.line))
                    guard let text = mark.text else { continue }
                    let shown = context.resolve(Text(text).font(.caption2).foregroundStyle(.secondary))
                    context.draw(shown, at: CGPoint(x: x + 4, y: size.height / 2), anchor: .leading)
                    if let tempo = mark.tempo {
                        context.draw(Text(verbatim: tempo.text).font(.caption2).foregroundStyle(Theme.loop),
                                     at: CGPoint(x: x + 9 + shown.measure(in: size).width, y: size.height / 2), anchor: .leading)
                    }
                }
            }
            .frame(height: Theme.rulerHeight - Theme.loopHeight)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { session.seekSnapping(to: $0.location.x / scale) })
        }
        .background(Theme.panel)
    }

    private func marks(from: Double, to: Double) -> [TempoMap.Mark] {
        let scale = session.pointsPerSecond
        if session.showsBars { return session.project.tempoMap.marks(from: from, to: to, pointsPerSecond: scale) }
        let step = Timecode.rulerStep(pointsPerSecond: scale)
        return TempoMap(Tempo()).lines(from: from, to: to) { _ in step }.map {
            TempoMap.Mark(time: $0, isChange: false, text: Timecode.rulerText($0, step: step))
        }
    }
}

/// The part that is repeated: drag to choose it, click to turn it on and off.
private struct LoopStrip: View {
    @EnvironmentObject private var session: Session
    let width: Double
    @State private var part: Loop.Part?
    @State private var dragged: Loop?

    var body: some View {
        let scale = session.pointsPerSecond
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.25)
            if let loop = dragged ?? session.project.loop {
                (session.recordsInside ? .red.opacity(0.85) : loop.on ? Theme.loop : .white.opacity(0.2))
                    .frame(width: (loop.end - loop.start) * scale, height: Theme.loopHeight - 4)
                    .offset(x: loop.start * scale, y: 2)
            }
        }
        .frame(width: width, height: Theme.loopHeight, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let (from, to) = (value.startLocation.x / scale, value.location.x / scale)
                    let held = part ?? session.project.loop?.part(at: from, reach: 5 / scale) ?? .new
                    part = held
                    if dragged != nil || abs(value.translation.width) >= 3 {
                        dragged = Loop.dragged(session.project.loop, held, from: from, to: to, line: session.loopLine)
                    }
                }
                .onEnded { value in
                    if let dragged {
                        session.setLoop(dragged)
                    } else if part != .new, abs(value.translation.width) < 3 {
                        session.toggleLoop()
                    }
                    (part, dragged) = (nil, nil)
                }
        )
        .help(L("Döngü: seçmek için sürükleyin, açıp kapatmak için tıklayın"))
        .accessibilityElement()
        .accessibilityLabel(L("Döngü"))
        .accessibilityValue(session.project.loop.map { "\($0.on ? L("Açık") : L("Kapalı")), \(Timecode.text($0.start)) – \(Timecode.text($0.end))" } ?? L("Yok"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { session.toggleLoop() }
    }
}

/// The lines of the grid behind the clips, and the part that is repeated.
struct GridLines: View {
    @EnvironmentObject private var session: Session
    let width: Double

    var body: some View {
        let scale = session.pointsPerSecond
        let map = session.rulerMap, song = session.project.tempoMap
        ZStack(alignment: .topLeading) {
            if let loop = session.project.loop, loop.on {
                Theme.loop.opacity(0.07).frame(width: (loop.end - loop.start) * scale).offset(x: loop.start * scale)
            }
            Tiles(width: width) { context, size, from in
                let range = (from: (from - 1) / scale, to: (from + size.width) / scale)
                let strong = map.lines(from: range.from, to: range.to) { session.showsBars ? max($0.bar, session.rulerStep($0)) : session.rulerStep($0) }
                let weak = session.grid == .off ? strong : song.lines(from: range.from, to: range.to) {
                    session.grid.step($0, pointsPerSecond: scale) ?? $0.bar
                }
                for (times, opacity) in [(weak, 0.045), (strong, 0.07)] {
                    var lines = Path()
                    for time in times { lines.addRect(CGRect(x: time * scale - from, y: 0, width: 1, height: size.height)) }
                    context.fill(lines, with: .color(.white.opacity(opacity)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct Playhead: View {
    @ObservedObject var playback: Session.Playback
    let pointsPerSecond: Double

    var body: some View {
        Rectangle().fill(.white).frame(width: 1.5)
            .offset(x: playback.position * pointsPerSecond)
            .allowsHitTesting(false)
    }
}

/// Which part of the timeline is seen. Not published: nothing is drawn anew
/// when it is scrolled.
@MainActor
final class Viewport {
    var visible = 0.0...0.0
    /// From above the ruler down.
    var visibleRows = 0.0...0.0

    /// Where to scroll to so that `part` is seen, or its beginning if it is too
    /// long; nil if it is.
    static func scroll(toSee part: ClosedRange<Double>, in visible: ClosedRange<Double>, margin: Double) -> Double? {
        let size = visible.upperBound - visible.lowerBound
        if part.lowerBound < visible.lowerBound || part.upperBound - part.lowerBound + 2 * margin > size {
            return visible.contains(part.lowerBound) && visible.contains(min(part.upperBound, part.lowerBound + margin)) ? nil : max(0, part.lowerBound - margin)
        }
        return part.upperBound > visible.upperBound ? max(0, part.upperBound + margin - size) : nil
    }

    /// Where to scroll to when the playhead leaves the window. It is not
    /// followed by somebody who has scrolled away from it.
    func follow(from old: Double, to new: Double) -> Double? {
        guard visible.contains(old), !visible.contains(new) else { return nil }
        return max(0, new - 40)
    }

    /// Keeps the playhead where it is on the screen when the scale changes,
    /// or the middle of the window if it is not seen.
    /// `content` is how wide everything is then. The next change of the scale
    /// can come before the window has scrolled, so it goes by the result.
    func zoom(by factor: Double, playhead: Double, content: Double) -> Double {
        let width = visible.upperBound - visible.lowerBound
        let middle = (visible.lowerBound + visible.upperBound) / 2
        let fixed = visible.contains(playhead) ? playhead : middle
        let start = max(0, min(fixed * factor - (fixed - visible.lowerBound), content - width))
        visible = start...start + width
        return start
    }
}

/// Scrolls with the playhead while something plays.
struct PlayheadFollower: View {
    @ObservedObject var playback: Session.Playback
    let pointsPerSecond, content: Double
    let viewport: Viewport
    @Binding var scroll: ScrollPosition

    var body: some View {
        Color.clear
            .onChange(of: playback.position) { old, new in
                if playback.isPlaying, let x = viewport.follow(from: old * pointsPerSecond, to: new * pointsPerSecond) {
                    scroll.scrollTo(x: x)
                }
            }
            .onChange(of: pointsPerSecond) { old, new in
                scroll.scrollTo(x: viewport.zoom(by: new / old, playhead: playback.position * old, content: content))
            }
    }
}
