// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Asks which tracks of another project are to come into this one.
struct OtherProjectDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.OtherQuestion

    init(question: Session.OtherQuestion) { _question = State(initialValue: question) }

    /// Whether one of the chosen tracks is here already.
    private var isKnown: Bool { question.other.items.contains { question.wanted.contains($0.id) && $0.differences != nil } }

    var body: some View {
        let items = question.other.items
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” projesinden hangi kanallar gelsin?", question.name)).font(.headline).lineLimit(1)
            Text(question.other.isCopy
                ? L("Bu proje sizinkiyle aynı şarkı. Farklı olan kanallar aşağıda işaretli.")
                : L("Kanallar klipleri, enstrümanları ve efektleriyle, aynı ölçülere gelir."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if question.other.keepsSpeed {
                Text(L("Bu projenin temposu başka. Notalar sizin temponuza uyar; tempoya bağlı olmayan kayıtlar kendi ölçüsünde başlar ama kendi hızında kalır."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(spacing: 0) { ForEach(items) { row($0) } }.padding(.vertical, 4)
            }
            .frame(height: min(300, Double(items.count) * 30 + 8))
            .background(Theme.background, in: .rect(cornerRadius: 8))
            if isKnown {
                Picker(L("Burada da olan kanallar"), selection: $question.replaces) {
                    Text(L("Benimkinin altına ayrı kanal olsun")).tag(false)
                    Text(L("Benimkinin yerine geçsin")).tag(true)
                }
                .pickerStyle(.radioGroup)
            }
            ForEach(question.other.extras) { extra in
                Toggle(extra == .remarks ? L("Notlar da gelsin: buradakilere eklenir, ikisinde de olanın yenisi kalır") : L("%@ da gelsin, buradakilerin yerine", extra.name), isOn: contains(extra))
            }
            HStack {
                Button(question.wanted.isEmpty ? L("Hepsini seç") : L("Hiçbirini seçme")) {
                    question.wanted = question.wanted.isEmpty ? Set(items.filter { $0.differences != [] }.map(\.id)) : []
                }
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Ekle")) {
                    dismiss()
                    session.addTracks(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.isRecording || question.wanted.isEmpty && question.extras.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func contains(_ extra: OtherProject.Extra) -> Binding<Bool> {
        Binding { question.extras.contains(extra) } set: { if $0 { question.extras.insert(extra) } else { question.extras.remove(extra) } }
    }

    private func row(_ item: OtherProject.Item) -> some View {
        Toggle(isOn: Binding { question.wanted.contains(item.id) } set: { if $0 { question.wanted.insert(item.id) } else { question.wanted.remove(item.id) } }) {
            HStack(spacing: 8) {
                Circle().fill(Theme.clip(item.color, selected: true)).frame(width: 10, height: 10).accessibilityHidden(true)
                Text(verbatim: item.name).lineLimit(1)
                Spacer()
                Text(verbatim: detail(item)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .toggleStyle(.checkbox)
        .disabled(item.differences == [])
        .padding(.horizontal, 10)
        .frame(height: 30)
    }

    private func detail(_ item: OtherProject.Item) -> String {
        guard question.other.isCopy else { return item.clips == 1 ? L("1 klip") : L("%ld klip", item.clips) }
        guard let differences = item.differences else { return L("Yeni") }
        return differences.isEmpty ? L("Aynı") : L("Farklı: %@", differences.map(\.text).joined(separator: ", "))
    }
}
