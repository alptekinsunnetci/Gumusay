// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows the song that a loop would become: its parts from left to right, and
/// who plays in them.
struct SongPlanDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var plan: SongPlan
    @State private var form: String

    private static let column = 88.0, row = 28.0

    init(question: Session.PlanQuestion) {
        _plan = State(initialValue: question.plan)
        _form = State(initialValue: question.form)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Döngüden şarkı kur")).font(.headline)
            HStack {
                Picker(L("Şarkı türü"), selection: $form) {
                    ForEach(SongForm.all) { Text($0.name).tag($0.id) }
                }
                .fixedSize()
                Spacer()
                Text(L("%1$ld ölçü, %2$@", plan.parts.map(\.bars).reduce(0, +), duration)).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 8) {
                names
                ScrollView(.horizontal) { parts.padding(.bottom, 10) }
            }
            .padding(10)
            .background(Theme.background, in: .rect(cornerRadius: 8))
            if plan.hasDrums { Toggle(L("Davullar bölümden bölüme bir geçişle girsin"), isOn: $plan.fills) }
            Toggle(L("Herkesin çaldığı yerlerden önce bir vuruş sussun"), isOn: $plan.pauses)
            Text(L("Bir kareye tıklayınca o kanal o bölümde çalar veya susar. Döngüden sonra gelen müzik şarkının arkasına kayar. ⌘Z hepsini geri alır."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Şarkıyı kur")) {
                    dismiss()
                    session.build(plan)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || plan.parts.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 780)
        .onChange(of: form) { _, new in
            if let form = SongForm.all.first(where: { $0.id == new }) { plan.use(form) }
        }
    }

    private var duration: String {
        let seconds = Int(plan.length(in: session.project).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 4) {
            Color.clear.frame(width: 1, height: 2 * Self.row)
            ForEach(plan.tracks) { track in
                Text(verbatim: track.name).lineLimit(1).frame(width: 110, height: Self.row, alignment: .leading)
            }
        }
    }

    private var parts: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach($plan.parts) { $part in
                VStack(spacing: 4) {
                    head($part)
                    ForEach(plan.tracks) { cell($0, in: $part) }
                }
                .frame(width: Self.column)
            }
        }
    }

    private func head(_ part: Binding<SongPlan.Part>) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                Text(verbatim: part.wrappedValue.name).font(.callout.weight(.semibold)).lineLimit(1)
                Button { plan.parts.removeAll { $0.id == part.wrappedValue.id } } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Bölümü çıkar"))
                    .accessibilityLabel(L("Bölümü çıkar") + ": " + part.wrappedValue.name)
            }
            .frame(height: Self.row - 2)
            Stepper(value: part.bars, in: SongPlan.bars, step: step(part.wrappedValue.bars)) {
                Text(verbatim: "\(part.wrappedValue.bars)").monospacedDigit().frame(width: 24, alignment: .trailing)
            }
            .help(L("Kaç ölçü sürer")).accessibilityLabel(L("Kaç ölçü sürer"))
            .frame(height: Self.row - 2)
        }
    }

    /// In rounds of the loop, or in bars if it is not a whole one.
    private func step(_ bars: Int) -> Int { bars % plan.loopBars == 0 && bars > plan.loopBars ? plan.loopBars : 1 }

    private func cell(_ track: SongPlan.Track, in part: Binding<SongPlan.Part>) -> some View {
        let plays = part.wrappedValue.tracks.contains(track.id)
        return Button {
            if plays { part.wrappedValue.tracks.remove(track.id) } else { part.wrappedValue.tracks.insert(track.id) }
        } label: {
            RoundedRectangle(cornerRadius: 4)
                .fill(plays ? Theme.clip(track.color, selected: true) : Color.gray.opacity(0.15))
                .frame(height: Self.row)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(track.name), \(part.wrappedValue.name)")
        .accessibilityValue(plays ? L("Çalar") : L("Susar"))
    }
}

extension Session {
    struct PlanQuestion: Identifiable {
        let id = UUID()
        let form: String
        let plan: SongPlan
    }

    /// Shows a song made of the loop, or of the whole song if there is no loop.
    func askPlan(form id: String = "pop", asking: Bool = true) {
        guard !isRecording, let form = SongForm.all.first(where: { $0.id == id }) else { return NSSound.beep() }
        guard let plan = SongPlan(project, form: form) else {
            errorMessage = L("Önce en çok 64 ölçülük bir döngü seçin; içinde en az bir klip olsun.")
            return
        }
        if asking { askingPlan = PlanQuestion(form: id, plan: plan) } else { build(plan) }
    }

    func build(_ plan: SongPlan) {
        guard !isRecording else { return NSSound.beep() }
        stop()
        let loop = project.loop
        change { $0.build(plan) }
        built = (project, loop)
        seek(plan.loop.lowerBound)
        // The song is much longer than the loop that filled the window.
        zoom(to: min(pointsPerSecond, 900 / max(1, project.length)))
    }
}
