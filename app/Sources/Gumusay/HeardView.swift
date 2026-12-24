// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

struct KeyPicker: View {
    @Binding var key: Key?
    /// What it means if no key is chosen.
    let none: String

    var body: some View {
        Picker(L("Ton"), selection: $key) {
            Text(none).tag(Key?.none)
            Divider()
            ForEach(Key.all, id: \.self) { Text($0.name).tag(Key?.some($0)) }
        }
    }
}

/// Asks what the project takes over of what was heard in a song.
struct HeardDialog: View {
    let heard: Session.Heard
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var bpm: Double
    @State private var key: Key?
    @State private var aligning: Bool

    init(heard: Session.Heard) {
        self.heard = heard
        _bpm = State(initialValue: heard.song.tempo?.bpm ?? Session.shared.project.tempo.bpm)
        _key = State(initialValue: heard.song.key)
        _aligning = State(initialValue: heard.song.tempo?.isSteady ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” içinde duyulanlar", heard.name)).font(.headline).lineLimit(2)
            Form {
                LabeledContent(L("Tempo")) {
                    HStack(spacing: 6) {
                        TextField(L("Tempo"), value: $bpm, format: .number.precision(.fractionLength(0...2)))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
                        Button(L("Yarısı")) { bpm /= 2 }.disabled(bpm / 2 < Tempo.range.lowerBound)
                        Button(L("İki katı")) { bpm *= 2 }.disabled(bpm * 2 > Tempo.range.upperBound)
                    }
                }
                KeyPicker(key: $key, none: L("Belirtilmedi"))
                if heard.song.tempo != nil {
                    Toggle(L("Sesi kaydır, ölçüleri ızgaraya otursun"), isOn: $aligning)
                }
            }
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Projede kullan")) {
                    dismiss()
                    session.use(heard, bpm: bpm, key: key, aligning: aligning)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var note: String {
        guard let tempo = heard.song.tempo else { return L("Düzenli bir vuruş duyulmadı.") }
        return tempo.isSteady
            ? L("Metronomu açıp (K) dinleyerek denetleyin. Ölçü yanlış vuruşta başlıyorsa tempo penceresindeki oklarla sesi bir vuruş kaydırın.")
            : L("Bu şarkının temposu sabit değil; bu yaklaşık bir değer ve ızgara şarkıyla her yerde örtüşmez.")
    }
}

/// The strip below the tracks that says what the first song of a project
/// sounds like.
struct HeardBar: View {
    @EnvironmentObject private var session: Session

    var body: some View {
        if let name = session.listening {
            strip {
                Text(L("“%@” dinleniyor…", name)).lineLimit(1).truncationMode(.middle)
                ProgressView().progressViewStyle(.linear)
            }
        } else if let heard = session.heard {
            strip {
                Image(systemName: "metronome").foregroundStyle(Theme.loop)
                Text(verbatim: "“\(heard.name)”: \(summary(heard.song))").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(L("Projede kullan…")) {
                    session.askingHeard = heard
                    session.heard = nil
                }
                .controlSize(.small)
                Button { session.heard = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help(L("Kapat"))
            }
        }
    }

    private func summary(_ song: HeardSong) -> String {
        [song.tempo.map { L("%@ vuruş/dk", $0.bpm.formatted(.number.precision(.fractionLength(0...2)))) }, song.key?.name]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func strip(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12) { content() }
            .font(.callout)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Theme.panel)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
    }
}
