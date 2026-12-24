// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows the tone of the song beside that of another one, and asks how near it
/// is to come.
struct ToneDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.ToneQuestion

    init(question: Session.ToneQuestion) { _question = State(initialValue: question) }

    var body: some View {
        let match = question.match, result = match.result
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Şarkının tınısı “%@” gibi olsun mu?", question.name)).font(.headline).lineLimit(1)
            ToneChart(match: match, result: result).frame(height: 180)
            HStack(spacing: 16) {
                legend(.gray, L("Şimdi"))
                legend(Theme.loop, question.name)
                legend(.blue, L("Sonuç"))
            }
            .font(.caption).foregroundStyle(.secondary)
            LabeledContent(L("Yaklaşma")) {
                Slider(value: $question.match.amount, in: 0...1) { EmptyView() } minimumValueLabel: { Text(L("Hiç")) } maximumValueLabel: { Text(L("Tam")) }
                    .font(.callout).foregroundStyle(.secondary)
            }
            LabeledContent(L("Tınıların farkı")) {
                Text(verbatim: String(format: "%.1f → %.1f dB", match.distance(of: match.own), match.distance(of: result))).monospacedDigit()
            }
            Text(L("Ana çıkışa bir ekolayzer eklenir; sonra onu dilediğiniz gibi değiştirebilirsiniz. Tını yalnızca bas ile tiz arasındaki dengedir: benzer enstrümanlarla çalınmış bir şarkı seçin."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.apply(match)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func legend(_ color: Color, _ name: String) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 14, height: 3)
            Text(verbatim: name).lineLimit(1).truncationMode(.middle)
        }
    }
}

private struct ToneChart: View {
    let match: ToneMatch
    let result: ToneCurve

    var body: some View {
        Canvas { context, size in
            let all = match.own.levels + match.wanted.levels + result.levels
            let top = min(40, (all.max() ?? 0) + 3), bottom = max(-45, (all.min() ?? 0) - 3)
            func y(_ level: Double) -> Double { size.height * (top - min(max(level, bottom), top)) / (top - bottom) }
            func x(_ index: Int) -> Double { size.width * (Double(index) + 0.5) / Double(ToneCurve.frequencies.count) }
            for (index, name) in [(5, "100"), (15, "1k"), (25, "10k")] {
                let line = Path { path in
                    path.move(to: CGPoint(x: x(index), y: 0))
                    path.addLine(to: CGPoint(x: x(index), y: size.height))
                }
                context.stroke(line, with: .color(Theme.line), lineWidth: 1)
                context.draw(Text(verbatim: name).font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: x(index) + 4, y: size.height - 8), anchor: .leading)
            }
            func draw(_ curve: ToneCurve, _ color: Color, _ width: Double) {
                let path = Path { path in
                    path.addLines(curve.levels.enumerated().map { CGPoint(x: x($0.offset), y: y($0.element)) })
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
            draw(match.own, .gray, 1.5)
            draw(match.wanted, Theme.loop, 1.5)
            draw(result, .blue, 2.5)
        }
        .background(Theme.background, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true) // the numbers say the same
    }
}
