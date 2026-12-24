// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

struct TransportBar: View {
    @EnvironmentObject private var session: Session
    @ObservedObject var playback: Session.Playback

    var body: some View {
        HStack(spacing: 14) {
            Button { session.seek(0) } label: { Image(systemName: "backward.end.fill") }
                .help(L("Başa dön"))
            Button { session.togglePlay() } label: {
                Image(systemName: playback.isPlaying ? "stop.fill" : "play.fill").font(.title2).frame(width: 24)
            }
            .help(playback.isPlaying ? L("Durdur") : L("Çal"))
            Button { session.toggleRecording() } label: {
                Image(systemName: session.isRecording ? "record.circle.fill" : "record.circle").font(.title2)
                    .foregroundStyle(.red)
            }
            .help(session.isRecording ? L("Kaydı bitir") : L("Kayda başla"))
            toggle("repeat", on: session.project.loop?.on ?? false, color: Theme.loop, help: L("Döngü")) { session.toggleLoop() }
            toggle("metronome", on: session.metronome, color: Theme.loop, help: L("Metronom")) { session.metronome.toggle() }
            toggle("pianokeys", on: session.isTyping, color: Theme.loop, help: L("Bilgisayarın klavyesiyle çal")) { session.isTyping.toggle() }
            position
            Button { session.showsTempo.toggle() } label: {
                VStack(spacing: 1) {
                    Text(session.project.tempo.bpm.formatted(.number.precision(.fractionLength(0...2)))).font(.title3.monospacedDigit())
                    HStack(spacing: 5) {
                        Text(verbatim: "\(session.project.tempo.beats)/\(session.project.tempo.unit)")
                        if let key = session.project.key { Text(verbatim: key.symbol) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            .help(L("Tempo, ölçü ve ton"))
            .popover(isPresented: $session.showsTempo, arrowEdge: .bottom) { TempoView() }
            Spacer()
            if session.engine.device(.output) == nil {
                Label(L("Ses çıkışı yok"), systemImage: "speaker.slash").font(.callout).foregroundStyle(.orange).lineLimit(1)
            }
            Menu {
                GridPicker(session: session).pickerStyle(.inline)
            } label: {
                Label(session.grid.name, systemImage: "squareshape.split.3x3").labelStyle(.titleAndIcon)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L("Izgaraya yasla (⌘ basılıyken serbest)"))
            toggle("point.topleft.down.to.point.bottomright.curvepath", on: session.showsAutomation, color: Theme.loop, help: L("Otomasyon")) {
                session.showsAutomation.toggle()
            }
            toggle("slider.vertical.3", on: session.showsMixer, color: Theme.silver, help: L("Mikser")) { session.showsMixer.toggle() }
            Slider(value: $session.pointsPerSecond, in: Session.zoomRange) { Image(systemName: "plus.magnifyingglass") }
                .frame(width: 140)
                .help(L("Yakınlaştır"))
            Button { session.chooseFiles() } label: { Image(systemName: "square.and.arrow.down") }
                .help(L("Ses veya MIDI ekle…"))
            Button { session.exporting = true } label: { Image(systemName: "square.and.arrow.up") }
                .help(L("Dışa aktar…"))
                .disabled(session.project.tracks.isEmpty)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Theme.panel)
    }

    /// Bars and minutes; a click changes which of them is large and in the
    /// ruler.
    private var position: some View {
        let bars = session.project.tempo.position(playback.position), time = Timecode.text(playback.position)
        return Button { session.showsBars.toggle() } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(session.showsBars ? bars : time)
                    .font(.system(size: 19, weight: .medium, design: .monospaced))
                    .foregroundStyle(session.isRecording ? .red : Theme.silver)
                Text(session.showsBars ? time : bars).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
            }
            .frame(width: 112, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Ölçü veya dakika göster"))
    }

    private func toggle(_ image: String, on: Bool, color: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).frame(width: 24, height: 22)
                .foregroundStyle(on ? .black : .secondary)
                .background(on ? color : .clear, in: .rect(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct GridPicker: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(L("Izgara"), selection: $session.grid) {
            ForEach(SnapGrid.allCases, id: \.self) { Text($0.name).tag($0) }
        }
    }
}

private extension SnapGrid {
    var name: String {
        switch self {
        case .off: L("Izgara kapalı")
        case .bar: L("Ölçü")
        case .beat: L("Vuruş")
        case .eighth: "1/8"
        case .triplet: L("1/8 üçleme")
        case .sixteenth: "1/16"
        }
    }
}

/// The tempo, the signature and the metronome.
private struct TempoView: View {
    @EnvironmentObject private var session: Session
    @State private var taps = TapTempo()

    var body: some View {
        let bpm = Binding(get: { session.project.tempo.bpm }, set: { set(bpm: $0) })
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                Text(L("Tempo"))
                HStack(spacing: 6) {
                    TextField(L("Tempo"), value: bpm, format: .number.precision(.fractionLength(0...2)))
                        .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
                    Stepper(L("Tempo"), value: bpm, in: Tempo.range).labelsHidden()
                    Button(L("Ritmi tıkla")) {
                        if let found = taps.tap(at: ProcessInfo.processInfo.systemUptime) { set(bpm: found) }
                    }
                    .help(L("Şarkının vuruşlarıyla birlikte birkaç kez tıklayın"))
                }
            }
            GridRow {
                Text(L("Ölçü"))
                HStack(spacing: 6) {
                    Picker(L("Ölçü"), selection: Binding(
                        get: { session.project.tempo.beats }, set: { set(beats: $0) }
                    )) { ForEach(1...16, id: \.self) { Text(verbatim: "\($0)").tag($0) } }
                    Text(verbatim: "/")
                    Picker(L("Ölçü"), selection: Binding(
                        get: { session.project.tempo.unit }, set: { set(unit: $0) }
                    )) { ForEach(Tempo.units, id: \.self) { Text(verbatim: "\($0)").tag($0) } }
                }
                .labelsHidden().fixedSize()
            }
            GridRow {
                Text(L("Ton"))
                KeyPicker(key: Binding(get: { session.project.key }, set: { session.setKey($0) }), none: L("Belirtilmedi")).labelsHidden().fixedSize()
            }
            if let clip = session.clipToHear {
                GridRow {
                    Text(L("Şarkı"))
                    HStack(spacing: 6) {
                        Button(L("Dinleyip bul…")) {
                            session.showsTempo = false
                            session.listen(to: clip)
                        }
                        .disabled(session.listening != nil)
                        .help(L("Tempoyu ve tonu şarkıdan bul…"))
                        Button { session.moveAudio(beats: -1) } label: { Image(systemName: "arrow.left.to.line") }
                            .help(L("Sesi bir vuruş geri kaydır"))
                        Button { session.moveAudio(beats: 1) } label: { Image(systemName: "arrow.right.to.line") }
                            .help(L("Sesi bir vuruş ileri kaydır"))
                    }
                }
            }
            Toggle(L("Metronom"), isOn: $session.metronome)
            Toggle(L("Kayıttan önce bir ölçü say"), isOn: $session.countsIn)
        }
        .padding(16)
        .disabled(session.isRecording)
        .onDisappear { session.endGesture() }
    }

    private func set(bpm: Double? = nil, beats: Int? = nil, unit: Int? = nil) {
        let old = session.project.tempo
        session.setTempo(Tempo(bpm: bpm ?? old.bpm, beats: beats ?? old.beats, unit: unit ?? old.unit))
    }
}
