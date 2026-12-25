// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Chooses the makam of the project and where each note of it is.
struct MakamDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var playing: Task<Void, Never>?

    var body: some View {
        let intonation = session.project.intonation
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Makam ve perdeler")).font(.headline)
            HStack(spacing: 12) {
                Picker(L("Makam"), selection: Binding(get: { intonation?.makam }, set: { choose($0, intonation?.tonic) })) {
                    Text(L("Yok, piyanonun perdeleri")).tag(Makam?.none)
                    Divider()
                    ForEach(Makam.all) { Text($0.name).tag(Makam?.some($0)) }
                }
                Picker(L("Karar"), selection: Binding(get: { intonation?.tonic ?? 9 }, set: { choose(intonation?.makam, $0) })) {
                    ForEach(0..<12, id: \.self) { Text(verbatim: Self.name(of: $0)).tag($0) }
                }
                .disabled(intonation?.makam == nil)
            }
            .fixedSize()
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<12, id: \.self) { note in
                    CentsColumn(name: Self.name(of: note), cents: intonation?.cents[note] ?? 0, isInMakam: intonation?.notes.contains(note) ?? false, isTonic: intonation?.tonic == note) {
                        set($0, of: note)
                    }
                }
            }
            .disabled(intonation == nil)
            .opacity(intonation == nil ? 0.4 : 1)
            Text(L("Çubuklar her notanın piyanodan kaç sent pes veya tiz olduğunu gösterir; bir koma yaklaşık 23 senttir. Nazariyattan farklı çalıyorsanız çubuğu sürükleyin. Gümüşay'ın ve macOS'un enstrümanları, perde düzeltme ve akort aleti bu perdeleri kullanır; davullar ve başka eklentiler kullanmaz."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(playing == nil ? L("Diziyi dinle") : L("Durdur")) { playing == nil ? play() : playing?.cancel() }
                    .disabled(intonation == nil || session.melodicTrack == nil)
                    .help(session.melodicTrack == nil ? L("Dinlemek için bir enstrüman kanalı ekleyin.") : "")
                Button(L("Nazariyattaki perdeler")) { choose(intonation?.makam, intonation?.tonic) }
                    .disabled(intonation?.isPlain ?? true || intonation?.makam == nil)
                Spacer()
                Button(L("Bitti")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640)
        .closes(withEscape: { dismiss() })
        .disabled(session.isRecording)
        .onDisappear {
            playing?.cancel()
            session.endGesture()
        }
    }

    private static func name(of note: Int) -> String { String(Note.name(of: note + 24).dropLast()) }

    /// A new makam begins where it is written, unless the old one says where.
    private func choose(_ makam: Makam?, _ tonic: Int?) {
        session.setIntonation(makam.map { Intonation($0, tonic: tonic ?? $0.written) })
    }

    private func set(_ cents: Double, of note: Int) {
        guard var new = session.project.intonation else { return }
        new.set(cents, of: note)
        session.setIntonation(new, gesture: "cents \(note)")
    }

    /// Up and down again, on the instrument that the keyboards would play.
    private func play() {
        guard let scale = session.project.intonation?.scale(from: 5), let track = session.melodicTrack else { return }
        playing = Task {
            for key in scale + scale.dropLast().reversed() where !Task.isCancelled {
                session.engine.playNote(key, velocity: 90, on: track)
                try? await Task.sleep(for: .milliseconds(380))
                session.engine.playNote(key, velocity: 0, on: track)
            }
            playing = nil
        }
    }
}

/// One note: how far up or down it goes, to be dragged.
private struct CentsColumn: View {
    let name: String
    let cents: Double
    let isInMakam, isTonic: Bool
    let set: (Double) -> Void

    private static let height = 110.0

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(.white.opacity(isInMakam ? 0.1 : 0.03))
                Rectangle().fill(Theme.line).frame(height: 1)
                let length = Self.height / 2 * abs(cents) / Intonation.most
                RoundedRectangle(cornerRadius: 2).fill(isInMakam ? Theme.loop : Color.gray).frame(width: 14, height: max(2, length))
                    .offset(y: (cents > 0 ? -1 : 1) * length / 2)
            }
            .frame(height: Self.height)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 2).onChanged { value in
                set(((0.5 - value.location.y / Self.height) * 2 * Intonation.most).rounded())
            })
            .onTapGesture(count: 2) { set(0) }
            Text(verbatim: name).font(.callout.weight(isTonic ? .bold : .regular)).foregroundStyle(isTonic ? Theme.loop : isInMakam ? Theme.silver : .secondary)
            Text(verbatim: cents == 0 ? "0" : String(format: "%+.0f", cents).replacingOccurrences(of: "-", with: "−"))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(width: 46)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(L("%ld sent", Int(cents.rounded())))
        .accessibilityAdjustableAction { set((cents + ($0 == .increment ? 1 : -1)).rounded()) }
    }
}
