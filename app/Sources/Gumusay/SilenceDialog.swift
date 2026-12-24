// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows what of a recording is silence, and asks how quiet that is.
struct SilenceDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.SilenceQuestion

    init(question: Session.SilenceQuestion) { _question = State(initialValue: question) }

    var body: some View {
        let kept = question.kept, pieces = kept.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” içindeki sessizlikler çıksın mı?", question.name)).font(.headline).lineLimit(1)
            if let first = question.parts.first, let sounds = kept.first {
                SilenceChart(part: first, sounds: sounds, threshold: question.threshold).frame(height: 96)
            }
            Form {
                LabeledContent(L("Sessizlik sınırı")) {
                    HStack {
                        Slider(value: $question.threshold, in: SoundFinder.range)
                        Text(verbatim: String(format: "%.0f dB", question.threshold)).monospacedDigit().frame(width: 56, alignment: .trailing)
                    }
                }
                LabeledContent(L("Kalan parça")) { Text(verbatim: "\(pieces)").monospacedDigit() }
                LabeledContent(L("Çıkan sessizlik")) { Text(verbatim: L("%@ sn", String(format: "%.1f", question.silence(kept)))).monospacedDigit() }
            }
            Text(L("Parlak kısımlar kalır, klip onların arasından kesilir ve hiçbir şey yerinden oynamaz. 0,3 saniyeden kısa aralar kalır. Bir parçanın ucunu sürükleyerek çıkanı geri getirebilirsiniz."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.removeSilence(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || pieces == 0)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

/// How loud the recording is over its whole length, with the limit.
private struct SilenceChart: View {
    let part: Session.SilenceQuestion.Part
    let sounds: [Range<Double>]
    let threshold: Double

    var body: some View {
        Canvas { context, size in
            let levels = part.sound.levels, columns = max(1, Int(size.width)), middle = size.height / 2
            guard !levels.isEmpty else { return }
            /// From -80 dB to full scale.
            func height(_ level: Double) -> Double { max(0.5, min(1, max(0, (level + 80) / 80)) * middle) }
            var loud = Path(), quiet = Path()
            for column in 0..<columns {
                let from = column * levels.count / columns, to = min(levels.count, max(from + 1, (column + 1) * levels.count / columns))
                let half = height(Double(levels[from..<to].max() ?? -120)), time = Double(from) * SoundFinder.step
                let bar = CGRect(x: Double(column), y: middle - half, width: 1, height: 2 * half)
                if sounds.contains(where: { $0.contains(time) }) { loud.addRect(bar) } else { quiet.addRect(bar) }
            }
            context.fill(quiet, with: .color(.gray.opacity(0.35)))
            context.fill(loud, with: .color(Theme.selectedClip))
            for side in [-1.0, 1] {
                let y = middle + side * height(threshold)
                context.stroke(Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }, with: .color(Theme.loop), lineWidth: 1)
            }
        }
        .background(Theme.background, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
