// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import GumusayCore
import SwiftUI

/// Shows which hits of a beatbox sound alike, and asks which drum each of
/// these sounds is.
struct BeatDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.BeatQuestion
    @State private var player: AVAudioPlayer?
    /// Stops the player behind the hit.
    @State private var playing: Task<Void, Never>?

    init(question: Session.BeatQuestion) { _question = State(initialValue: question) }

    private static let colors: [TrackColor] = [.orange, .teal, .yellow, .pink, .green]
    /// What people make with their mouths; the others can be chosen in the
    /// notes.
    private static let drums = [36, 38, 37, 39, 42, 46, 49, 51, 41, 45, 50, 54, 56, 70]

    private func color(_ index: Int) -> Color { Theme.clip(Self.colors[index % Self.colors.count], selected: true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” içindeki vuruşlar davula çevrilsin mi?", question.name)).font(.headline).lineLimit(1)
            BeatChart(question: question, color: color).frame(height: 96)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                ForEach($question.beat.groups) { $group in row($group) }
            }
            Picker(L("Yerleri"), selection: $question.step) {
                Text(L("Çalındığı gibi")).tag(BeatGrid.Step?.none)
                Divider()
                ForEach(BeatGrid.Step.allCases, id: \.self) { Text(verbatim: $0.name).tag(BeatGrid.Step?.some($0)) }
            }
            .fixedSize()
            Text(L("Birbirine benzeyen vuruşlar bir aradadır; hangi davul oldukları bir tahmindir. Dinleyin ve gerekiyorsa değiştirin. Notalar yeni bir davul kanalına gelir, kaydınız susturulur ama silinmez."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Davula çevir")) {
                    dismiss()
                    session.addBeat(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || !question.beat.groups.contains { $0.drum != nil })
            }
        }
        .padding(20)
        .frame(width: 560)
        .onDisappear { stop() }
    }

    private func row(_ group: Binding<HeardBeat.Group>) -> some View {
        let count = group.wrappedValue.hits.count
        return GridRow {
            Button { play(group.wrappedValue) } label: { Image(systemName: "play.fill") }
                .help(L("Bu vuruşlardan birini dinle")).accessibilityLabel(L("Bu vuruşlardan birini dinle"))
            Circle().fill(color(group.wrappedValue.id)).frame(width: 12, height: 12).accessibilityHidden(true)
            Text(count == 1 ? L("1 vuruş") : L("%ld vuruş", count)).monospacedDigit()
            Picker(L("Davul"), selection: group.drum) {
                ForEach(Self.drums, id: \.self) { Text(verbatim: Drum.name(of: $0) ?? "").tag(Int?.some($0)) }
                Divider()
                Text(L("Dışarıda kalsın")).tag(Int?.none)
            }
            .labelsHidden().frame(width: 200)
        }
    }

    private func stop() {
        playing?.cancel()
        player?.stop()
        player = nil
    }

    /// Plays the hit of the group that is most like the others.
    private func play(_ group: HeardBeat.Group) {
        stop()
        let hits = question.beat.hits, begin = hits[group.example].time
        let next = group.example + 1 < hits.count ? hits[group.example + 1].time : .infinity
        guard let player = try? AVAudioPlayer(contentsOf: question.file) else { return NSSound.beep() }
        player.currentTime = question.start + max(0, begin - 0.01)
        player.play()
        self.player = player
        playing = Task {
            try? await Task.sleep(for: .seconds(min(0.6, max(0.08, next - begin))))
            if !Task.isCancelled { player.stop() }
        }
    }
}

/// The recording, and its hits in the colours of the sounds.
private struct BeatChart: View {
    let question: Session.BeatQuestion
    let color: (Int) -> Color

    var body: some View {
        Canvas { context, size in
            let peaks = question.peaks, middle = size.height / 2, loudest = Double(max(peaks.max() ?? 0, 1e-4))
            guard !peaks.isEmpty, question.length > 0 else { return }
            let width = size.width / Double(peaks.count)
            var wave = Path()
            for (index, peak) in peaks.enumerated() {
                let half = max(0.5, Double(peak) / loudest * (middle - 6))
                wave.addRect(CGRect(x: Double(index) * width, y: middle - half, width: width, height: 2 * half))
            }
            context.fill(wave, with: .color(.gray.opacity(0.4)))
            for group in question.beat.groups {
                var lines = Path()
                for hit in group.hits {
                    let x = question.beat.hits[hit].time / question.length * size.width
                    lines.addRect(CGRect(x: x, y: 4, width: 2, height: size.height - 8))
                }
                context.fill(lines, with: .color(color(group.id).opacity(group.drum == nil ? 0.25 : 1)))
            }
        }
        .background(Theme.background, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
