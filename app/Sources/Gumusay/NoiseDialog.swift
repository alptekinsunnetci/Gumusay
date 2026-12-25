// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Says how loud the noise in a recording is, and asks how much quieter it is
/// to be.
struct NoiseDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.NoiseQuestion

    init(question: Session.NoiseQuestion) { _question = State(initialValue: question) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” içindeki gürültü azalsın mı?", question.name)).font(.headline).lineLimit(1)
            LabeledContent(L("Gürültü")) {
                Text(verbatim: "\(decibels(question.level)) → \(decibels(question.level - question.amount)) dB").monospacedDigit()
            }
            Slider(value: $question.amount, in: 6...30, step: 1) { EmptyView() } minimumValueLabel: { Text(L("Az")) } maximumValueLabel: { Text(L("Çok")) }
                .font(.callout).foregroundStyle(.secondary)
            Text(L("Kaydın en sessiz anlarından öğrenilen hışırtı, fan sesi veya uğultu azalır; söylenen ve çalınan kalır. Ne kadar çok azaltırsanız ses de o kadar değişebilir. Özgün kayıt klipte kalır; ⌥↑ onu, ⌥↓ temizlenmişini çalar."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.reduceNoise(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || session.isWorking)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func decibels(_ level: Double) -> String { String(format: "%.0f", level).replacingOccurrences(of: "-", with: "−") }
}
