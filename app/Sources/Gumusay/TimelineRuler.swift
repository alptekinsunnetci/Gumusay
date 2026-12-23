// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The loop, and bars or minutes. A click puts the playhead there.
struct Ruler: View {
    @EnvironmentObject private var session: Session
    let width: Double

    var body: some View {
        let scale = session.pointsPerSecond
        let step = session.rulerStep
        VStack(spacing: 0) {
            LoopStrip(width: width)
            // One view per mark: a single drawing as wide as a long project
            // would be larger than the graphics hardware allows.
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(0..<max(1, Int((width / (step * scale)).rounded(.up))), id: \.self) { index in
                    let time = Double(index) * step
                    Text(session.showsBars ? session.project.tempo.rulerText(time) : Timecode.rulerText(time, step: step))
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.leading, 4)
                        .frame(width: step * scale, height: Theme.rulerHeight - Theme.loopHeight, alignment: .leading)
                        .overlay(alignment: .leading) { Theme.line.frame(width: 1) }
                }
            }
            .frame(width: width, height: Theme.rulerHeight - Theme.loopHeight, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { session.seekSnapping(to: $0.location.x / scale) })
        }
        .background(Theme.panel)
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
                (loop.on ? Theme.loop : .white.opacity(0.2))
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
    }
}

/// The lines of the grid behind the clips, and the part that is repeated.
struct GridLines: View {
    @EnvironmentObject private var session: Session
    let width: Double
    private static let tile = 800.0

    var body: some View {
        let scale = session.pointsPerSecond
        let strong = session.showsBars ? max(session.project.tempo.bar, session.rulerStep) : session.rulerStep
        ZStack(alignment: .topLeading) {
            if let loop = session.project.loop, loop.on {
                Theme.loop.opacity(0.07).frame(width: (loop.end - loop.start) * scale).offset(x: loop.start * scale)
            }
            LazyHStack(spacing: 0) {
                ForEach(0..<Int((width / Self.tile).rounded(.up)), id: \.self) { index in
                    let from = Double(index) * Self.tile
                    Canvas { context, size in
                        for (step, opacity) in [(session.gridStep ?? strong, 0.045), (strong, 0.07)] {
                            var lines = Path()
                            for line in Int((from / (step * scale)).rounded(.up))...max(0, Int((from + size.width) / (step * scale)) + 1) {
                                lines.addRect(CGRect(x: Double(line) * step * scale - from, y: 0, width: 1, height: size.height))
                            }
                            context.fill(lines, with: .color(.white.opacity(opacity)))
                        }
                    }
                    .frame(width: min(Self.tile, width - from))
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

    /// Where to scroll to when the playhead leaves the window. It is not
    /// followed by somebody who has scrolled away from it.
    func follow(from old: Double, to new: Double) -> Double? {
        guard visible.contains(old), !visible.contains(new) else { return nil }
        return max(0, new - 40)
    }

    /// Keeps the playhead where it is on the screen when the scale changes,
    /// or the middle of the window if it is not seen.
    func zoom(by factor: Double, playhead: Double) -> Double {
        let middle = (visible.lowerBound + visible.upperBound) / 2
        let fixed = visible.contains(playhead) ? playhead : middle
        return max(0, fixed * factor - (fixed - visible.lowerBound))
    }
}

/// Scrolls with the playhead while something plays.
struct PlayheadFollower: View {
    @ObservedObject var playback: Session.Playback
    let pointsPerSecond: Double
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
                scroll.scrollTo(x: viewport.zoom(by: new / old, playhead: playback.position * old))
            }
    }
}
