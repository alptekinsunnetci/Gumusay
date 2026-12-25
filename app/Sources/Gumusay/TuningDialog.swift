// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows what was sung and what it will be, and asks how much to correct.
struct TuningDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.TuningQuestion

    init(question: Session.TuningQuestion) { _question = State(initialValue: question) }

    var body: some View {
        let correction = question.correction
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” akort edilsin mi?", question.name)).font(.headline).lineLimit(1)
            TuningChart(correction: $question.correction)
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                if let intonation = session.project.intonation {
                    Toggle(intonation.makam.map { L("%@ makamının perdelerine", $0.name) } ?? L("Makamın perdelerine"), isOn: Binding(
                        get: { question.correction.intonation != nil }, set: { question.correction.intonation = $0 ? intonation : nil }))
                }
                KeyPicker(key: $question.correction.scale, none: L("On iki notanın hepsi")).disabled(question.correction.intonation != nil)
                LabeledContent(L("Düzeltme")) {
                    share($question.correction.strength, L("Hiç"), L("Tam"))
                }
                LabeledContent(L("Vibrato ve kaymalar")) {
                    share($question.correction.flatness, L("Kalsın"), L("Düzleşsin"))
                }
            }
            HStack {
                Button(L("Seçtiğim notaları bırak")) {
                    for index in question.correction.notes.indices { question.correction.notes[index].chosen = nil }
                }
                .disabled(correction.notes.allSatisfy { $0.chosen == nil })
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.tune(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || session.isWorking)
            }
        }
        .padding(20)
        .frame(width: 720)
    }

    private func share(_ value: Binding<Double>, _ least: String, _ most: String) -> some View {
        Slider(value: value, in: 0...1) { EmptyView() } minimumValueLabel: { Text(least) } maximumValueLabel: { Text(most) }
            .font(.callout).foregroundStyle(.secondary)
    }

    private var note: String {
        let notes = question.correction.notes
        let off = notes.filter { abs(question.correction.place(of: question.correction.target(of: $0)) - $0.key - question.correction.transposed) > 0.2 }.count
        return L("%ld notanın %ld tanesi yerinden belirgin biçimde uzak. Gri çizgi söylenen, parlak çizgi sonuçtur. Bir notayı yukarı veya aşağı sürükleyerek başka yere koyabilirsiniz. Özgün kayıt klipte kalır; ⌥↑ onu, ⌥↓ düzeltilmişini çalar.", notes.count, off)
    }
}

/// The notes from left to right, higher ones above.
private struct TuningChart: View {
    @Binding var correction: PitchCorrection
    /// The note that is being dragged.
    @State private var dragged: Int?

    private static let second = 70.0
    /// So many places of `SungPitch.keys` are in one drawing: a single one for
    /// ten minutes would be too large.
    private static let piece = 1000
    private static let height = 260.0

    var body: some View {
        let range = keys, row = Self.height / Double(range.count), result = correction.result
        let pieces = Array(stride(from: 0, to: max(1, correction.pitch.keys.count), by: Self.piece))
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(pieces, id: \.self) { first in
                    let last = min(first + Self.piece, correction.pitch.keys.count)
                    Canvas { context, size in draw(first..<last, range, row, result, &context, size) }
                        .frame(width: max(680, Double(last - first) * SungPitch.step * Self.second), height: Self.height)
                        .contentShape(.rect)
                        .gesture(drag(from: first, range, row))
                }
            }
        }
        .frame(height: Self.height + 12)
        .background(Theme.background, in: .rect(cornerRadius: 8))
    }

    /// Those that are sung or meant, and one more on both sides.
    private var keys: ClosedRange<Int> {
        let all = correction.notes.flatMap { [Int(($0.key + correction.transposed).rounded()), correction.target(of: $0)] }
        let low = (all.min() ?? 60) - 1, high = (all.max() ?? 60) + 1
        return low...max(high, low + 11)
    }

    private func x(_ place: Int, _ first: Int) -> Double { Double(place - first) * SungPitch.step * Self.second }

    private func draw(_ span: Range<Int>, _ keys: ClosedRange<Int>, _ row: Double, _ result: [Double?], _ context: inout GraphicsContext, _ size: CGSize) {
        func y(_ key: Double) -> Double { (Double(keys.upperBound) + 0.5 - key) * row }
        for key in keys {
            let lane = CGRect(x: 0, y: y(correction.place(of: key) + 0.5), width: size.width, height: row)
            if correction.isAllowed(key) { context.fill(Path(lane), with: .color(.white.opacity(0.05))) }
            context.fill(Path(CGRect(x: 0, y: lane.maxY, width: size.width, height: 0.5)), with: .color(Theme.line))
            if span.lowerBound == 0, row >= 9 {
                context.draw(Text(verbatim: Note.name(of: key)).font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: 4, y: lane.midY), anchor: .leading)
            }
        }
        for note in correction.notes where note.span.overlaps(span) {
            let target = correction.place(of: correction.target(of: note))
            let box = CGRect(x: x(note.span.lowerBound, span.lowerBound), y: y(target + 0.5) + 1, width: Double(note.span.count) * SungPitch.step * Self.second, height: row - 2)
            context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(note.chosen == nil ? Theme.selectedClip : Theme.loop.opacity(0.6)))
        }
        context.stroke(line(span, y) { correction.pitch.keys[$0].map { $0 + correction.transposed } }, with: .color(.gray), lineWidth: 1)
        context.stroke(line(span, y) { result[$0] }, with: .color(Theme.silver), lineWidth: 1.5)
    }

    private func line(_ span: Range<Int>, _ y: (Double) -> Double, _ key: (Int) -> Double?) -> Path {
        var path = Path(), draws = false
        // One place more, so that the next drawing goes on where this ends.
        for place in span.lowerBound..<min(span.upperBound + 1, correction.pitch.keys.count) {
            guard let key = key(place) else { draws = false; continue }
            let point = CGPoint(x: x(place, span.lowerBound), y: y(key))
            if draws { path.addLine(to: point) } else { path.move(to: point) }
            draws = true
        }
        return path
    }

    private func drag(from first: Int, _ keys: ClosedRange<Int>, _ row: Double) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragged == nil {
                    let place = first + Int(value.startLocation.x / Self.second / SungPitch.step)
                    dragged = correction.notes.firstIndex { $0.span.contains(place) }
                }
                let key = keys.upperBound - Int((value.location.y / row).rounded(.down))
                if let dragged, keys.contains(key), correction.target(of: correction.notes[dragged]) != key { correction.notes[dragged].chosen = key }
            }
            .onEnded { _ in dragged = nil }
    }
}
