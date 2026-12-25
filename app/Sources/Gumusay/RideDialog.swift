// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows how loud each phrase of a voice is and where the fader would go.
struct RideDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.RideQuestion

    init(question: Session.RideQuestion) { _question = State(initialValue: question) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” boyunca ses yüksekliği eşitlensin mi?", question.name)).font(.headline).lineLimit(1)
            if let first = question.parts.first { RideChart(ride: first.ride, target: question.target(of: first), amount: question.amount).frame(height: 110) }
            Form {
                LabeledContent(L("Ne kadar")) {
                    HStack {
                        Slider(value: $question.amount, in: 0...1)
                        Text(verbatim: "\(Int((question.amount * 100).rounded())) %").monospacedDigit().frame(width: 56, alignment: .trailing)
                    }
                }
                LabeledContent(L("En gür ve en hafif cümlenin farkı")) {
                    Text(verbatim: String(format: "%.1f dB → %.1f dB", question.spread(0), question.spread(question.amount))).monospacedDigit()
                }
            }
            Text(L("Çizgi, kanal faderinin her cümlede nereye gideceğidir; otomasyon olarak yazılır ve sonra değiştirilebilir. Bu kliplerin altında çizilmiş ses yüksekliği yenisiyle değişir. Nefesler ve cümlenin içi olduğu gibi kalır."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.ride(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

/// How loud the recording is, as it would be then, and the way of the fader.
private struct RideChart: View {
    let ride: LevelRide
    let target, amount: Double

    var body: some View {
        Canvas { context, size in
            let levels = ride.levels, columns = max(1, Int(size.width)), middle = size.height / 2
            guard !levels.isEmpty else { return }
            let length = Double(levels.count) * SoundFinder.step
            let gains = ride.phrases.map { LevelRide.gain(for: $0, target: target, amount: amount) }
            func place(_ time: Double) -> Double { time / length * size.width }
            /// From -60 dB to full scale.
            func height(_ level: Double) -> Double { max(0.5, min(1, max(0, (level + 60) / 60)) * middle) }
            var sung = Path(), rest = Path(), phrase = 0
            for column in 0..<columns {
                let from = column * levels.count / columns, to = min(levels.count, max(from + 1, (column + 1) * levels.count / columns))
                let level = Double(levels[from..<to].max() ?? -120), time = Double(from) * SoundFinder.step
                while phrase < ride.phrases.count, ride.phrases[phrase].part.upperBound <= time { phrase += 1 }
                let isSung = phrase < ride.phrases.count && ride.phrases[phrase].part.contains(time)
                let half = height(level + (isSung ? gains[phrase] : 0))
                let bar = CGRect(x: Double(column), y: middle - half, width: 1, height: 2 * half)
                if isSung { sung.addRect(bar) } else { rest.addRect(bar) }
            }
            context.fill(rest, with: .color(.gray.opacity(0.35)))
            context.fill(sung, with: .color(Theme.selectedClip))
            var line = Path()
            for (part, gain) in zip(ride.phrases.map(\.part), gains) {
                let y = middle - gain / LevelRide.most * middle * 0.85
                let begin = CGPoint(x: place(part.lowerBound), y: y)
                if line.isEmpty { line.move(to: begin) } else { line.addLine(to: begin) }
                line.addLine(to: CGPoint(x: place(part.upperBound), y: y))
            }
            context.stroke(line, with: .color(Theme.loop), lineWidth: 1.5)
        }
        .background(Theme.background, in: .rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}
