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
                .named(L("Başa dön"))
            Button { session.togglePlay() } label: {
                Image(systemName: playback.isPlaying ? "stop.fill" : "play.fill").font(.title2).frame(width: 24)
            }
            .named(playback.isPlaying ? L("Durdur") : L("Çal"))
            Button { session.toggleRecording() } label: {
                Image(systemName: session.isRecording ? "record.circle.fill" : "record.circle").font(.title2)
                    .foregroundStyle(.red)
            }
            .named(session.isRecording ? L("Kaydı bitir") : session.recordsInside ? L("Döngünün içini kaydet") : L("Kayda başla"))
            .overlay(alignment: .bottomTrailing) {
                if session.recordsInside {
                    Image(systemName: "arrow.right.and.line.vertical.and.arrow.left").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.loop).offset(x: 5, y: 4)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .contextMenu {
                Button(L("Az önce çaldığımı yakala")) { session.capture() }.disabled(session.isRecording)
                Divider()
                Toggle(L("Yalnızca döngünün içini kaydet"), isOn: Binding(get: { session.recordsInside }, set: { _ in session.toggleRecordingInside() }))
                LeadInPicker(session: session)
                Toggle(L("Kayıttan önce bir ölçü say"), isOn: $session.countsIn)
            }
            toggle("repeat", on: session.project.loop?.on ?? false, color: Theme.loop, help: L("Döngü")) { session.toggleLoop() }
            toggle("metronome", on: session.metronome, color: Theme.loop, help: L("Metronom")) { session.metronome.toggle() }
            toggle("pianokeys", on: session.isTyping, color: Theme.loop, help: L("Bilgisayarın klavyesiyle çal")) { session.isTyping.toggle() }
            practice
            position
            Button { session.showsTempo.toggle() } label: {
                let tempo = session.project.tempo(at: playback.position)
                VStack(spacing: 1) {
                    Text(tempo.bpm.formatted(.number.precision(.fractionLength(0...2)))).font(.title3.monospacedDigit())
                    HStack(spacing: 5) {
                        Text(verbatim: "\(tempo.beats)/\(tempo.unit)")
                        if let key = session.project.key { Text(verbatim: key.symbol) }
                    }
                    .font(.caption).foregroundStyle(Theme.silver.opacity(0.8))
                }
            }
            .help(L("Tempo, ölçü ve ton"))
            .popover(isPresented: $session.showsTempo, arrowEdge: .bottom) { TempoView(playback: playback) }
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
            toggle("hand.draw", on: session.writesAutomation, color: .red, help: L("Çalarken oynatılan fader ve düğmeler otomasyon yazsın")) {
                session.writesAutomation.toggle()
            }
            toggle("slider.vertical.3", on: session.showsMixer, color: Theme.silver, help: L("Mikser")) { session.showsMixer.toggle() }
            Slider(value: $session.pointsPerSecond, in: Session.zoomRange) { Image(systemName: "plus.magnifyingglass") }
                .frame(width: 140)
                .named(L("Yakınlık"))
            Button { session.chooseFiles() } label: { Image(systemName: "square.and.arrow.down") }
                .named(L("Ses, MIDI veya nota ekle…"))
            Button { session.exporting = true } label: { Image(systemName: "square.and.arrow.up") }
                .named(L("Dışa aktar…"))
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
        let bars = session.project.tempoMap.position(playback.position), time = Timecode.text(playback.position)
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

    /// Slower to practise.
    private var practice: some View {
        let speed = session.practiceSpeed
        return Menu {
            PracticeSpeedPicker(session: session).pickerStyle(.inline)
            Divider()
            TrainerItems(session: session)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: speed == 1 ? "tortoise" : "tortoise.fill")
                if speed != 1 || session.training != nil { Text(speed.formatted(.percent)).font(.callout.monospacedDigit()) }
                if let training = session.training {
                    // Which of the rounds with this speed it is.
                    let rounds = training.trainer.rounds
                    Text(verbatim: speed < training.trainer.goal ? "\(training.played % rounds + 1)/\(rounds)" : "✓").font(.caption.monospacedDigit())
                }
                if speed != 1, !session.stretching.isEmpty { ProgressView().controlSize(.mini) }
            }
            .foregroundStyle(speed == 1 && session.training == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.loop))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .help(L("Çalışma hızı: perdesi değişmeden yavaş çalar"))
        .accessibilityLabel(L("Çalışma hızı"))
        .accessibilityValue(speed.formatted(.percent))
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

/// With the tempo that each speed gives.
struct PracticeSpeedPicker: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(L("Çalışma hızı"), selection: Binding(get: { session.practiceSpeed }, set: { session.setPracticeSpeed($0) })) {
            ForEach(PracticeSpeed.all, id: \.self) { speed in
                let bpm = (session.project.tempo.bpm * speed).formatted(.number.precision(.fractionLength(0)))
                Text(verbatim: "\(speed.formatted(.percent))  ·  \(bpm) bpm").tag(speed)
            }
        }
        .disabled(session.isRecording)
    }
}

