// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows how the hits of a recording lie on the grid, and asks how far they
/// are to go there.
struct TimingDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.TimingQuestion

    init(question: Session.TimingQuestion) { _question = State(initialValue: question) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” ızgaraya otursun mu?", question.name)).font(.headline).lineLimit(1)
            TimingChart(question: question)
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !question.correction.fits {
                Label(L("Vuruşların çoğu bu çizgilere yakın değil. Projenin temposunu ve klibin başladığı yeri denetleyin veya başka bir ızgara seçin."), systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(Theme.loop).fixedSize(horizontal: false, vertical: true)
            }
            Form {
                Picker(L("Izgara"), selection: $question.correction.grid) {
                    ForEach(TimingCorrection.Grid.allCases, id: \.self) { Text(name(of: $0)).tag($0) }
                }
                LabeledContent(L("Düzeltme")) {
                    Slider(value: $question.correction.strength, in: 0...1) { EmptyView() } minimumValueLabel: { Text(L("Hiç")) } maximumValueLabel: { Text(L("Tam")) }
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.correctTiming(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || session.isWorking)
            }
        }
        .padding(20)
        .frame(width: 720)
    }

    private func name(of grid: TimingCorrection.Grid) -> String {
        switch grid {
        case .quarter: "1/4"
        case .eighth: "1/8"
        case .triplet: L("1/8 üçleme")
        case .sixteenth: "1/16"
        case .sixteenthTriplet: L("1/16 üçleme")
        }
    }

    private var note: String {
        L("%ld vuruş duyuldu; çizgilerinden ortalama %ld ms uzaktalar. Sarı olanlar çizgiye gider, gri olanlar yanlarındakilerle birlikte kayar. Özgün kayıt klipte kalır; ⌥↑ onu, ⌥↓ düzeltilmişini çalar.",
          question.correction.count, Int((question.correction.unevenness * 1000).rounded()))
    }
}

/// The sound with its hits above, and where they go below.
private struct TimingChart: View {
    let question: Session.TimingQuestion

    /// As many points as there are peaks in a second.
    private static let second = 100.0
    /// So many seconds are in one drawing.
    private static let piece = 10.0
    private static let sound = 96.0, height = 150.0

    var body: some View {
        let correction = question.correction, targets = correction.targets, lines = correction.lines
        let heard = correction.heard, count = max(1, Int(((heard.upperBound - heard.lowerBound) / Self.piece).rounded(.up)))
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    let from = heard.lowerBound + Double(index) * Self.piece, to = min(from + Self.piece, heard.upperBound)
                    Canvas { context, size in draw(from, to, targets, lines, &context, size) }
                        .frame(width: count == 1 ? max(680, (to - from) * Self.second) : (to - from) * Self.second, height: Self.height)
                }
            }
        }
        .frame(height: Self.height + 12)
        .background(Theme.background, in: .rect(cornerRadius: 8))
    }

    private func draw(_ from: Double, _ to: Double, _ targets: [Double], _ lines: [Double?], _ context: inout GraphicsContext, _ size: CGSize) {
        let correction = question.correction
        func x(_ time: Double) -> Double { (time - from) * Self.second }
        func upright(_ time: Double, _ top: Double, _ bottom: Double) -> Path {
            Path { path in
                path.move(to: CGPoint(x: x(time), y: top))
                path.addLine(to: CGPoint(x: x(time), y: bottom))
            }
        }

        var sound = Path()
        let first = Int((from - question.start) * Self.second), last = Int((to - question.start) * Self.second)
        for place in max(0, first)..<max(0, first, min(last, question.peaks.count)) {
            let half = max(0.5, Double(min(1, question.peaks[place])) * Self.sound / 2)
            sound.addRect(CGRect(x: Double(place - first), y: Self.sound / 2 - half, width: 1, height: 2 * half))
        }
        context.fill(sound, with: .color(Theme.selectedClip))

        for time in correction.map.lines(from: max(0, from), to: to, step: { $0.quarter * correction.grid.step }) {
            let isBeat = abs(correction.map.nearestBeat(to: time) - time) < 0.001
            context.stroke(upright(time, 0, size.height), with: .color(.white.opacity(isBeat ? 0.35 : 0.12)), lineWidth: 0.5)
        }
        for (index, hit) in correction.hits.enumerated() where correction.heard.contains(hit.time) && hit.time > from - 0.5 && hit.time < to + 0.5 {
            var path = upright(hit.time, 4, Self.sound)
            path.addLine(to: CGPoint(x: x(targets[index]), y: Self.sound + 24))
            path.addLine(to: CGPoint(x: x(targets[index]), y: size.height - 4))
            context.stroke(path, with: .color(lines[index] == nil ? .gray : Theme.loop), lineWidth: 1.5)
        }
    }
}
