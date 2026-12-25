// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The automation of one setting, over the clips of a track. A click adds a
/// point, a double click on it or one with ⌥ removes it.
struct AutomationLane: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track
    let width: Double
    /// The point under the mouse, and how it looks until the mouse is
    /// released.
    @State private var held: (index: Int, isNew: Bool, from: Automation.Point)?
    @State private var dragged: Automation?
    private static let margin = 8.0

    var body: some View {
        let scale = session.pointsPerSecond
        let target = session.automationTarget(of: track)
        let automation = dragged ?? session.running(target, on: track.id) ?? track.automation(of: target) ?? Automation(target: target)
        let byHand = Self.valueByHand(target, of: track)
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.45)
            Tiles(width: width) { context, size, from in
                func y(_ value: Double) -> Double { Self.margin + (1 - value) * (size.height - 2 * Self.margin) }
                func y(at x: Double) -> Double { y(automation.value(at: (from + x) / scale) ?? byHand) }
                let seen = automation.points.filter { (-10...size.width + 10).contains($0.time * scale - from) }
                    .map { (point: $0, place: CGPoint(x: $0.time * scale - from, y: y($0.value))) }
                var line = Path()
                line.move(to: CGPoint(x: -10, y: y(at: -10)))
                for point in seen { line.addLine(to: point.place) }
                line.addLine(to: CGPoint(x: size.width + 10, y: y(at: size.width + 10)))
                context.stroke(line, with: .color(Theme.loop), style: StrokeStyle(lineWidth: 1.5, dash: automation.points.isEmpty ? [5, 4] : []))
                for (_, place) in seen {
                    context.fill(Path(ellipseIn: CGRect(x: place.x - 4, y: place.y - 4, width: 8, height: 8)), with: .color(Theme.loop))
                }
                if let held, automation.points.indices.contains(held.index) {
                    let point = automation.points[held.index]
                    let place = CGPoint(x: point.time * scale - from + 8, y: min(max(12, y(point.value) - 12), size.height - 8))
                    context.draw(Text(automation.text(point.value)).font(.caption.monospacedDigit()).foregroundStyle(.white), at: place, anchor: .leading)
                }
            }
        }
        .frame(width: width, height: session.trackHeight.points - 1)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag($0, automation, scale: scale) }
                .onEnded { value in
                    let click = abs(value.translation.width) + abs(value.translation.height) < 3
                    let event = NSApp.currentEvent
                    if let held, !held.isNew, click, event?.clickCount == 2 || event?.modifierFlags.contains(.option) == true {
                        dragged?.remove(held.index)
                    }
                    if let dragged { session.setAutomation(dragged, of: track.id) }
                    (held, dragged) = (nil, nil)
                }
        )
        .accessibilityLabel(L("Otomasyon: %@", track.name))
    }

    private func drag(_ value: DragGesture.Value, _ automation: Automation, scale: Double) {
        let height = session.trackHeight.points - 1 - 2 * Self.margin
        func point(_ place: CGPoint) -> Automation.Point {
            Automation.Point(time: place.x / scale, value: 1 - (place.y - Self.margin) / height)
        }
        if held == nil {
            var new = automation
            var start = point(value.startLocation)
            if let index = automation.point(near: start.time, start.value, pointsPerSecond: scale, height: height) {
                held = (index, false, automation.points[index])
            } else {
                start.time = session.snapped(start.time)
                held = (new.add(start), true, start)
            }
            dragged = new
        }
        guard let held, abs(value.translation.width) + abs(value.translation.height) >= 3 else { return }
        dragged?.move(held.index, to: Automation.Point(
            time: session.snapped(held.from.time + value.translation.width / scale), value: held.from.value - value.translation.height / height))
    }

    /// Where the line is as long as there are no points.
    private static func valueByHand(_ target: Automation.Target, of track: Project.Track) -> Double {
        switch target {
        case .volume: Automation.value(ofLevel: track.volume)
        case .pan: Automation.value(ofPan: track.pan)
        case .effect: 0.5
        }
    }
}

/// Chooses what the lane of a track shows.
struct AutomationMenu: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track

    var body: some View {
        let shown = session.automationTarget(of: track)
        HStack(spacing: 4) {
            Menu(name(of: shown)) {
                button(.volume)
                button(.pan)
                ForEach(track.chain) { effect in
                    Menu(effect.name) {
                        ForEach(session.engine.parameters(of: effect.id), id: \.self) { parameter in
                            button(.effect(effect.id, parameter: parameter.id), parameter.name)
                        }
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .foregroundStyle(Theme.loop)
            Spacer(minLength: 4)
            Button { session.setAutomation(Automation(target: shown), of: track.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .disabled(track.automation(of: shown) == nil)
                .named(L("Bu otomasyonu sil"))
        }
        .controlSize(.mini)
    }

    private func button(_ target: Automation.Target, _ title: String? = nil) -> some View {
        Button { session.show(target, of: track.id) } label: {
            // A dot for what has points already.
            Text((title ?? name(of: target)) + (track.automation(of: target) == nil ? "" : "  •"))
        }
    }

    private func name(of target: Automation.Target) -> String {
        switch target {
        case .volume: return L("Ses düzeyi")
        case .pan: return L("Sol / sağ")
        case .effect(let id, let parameter):
            let name = session.engine.parameters(of: id).first { $0.id == parameter }?.name ?? parameter
            return "\(track.chain.first { $0.id == id }?.name ?? "") · \(name)"
        }
    }
}

/// Shows a control with the value that automation gives it at the playhead,
/// or with the one set by hand. It cannot be moved while it is automated,
/// unless it writes new automation.
struct Automated<Content: View>: View {
    @EnvironmentObject private var session: Session
    let automation: Automation?
    let playback: Session.Playback
    /// Gets a value from 0 to 1, or nil.
    @ViewBuilder let content: (Double?) -> Content

    var body: some View {
        // While something is written the automation comes and goes, and the
        // control under the mouse must stay the same.
        if automation != nil || session.writesAutomation {
            Following(automation: automation, writes: session.writesAutomation, playback: playback, content: content)
        } else {
            content(nil)
        }
    }

    private struct Following: View {
        let automation: Automation?
        let writes: Bool
        @ObservedObject var playback: Session.Playback
        let content: (Double?) -> Content

        var body: some View {
            let isFree = automation == nil || (writes && playback.isPlaying)
            content(automation?.value(at: playback.position))
                .disabled(!isFree)
                .help(isFree ? "" : L("Otomasyonu izliyor"))
        }
    }
}
