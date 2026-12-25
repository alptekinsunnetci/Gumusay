// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Opens the sliders for how the selected notes are played, or all of the clip
/// if none is selected.
struct ShapeButton: View {
    @EnvironmentObject private var session: Session
    let clip: Project.Clip
    var forDrums = false

    var body: some View {
        Button(L("Şekillendir…")) { session.showsShape = true }
            .disabled(clip.notes.isEmpty || session.isRecording)
            .help(L("Seçili notaların, seçim yoksa hepsinin nasıl çalındığını değiştir"))
            .popover(isPresented: $session.showsShape, arrowEdge: .top) {
                ShapePopover(session: session, clip: clip, forDrums: forDrums).environmentObject(session)
            }
            .onDisappear { session.showsShape = false }
    }
}

/// Every slider is heard right away. All of them start from the notes as they
/// were when this opened, and are undone together.
private struct ShapePopover: View {
    @ObservedObject var session: Session
    let clip: UUID
    // This view is made anew with every change of the notes, but its state stays.
    @State private var before: [Note]
    @State private var ids: Set<UUID>
    let forDrums: Bool
    @State private var shape = NoteShape()
    @State private var step: BeatGrid.Step
    @State private var swing = 0.5

    init(session: Session, clip: Project.Clip, forDrums: Bool) {
        self.session = session
        (self.clip, self.forDrums) = (clip.id, forDrums)
        let selected = session.selectedNotes.intersection(clip.notes.map(\.id))
        _before = State(initialValue: clip.notes)
        _ids = State(initialValue: selected.isEmpty ? Set(clip.notes.map(\.id)) : selected)
        _step = State(initialValue: BeatGrid.likelyStep(of: clip.notes))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ids.count == before.count ? L("Klipteki bütün notalar") : ids.count == 1 ? L("1 nota") : L("%ld nota", ids.count)).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                row(L("Izgaraya yaklaştır"), value: $shape.tightness, in: 0...1, text: percent(shape.tightness))
                if shape.tightness > 0 {
                    GridRow {
                        Text(L("Izgara")).gridColumnAlignment(.trailing).foregroundStyle(.secondary)
                        Picker("", selection: $step) { ForEach(BeatGrid.Step.allCases, id: \.self) { Text($0.name) } }.labelsHidden().fixedSize()
                    }
                    if step.canSwing { row("Swing", value: $swing, in: BeatGrid.swings, text: percent(swing)) }
                }
                row(L("Serbestlik"), value: $shape.looseness, in: 0...NoteShape.loosest, text: "±\(Int(shape.looseness)) ms")
                Divider()
                row(L("Ses düzeyi"), value: $shape.loudness, in: -60...60, text: signed(shape.loudness))
                row(L("Yumuşak–sert farkı"), value: $shape.dynamics, in: 0...2, text: percent(shape.dynamics))
                row(L("Canlılık"), value: $shape.liveliness, in: 0...30, text: "±\(Int(shape.liveliness))")
                if !forDrums {
                    Divider()
                    row(L("Uzunluk"), value: $shape.length, in: 0.1...2, text: percent(shape.length)).disabled(shape.legato)
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        Toggle(L("Sonraki notaya kadar uzat (legato)"), isOn: $shape.legato).gridCellColumns(2)
                    }
                    row(L("Tıngırdat"), value: $shape.strum, in: -NoteShape.slowestStrum...NoteShape.slowestStrum, text: "\(signed(shape.strum)) ms")
                    GridRow {
                        Text(L("Tona oturt")).foregroundStyle(.secondary)
                        Picker("", selection: $shape.key) {
                            Text(L("Hayır")).tag(Key?.none)
                            Divider()
                            ForEach(Key.all, id: \.self) { Text($0.name).tag(Key?.some($0)) }
                        }
                        .labelsHidden().fixedSize().gridCellColumns(2)
                    }
                }
            }
            HStack {
                Text(L("Çalarken deneyin; hepsi tek bir ⌘Z ile geri alınır.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("Sıfırla")) { (shape, swing) = (NoteShape(), 0.5) }.disabled(shape == NoteShape())
            }
        }
        .controlSize(.small)
        .padding(16)
        .frame(width: 400)
        .onChange(of: shape) { apply() }
        .onChange(of: step) { apply() }
        .onChange(of: swing) { apply() }
        .onAppear { session.endGesture() }
        .onDisappear { session.endGesture() }
    }

    private func apply() {
        guard session.editedClip == clip else { return }
        guard let now = session.project.clip(clip) else { return }
        let grid = session.project.beatGrid(for: now, step: step, swing: swing), map = session.project.tempoMap, origin = session.project.origin(of: now)
        let notes = shape.applied(to: before, ids, grid: grid) { map.part(atQuarter: origin + $0).tempo.quarter }
        session.changeNotes(gesture: "shape") { _ in notes }
    }

    private func row(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, text: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Slider(value: value, in: range).accessibilityLabel(title)
            Text(text).monospacedDigit().frame(width: 58, alignment: .trailing)
        }
    }

    private func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
    private func signed(_ value: Double) -> String { let whole = Int(value.rounded()); return whole > 0 ? "+\(whole)" : whole < 0 ? "−\(-whole)" : "0" }
}
