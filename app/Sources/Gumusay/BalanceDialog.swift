// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Shows what the tracks were heard to be, and the mix that comes from it.
struct BalanceDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var balance: MixBalance

    init(question: Session.BalanceQuestion) { _balance = State(initialValue: question.balance) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Kanalları dengele")).font(.headline)
            Text(L("Gümüşay kanalları dinledi. Her birinin ne çaldığını düzeltebilirsiniz; faderler ona göre ayarlanır. Bu bir başlangıçtır, son sözü kulağınız söyler."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView { table }.frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true)
            Toggle(L("Eşlik kanallarını sağa ve sola yay"), isOn: $balance.spreads)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.apply(balance)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(balance.places.isEmpty || session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var table: some View {
        let places = balance.places
        return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            GridRow {
                Text(L("Kanal"))
                Text(L("Ne çalıyor?"))
                Text(L("Düzey"))
                Text(L("Yön"))
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach($balance.tracks) { $track in
                BalanceRow(track: $track, place: places[track.id])
            }
        }
    }
}

private struct BalanceRow: View {
    @Binding var track: MixBalance.Heard
    let place: MixBalance.Place?

    var body: some View {
        GridRow {
            Text(track.name).lineLimit(1).frame(maxWidth: 170, alignment: .leading)
            if track.isFixed {
                Text(track.volumeMoves ? L("Otomasyonu var, olduğu gibi kalır") : L("Sessiz")).foregroundStyle(.secondary)
            } else {
                Picker(L("Ne çalıyor?"), selection: $track.role) {
                    ForEach(MixBalance.Role.allCases) { Text($0.name).tag($0) }
                }
                .labelsHidden().frame(width: 160)
            }
            Text(level).monospacedDigit()
            Text(pan).monospacedDigit()
        }
    }

    private var level: String {
        let now = FaderScale.text(track.volume)
        guard let place, abs(place.volume - track.volume) >= 0.05 else { return now }
        return "\(now) → \(FaderScale.text(place.volume))"
    }

    private var pan: String {
        let value = Int(((place?.pan ?? track.pan) * 100).rounded())
        return value == 0 ? L("Orta") : value < 0 ? L("Sol %ld", -value) : L("Sağ %ld", value)
    }
}