struct TrainerItems: View {
    @ObservedObject var session: Session

    var body: some View {
        if session.training != nil {
            Button(L("Hızlanmayı bırak")) { session.setPracticeSpeed(1) }
        } else {
            Button(L("Döngüyü hızlanarak çal…")) { session.askingTrainer = true }.disabled(session.project.loop == nil || session.isRecording)
        }
    }
}

/// Asks how a loop is to get faster.
struct TrainerDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("trainerFirst") private var first = 0.7
    @AppStorage("trainerGoal") private var goal = 1.0
    @AppStorage("trainerStep") private var step = 0.05
    @AppStorage("trainerRounds") private var rounds = 2

    private var trainer: LoopTrainer { LoopTrainer(first: first, goal: goal, step: step, rounds: rounds) }

    var body: some View {
        let speeds = trainer.speeds
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Döngüyü hızlanarak çal")).font(.headline)
            Form {
                Picker(L("İlk hız"), selection: $first) { ForEach([0.4, 0.5, 0.6, 0.7, 0.75, 0.8, 0.85, 0.9], id: \.self) { Text(title($0)).tag($0) } }
                Picker(L("Son hız"), selection: $goal) { ForEach([0.8, 0.9, 1, 1.05, 1.1, 1.2], id: \.self) { Text(title($0)).tag($0) } }
                Picker(L("Her seferinde"), selection: $step) { ForEach([0.02, 0.05, 0.1], id: \.self) { Text(verbatim: "+" + $0.formatted(.percent)).tag($0) } }
                Stepper(value: $rounds, in: 1...16) { Text(L("%d turda bir hızlanır", rounds)) }
            }
            Text(first < goal ? L("%d turda son hıza varır ve orada kalır. Perdesi değişmez, proje de değişmez.", (speeds.count - 1) * rounds) : L("Son hız ilk hızdan yüksek olmalı."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Başlat")) {
                    dismiss()
                    session.train(trainer)
                }
                .keyboardShortcut(.defaultAction).disabled(first >= goal)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private func title(_ speed: Double) -> String {
        let tempo = session.project.loop.map { session.project.tempo(at: $0.start) } ?? session.project.tempo
        return "\(speed.formatted(.percent))  ·  \((tempo.bpm * speed).formatted(.number.precision(.fractionLength(0)))) bpm"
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

/// A field for beats per minute. It has a text of its own: what is written
/// around it changes with the playhead, and must not take back half a number.
private struct TempoField: View {
    let bpm: Double
    let set: (Double) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var shown: String { bpm.formatted(.number.precision(.fractionLength(0...2))) }
    private var typed: Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        TextField(L("Tempo"), text: $text)
            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
            .focused($isFocused)
            .onAppear { text = shown }
            .onChange(of: text) {
                guard isFocused else {
                    if text != shown { text = shown }
                    return
                }
                if let typed, Tempo.range.contains(typed), text != shown { set(typed) }
            }
            .onChange(of: bpm) { if typed != bpm { text = shown } }
            .onChange(of: isFocused) { if !isFocused { text = shown } }
            .onSubmit {
                if let typed, text != shown { set(typed) }
                // Or Escape would bring back what it was before Return.
                isFocused = false
            }
    }
}

/// The tempo and the signature at the playhead, where they change, and the
/// metronome.
private struct TempoView: View {
    @EnvironmentObject private var session: Session
    @ObservedObject var playback: Session.Playback
    @State private var taps = TapTempo()

    private var tempo: Tempo { session.project.tempo(at: playback.position) }

    var body: some View {
        let map = session.project.tempoMap, part = map.part(at: playback.position)
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
            if !map.isConstant {
                Text(map.end(of: part).map { L("%1$ld.–%2$ld. ölçüler arasında:", part.bar + 1, $0.bar) } ?? L("%ld. ölçüden başlayarak:", part.bar + 1))
                    .foregroundStyle(.secondary)
            }
            tempoRow
            signatureRow
            groupsRow
            changesRow(map, at: part.bar)
            GridRow {
                Text(L("Ton"))
                KeyPicker(key: Binding(get: { session.project.key }, set: { session.setKey($0) }), none: L("Belirtilmedi")).labelsHidden().fixedSize()
            }
            songRow
            GridRow {
                Toggle(L("Metronom"), isOn: $session.metronome)
                Slider(value: $session.metronomeVolume, in: 0.05...1).frame(width: 120).disabled(!session.metronome)
                    .help(L("Metronomun sesi")).accessibilityLabel(L("Metronomun sesi"))
            }
            Toggle(L("Kayıttan önce bir ölçü say"), isOn: $session.countsIn)
        }
        .padding(16)
        .disabled(session.isRecording)
        .onDisappear { session.endGesture() }
    }

    @ViewBuilder private var tempoRow: some View {
        let bpm = Binding(get: { tempo.bpm }, set: { set(bpm: $0) })
        GridRow {
            Text(L("Tempo"))
            HStack(spacing: 6) {
                TempoField(bpm: tempo.bpm) { set(bpm: $0) }
                Stepper(L("Tempo"), value: bpm, in: Tempo.range).labelsHidden()
                Button(L("Ritmi tıkla")) {
                    if let found = taps.tap(at: ProcessInfo.processInfo.systemUptime) { set(bpm: found) }
                }
                .help(L("Şarkının vuruşlarıyla birlikte birkaç kez tıklayın"))
            }
        }
    }

    private var signatureRow: some View {
        GridRow {
            Text(L("Ölçü birimi"))
            HStack(spacing: 6) {
                Picker(L("Ölçüdeki vuruş sayısı"), selection: Binding(
                    get: { tempo.beats }, set: { set(beats: $0) }
                )) { ForEach(1...16, id: \.self) { Text(verbatim: "\($0)").tag($0) } }
                Text(verbatim: "/")
                Picker(L("Vuruşun nota değeri"), selection: Binding(
                    get: { tempo.unit }, set: { set(unit: $0) }
                )) { ForEach(Tempo.units, id: \.self) { Text(verbatim: "\($0)").tag($0) } }
            }
            .labelsHidden().fixedSize()
        }
    }

    /// Bars of 9/8 and the like are counted in groups.
    @ViewBuilder private var groupsRow: some View {
        let ways = BarGroups.ways(tempo), groups = session.project.groups(of: tempo)?.groups
        if !ways.isEmpty {
            GridRow {
                Text(L("Vuruş grupları"))
                HStack(spacing: 10) {
                    Picker(L("Vuruş grupları"), selection: Binding(get: { groups }, set: { session.setGroups($0, of: tempo) })) {
                        Text(L("Tek tek")).tag([Int]?.none)
                        ForEach(ways, id: \.self) { Text(BarGroups.text($0)).tag([Int]?.some($0)) }
                    }
                    .labelsHidden().fixedSize()
                    if groups != nil {
                        Toggle(L("Yalnız grup başları"), isOn: $session.countsGroups).help(L("Metronom yalnız grupların ilk vuruşunda çalar; hızlı usuller için"))
                    }
                }
            }
        }
    }

    private func changesRow(_ map: TempoMap, at part: Int) -> some View {
        GridRow(alignment: .top) {
            Text(L("Değişiklikler"))
            VStack(alignment: .leading, spacing: 6) {
                if !map.isConstant { changes(map, at: part) }
                let bar = session.newTempoBar
                Button(bar.map { L("%ld. ölçüden başlayarak değiştir", $0 + 1) } ?? L("Çalma çizgisinden başlayarak değiştir")) { session.addTempoChange() }
                    .disabled(bar == nil)
                    .help(L("Şarkı çalma çizgisinin yanındaki ölçüden sonra başka bir tempo veya ölçüyle sürer"))
            }
        }
    }

    @ViewBuilder private var songRow: some View {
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
                        .named(L("Sesi bir vuruş geri kaydır"))
                    Button { session.moveAudio(beats: 1) } label: { Image(systemName: "arrow.right.to.line") }
                        .named(L("Sesi bir vuruş ileri kaydır"))
                }
            }
        }
    }

    /// A click goes there.
    private func changes(_ map: TempoMap, at bar: Int) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(map.parts, id: \.bar) { part in
                    HStack(spacing: 6) {
                        Button { session.seek(part.time) } label: {
                            HStack {
                                Text(verbatim: "\(part.bar + 1).").foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                                Text(verbatim: part.tempo.text)
                                Spacer()
                            }
                            .monospacedDigit()
                            .padding(.vertical, 2)
                            .background(part.bar == bar ? Theme.loop.opacity(0.18) : .clear, in: .rect(cornerRadius: 4))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("Oraya git"))
                        if part.bar > 0 {
                            Button { session.removeTempoChange(bar: part.bar) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .named(L("Değişikliği kaldır: önceki tempo sürer"))
                        }
                    }
                }
            }
        }
        .frame(width: 210, height: min(140, Double(map.parts.count) * 23))
    }

    private func set(bpm: Double? = nil, beats: Int? = nil, unit: Int? = nil) {
        let old = tempo
        session.setTempo(Tempo(bpm: bpm ?? old.bpm, beats: beats ?? old.beats, unit: unit ?? old.unit))
    }
}

/// How many bars of the song are heard before the part that is recorded.
struct LeadInPicker: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(L("Önden çalınan"), selection: $session.leadInBars) {
            Text(L("Hiç")).tag(0)
            ForEach([1, 2, 4], id: \.self) { Text($0 == 1 ? L("1 ölçü") : L("%ld ölçü", $0)).tag($0) }
        }
        .pickerStyle(.menu)
        .disabled(!session.recordsInside || session.isRecording)
    }
}
