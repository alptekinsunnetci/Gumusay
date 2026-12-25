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

/// Asks what the project takes over of what was heard in a song, or whether
/// the song is to follow the project.
struct HeardDialog: View {
    let heard: Session.Heard
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var bpm: Double
    @State private var key: Key?
    @State private var aligning: Bool
    @State private var following = true
    @State private var fits = false
    @State private var transposes = true
    @State private var withChords = true

    init(heard: Session.Heard) {
        self.heard = heard
        _bpm = State(initialValue: heard.song.tempo?.bpm ?? Self.tempo(heard).bpm)
        _key = State(initialValue: heard.song.key)
        _aligning = State(initialValue: heard.song.tempo?.isSteady ?? false)
    }

    /// That of the project where the clip begins.
    private static func tempo(_ heard: Session.Heard) -> Tempo {
        let project = Session.shared.project
        return project.tempo(at: project.clip(heard.clip)?.start ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” içinde duyulanlar", heard.name)).font(.headline).lineLimit(2)
            Form {
                if heard.song.tempo != nil {
                    Picker(L("Uyum"), selection: $fits) {
                        Text(L("Proje şarkıya uysun")).tag(false)
                        Text(L("Şarkı projeye uysun")).tag(true)
                    }
                    .pickerStyle(.radioGroup)
                }
                LabeledContent(L("Tempo")) {
                    HStack(spacing: 6) {
                        TextField(L("Tempo"), value: $bpm, format: .number.precision(.fractionLength(0...2)))
                            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
                        Button(L("Yarısı")) { bpm /= 2 }.disabled(bpm / 2 < Tempo.range.lowerBound)
                        Button(L("İki katı")) { bpm *= 2 }.disabled(bpm * 2 > Tempo.range.upperBound)
                        if fits { Text(verbatim: "→ \(Self.tempo(heard).bpm.formatted(.number.precision(.fractionLength(0...2))))").foregroundStyle(.secondary) }
                    }
                }
                KeyPicker(key: $key, none: L("Belirtilmedi"))
                if fits, let semitones, semitones != 0, let key = session.project.key {
                    Toggle(L("Perdesini projenin tonuna taşı: %@, %@ yarım ses", key.name, semitones.formatted(.number.sign(strategy: .always()))),
                           isOn: $transposes)
                }
                if !fits, bars != nil { Toggle(L("Izgara şarkıyı izlesin"), isOn: $following) }
                if heard.song.tempo != nil, followed == nil {
                    Toggle(L("Sesi kaydır, ölçüleri ızgaraya otursun"), isOn: $aligning)
                }
                if !heard.song.chords.isEmpty {
                    Toggle(L("Duyulan akorları cetvelin üstüne yaz"), isOn: $withChords)
                }
            }
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(fits ? L("Şarkıyı uydur") : L("Projede kullan")) {
                    dismiss()
                    if fits {
                        session.fit(heard, bpm: bpm, semitones: transposes ? semitones ?? 0 : 0, aligning: aligning, withChords: withChords)
                    } else {
                        session.use(heard, bpm: bpm, key: key, aligning: aligning, following: followed, withChords: withChords)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    /// From the key of the song to that of the project.
    private var semitones: Int? { key.flatMap { key in session.project.key.map(key.semitones) } }

    /// Where the bars of a song without a steady tempo begin.
    private var bars: [Double]? { heard.song.tempo?.bars(at: bpm) }
    /// If the grid is to go there.
    private var followed: [Double]? { following && !fits ? bars : nil }

    private var note: String {
        if followed != nil {
            return L("Bu şarkının temposu sabit değil. Izgara onunla hızlanıp yavaşlar, metronom ve notalar da öyle. Ölçü yanlış vuruşta başlıyorsa tempo penceresindeki oklarla bir vuruş kaydırın.")
        }
        if fits, heard.song.tempo?.isSteady == true {
            return L("Klip bundan sonra projenin temposunu izler: tempoyu değiştirirseniz o da hızlanır veya yavaşlar, perdesi değişmez.")
        }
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
                    .buttonStyle(.borderless).named(L("Kapat"))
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
