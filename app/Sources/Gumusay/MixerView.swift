// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// All tracks side by side, then the buses and the master.
struct MixerView: View {
    @EnvironmentObject private var session: Session
    static let height = 330.0

    private var shownRows: [ShownRow] { ShownRow.all(session.rows, in: session.project) }

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(shownRows) { row in
                        switch row.content {
                        case .track(let index): ChannelStrip(strip: session.project.tracks[index], kind: .track, playback: session.playback)
                        case .folder(let id, let tracks): if let folder = session.project.folder(id) { FolderStrip(folder: folder, tracks: tracks) }
                        }
                    }
                    ForEach(session.project.buses) { ChannelStrip(strip: $0, kind: .bus, playback: session.playback) }
                    Button { session.addBus() } label: { Label(L("Bus ekle"), systemImage: "plus") }
                        .buttonStyle(.borderless)
                        .padding(.horizontal, 16)
                        .help(L("Birkaç kanalı aynı efektten geçirmek için"))
                }
            }
            Divider()
            ChannelStrip(strip: session.project.master, kind: .master, playback: session.playback)
        }
        .frame(height: Self.height)
        .background(Theme.panel)
    }
}

private struct ChannelStrip: View {
    enum Kind { case track, bus, master }

    @EnvironmentObject private var session: Session
    let strip: Project.Track
    let kind: Kind
    let playback: Session.Playback

    var body: some View {
        VStack(spacing: 6) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 3) {
                    InstrumentMenu(track: strip, isNarrow: true)
                    ForEach(strip.effects) { EffectButton(effect: $0, strip: strip).frame(maxWidth: .infinity, alignment: .leading) }
                    EffectMenu(strip: strip)
                    if kind == .track {
                        ForEach(session.project.buses) { bus in
                            SendBar(name: bus.name, level: strip.send(to: bus.id) ?? Project.silence) {
                                session.setSend($0, from: strip.id, to: bus.id)
                            } end: { session.endGesture() }
                        }
                    }
                }
                .controlSize(.mini)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .frame(height: 108)
            Automated(automation: strip.automation(of: .pan), playback: playback) { value in
                Slider(value: Binding(get: { value.map(Automation.pan) ?? strip.pan }, set: { session.setPan($0, of: strip.id) }), in: -1...1) {
                    if !$0 { session.endGesture() }
                }
                .controlSize(.mini)
                .named(L("Sol / sağ"))
                .accessibilityValue(PanText.text(value.map(Automation.pan) ?? strip.pan))
            }
            Automated(automation: strip.automation(of: .volume), playback: playback) { value in
                let level = value.map(Automation.level) ?? strip.volume
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Fader(level: level) { session.setVolume($0, of: strip.id) } end: { session.endGesture() }
                        StripMeter(playback: playback, id: strip.id)
                    }
                    Text(FaderScale.text(level)).font(.caption.monospacedDigit())
                }
            }
            HStack(spacing: 3) { 
                if kind == .master {
                    Button { MeterWindow.toggle(session: session) } label: { Label(L("Ölç"), systemImage: "waveform.badge.magnifyingglass") }
                        .controlSize(.mini)
                        .help(L("Ses yüksekliğini ve frekansları ölç"))
                } else {
                    StripSwitches(strip: strip, isBus: kind == .bus)
                }
            }
                .frame(height: 18)
            Text(kind == .master ? L("Ana çıkış") : strip.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .background(kind == .track ? Theme.clip(strip.shownColor) : kind == .bus ? Theme.loop.opacity(0.35) : .white.opacity(0.12), in: .rect(cornerRadius: 4))
                .onTapGesture(count: 2) { if kind != .master { session.renaming = strip.id } }
                .onTapGesture { if kind == .track { session.choose(track: strip.id) } }
        }
        .padding(8)
        .frame(width: 100)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind == .master ? L("Ana çıkış") : strip.name)
        .overlay(alignment: .trailing) { Theme.line.frame(width: 1) }
        .contextMenu {
            if kind != .master {
                Button(L("Adını değiştir…")) { session.renaming = strip.id }
                if kind == .track {
                    ColorMenu(track: strip)
                    Button(L("Kanalı çoğalt")) { session.duplicate(track: strip.id) }
                }
            }
            Button(L("MIDI düğmesine bağla…")) { KnobDesk.shared.ask(strip: strip.id) }
            if kind != .master {
                Button(kind == .bus ? L("Bus'ı sil") : L("Kanalı sil"), role: .destructive) { session.remove(track: strip.id) }
            }
        }
    }
}

/// The R, M and S of a track.
struct StripSwitches: View {
    @EnvironmentObject private var session: Session
    let strip: Project.Track
    var isBus = false

    var body: some View {
        if !isBus {
            SwitchButton(text: "R", on: session.armed.contains(strip.id), color: .red, help: L("Kayda hazırla")) { session.toggleArmed(strip.id) }
        }
        SwitchButton(text: "M", on: strip.mute, color: .orange, help: L("Sustur")) { session.toggleMute(strip.id) }
        if !isBus {
            SwitchButton(text: "S", on: strip.solo, color: .yellow, help: L("Yalnızca bunu çal")) { session.toggleSolo(strip.id) }
        }
    }

}

