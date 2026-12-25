// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

extension HarmonyVoice {
    var name: String {
        switch self {
        case .thirdAbove: L("Üst üçlü")
        case .fifthAbove: L("Üst beşli")
        case .thirdBelow: L("Alt üçlü")
        case .sixthBelow: L("Alt altılı")
        case .double: L("Çift ses")
        }
    }

    fileprivate var help: String {
        switch self {
        case .thirdAbove: L("Ezginin iki basamak üstünden söyler; en alışılmış ikinci ses.")
        case .fifthAbove: L("Dört basamak üstten. Yüksek vokallerde zorlama duyulabilir.")
        case .thirdBelow: L("İki basamak alttan; ezgiyi öne çıkarır.")
        case .sixthBelow: L("Beş basamak alttan, koyu ve geniş.")
        case .double: L("Aynı ezgiyi biraz farklı söyler; sesi kalınlaştırır.")
        }
    }
}

/// Asks which voices are to sing along with a melody.
struct HarmonyDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var question: Session.HarmonyQuestion

    init(question: Session.HarmonyQuestion) { _question = State(initialValue: question) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” ile kim söylesin?", question.name)).font(.headline).lineLimit(1)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(HarmonyVoice.allCases, id: \.self) { voice in
                    Toggle(isOn: isChosen(voice)) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(voice.name)
                            Text(voice.help).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Picker(L("Ton"), selection: $question.key) {
                ForEach(Key.all, id: \.self) { Text($0.name).tag($0) }
            }
            .fixedSize()
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Ekle")) {
                    dismiss()
                    session.addHarmony(question)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(question.voices.isEmpty || session.isRecording || session.isWorking)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func isChosen(_ voice: HarmonyVoice) -> Binding<Bool> {
        Binding(get: { question.voices.contains(voice) }, set: { if $0 { question.voices.insert(voice) } else { question.voices.remove(voice) } })
    }

    private var note: String {
        let source = session.project.chords.isEmpty
            ? L("Sesler bu tonda kalır. Projede akorlar varsa onlara da uyarlar: önce Akor > Akorları bul.")
            : L("Sesler bu tonda kalır ve projenin akorlarına uyar.")
        return source + " " + L("Her biri kendi kanalında, ana sesten kısık ve yana açılmış gelir; ana sesin efektlerini de alır.")
    }
}
