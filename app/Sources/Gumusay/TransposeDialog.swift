// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Asks how much higher or lower the song is to be, for a singer or for an
/// instrument that only plays in some keys.
struct TransposeDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var semitones = 0
    @State private var tracks: Set<UUID>

    init(session: Session) { _tracks = State(initialValue: Set(session.project.pitchedTracks)) }

    var body: some View {
        let project = session.project, shown = project.tracks.filter { !$0.clips.isEmpty }
        let isWhole = Set(project.pitchedTracks).isSubset(of: tracks), fits = project.canTranspose(Array(tracks), by: semitones)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Tonu değiştir")).font(.headline)
            HStack(spacing: 12) {
                Stepper(value: $semitones, in: -24...24) {
                    Text(L("%@ yarım ses", semitones == 0 ? "0" : (semitones > 0 ? "+" : "−") + String(abs(semitones)))).monospacedDigit().frame(width: 130, alignment: .leading)
                }
                if let key = project.key, isWhole {
                    Picker(L("Ton"), selection: Binding(get: { key.transposed(by: semitones).note }, set: { note in
                        // The shorter way there.
                        semitones = key.semitones(to: Key(note: note, minor: key.minor))
                    })) {
                        ForEach(Key.notes.indices, id: \.self) { Text(Key(note: $0, minor: key.minor).name).tag($0) }
                    }
                    .fixedSize()
                    if semitones != 0 { Text(L("Şimdi: %@", key.name)).foregroundStyle(.secondary) }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(shown) { track in
                        Toggle(track.name, isOn: Binding(get: { tracks.contains(track.id) }, set: { on in
                            if on { tracks.insert(track.id) } else { tracks.remove(track.id) }
                        }))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: min(180, Double(shown.count) * 24))
            Text(fits || semitones == 0 || tracks.isEmpty
                ? L("Hız değişmez. Kayıtlar esnetilir, notalar başka tuşlara taşınır; akorlar, ton ve makam bütün şarkıyla birlikte gider. İnsan sesi birkaç yarım sesten fazlasında değişmiş duyulur.")
                : L("Bu kadar tizleştirilemez veya pesleştirilemez."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    session.transpose(tracks, by: semitones)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(semitones == 0 || !fits || session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