struct SwitchButton: View {
    let text: String
    let on: Bool
    let color: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text).font(.caption.bold()).frame(width: 20, height: 18)
                .foregroundStyle(on ? .black : .secondary)
                .background(on ? color : Color.white.opacity(0.08), in: .rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Opens the window of an effect.
struct EffectButton: View {
    @EnvironmentObject private var session: Session
    let effect: Project.Effect
    let strip: Project.Track

    var body: some View {
        Button(effect.name) { session.showEffect(effect.id) }
            .lineLimit(1)
            .opacity(effect.on ? 1 : 0.45)
            .contextMenu {
                Button(effect.on ? L("Efekti kapat") : L("Efekti aç")) { session.toggleEffect(effect.id, of: strip.id) }
                Button(L("Öne al")) { session.moveEffect(effect.id, by: -1) }.disabled(effect.id == strip.effects.first?.id)
                Button(L("Arkaya al")) { session.moveEffect(effect.id, by: 1) }.disabled(effect.id == strip.effects.last?.id)
                Divider()
                Button(L("Efekti kaldır")) { session.removeEffect(effect.id, of: strip.id) }
            }
    }
}

struct EffectMenu: View {
    @EnvironmentObject private var session: Session
    let strip: Project.Track

    var body: some View {
        Menu(L("Efekt")) {
            ChainItems(strip: strip)
            Divider()
            let effects = session.plugins.filter { !$0.isInstrument }
            ForEach(effects.filter(\.isBuiltIn), id: \.self) { effect in
                Button(effect.name) { session.addEffect(effect, to: strip.id) }
            }
            Divider()
            ForEach(Plugin.groups(effects.filter { !$0.isBuiltIn }), id: \.maker) { group in
                Menu(group.maker.isEmpty ? L("Diğer") : group.maker) { entries(of: group) }
            }
            if session.pluginsLeft > 0 {
                Divider()
                Text(L("Eklentiler taranıyor: %ld kaldı", session.pluginsLeft))
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func entries(of group: Plugin.Group) -> some View {
        ForEach(group.plugins, id: \.plugin) { entry in
            Button(entry.title) { session.addEffect(entry.plugin, to: strip.id) }
        }
    }
}

/// How much goes to a bus: drag sideways, double-click to turn it off or to
/// 0 dB.
private struct SendBar: View {
    let name: String
    let level: Double
    let set: (Double) -> Void
    let end: () -> Void
    @State private var before: Double?

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Color.white.opacity(0.07)
                Theme.loop.opacity(0.45).frame(width: area.size.width * FaderScale.position(of: level))
                HStack(spacing: 2) {
                    Text(name).lineLimit(1)
                    Spacer(minLength: 0)
                    if level > Project.silence { Text(FaderScale.text(level)).monospacedDigit() }
                }
                .font(.system(size: 9)).padding(.horizontal, 4)
            }
            .clipShape(.rect(cornerRadius: 3))
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                set(level > Project.silence ? Project.silence : 0)
                end()
            }
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        let start = before ?? FaderScale.position(of: level)
                        before = start
                        set(FaderScale.level(at: start + value.translation.width / area.size.width))
                    }
                    .onEnded { _ in
                        before = nil
                        end()
                    }
            )
        }
        .frame(height: 15)
        .help(L("%@: göndermek için sürükleyin", name))
        .modifier(LevelAccessibility(name: name, level: level, set: set, end: end))
    }
}

/// A vertical fader. A double click puts it to 0 dB.
private struct Fader: View {
    let level: Double
    let set: (Double) -> Void
    let end: () -> Void
    @State private var before: Double?
    private static let knob = 22.0

    var body: some View {
        GeometryReader { area in
            let travel = area.size.height - Self.knob
            ZStack(alignment: .top) {
                Capsule().fill(.black.opacity(0.5)).frame(width: 4)
                ForEach([6.0, 0, -10, -20, -40], id: \.self) { mark in
                    Text(verbatim: "\(Int(abs(mark)))").font(.system(size: 8)).foregroundStyle(.secondary)
                        .frame(width: 14, height: 10, alignment: .trailing)
                        .offset(x: -20, y: travel * (1 - FaderScale.position(of: mark)) + Self.knob / 2 - 5)
                }
                RoundedRectangle(cornerRadius: 4).fill(Theme.silver)
                    .overlay { Rectangle().fill(.black.opacity(0.6)).frame(height: 1.5) }
                    .frame(width: 24, height: Self.knob)
                    .offset(y: travel * (1 - FaderScale.position(of: level)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                set(0)
                end()
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let start = before ?? FaderScale.position(of: level)
                        before = start
                        set(FaderScale.level(at: start - value.translation.height / travel))
                    }
                    .onEnded { _ in
                        before = nil
                        end()
                    }
            )
        }
        .help(L("Ses düzeyi"))
        .modifier(LevelAccessibility(name: L("Ses düzeyi"), level: level, set: set, end: end))
    }
}

/// For VoiceOver a drawn control is a slider in steps of a decibel.
private struct LevelAccessibility: ViewModifier {
    let name: String
    let level: Double
    let set: (Double) -> Void
    let end: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(FaderScale.text(level))
            .accessibilityAdjustableAction { direction in
                set(direction == .increment ? level + 1 : level - 1)
                end()
            }
    }
}

private struct StripMeter: View {
    @ObservedObject var playback: Session.Playback
    let id: UUID

    var body: some View {
        let level = playback.levels[id] ?? -100
        GeometryReader { area in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.4)
                (level > 0 ? Color.red : Theme.silver).frame(height: area.size.height * FaderScale.position(of: level))
            }
            .clipShape(.rect(cornerRadius: 2))
        }
        .frame(width: 7)
        .accessibilityHidden(true)
    }
}
