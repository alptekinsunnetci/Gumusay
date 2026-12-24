// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// What the AI is to sing, and in which language.
struct LyricsFields: View {
    static let ownLanguage = Locale.current.language.languageCode.map(\.identifier)
        .flatMap { SongWish.languages.contains($0) ? $0 : nil } ?? "en"
    private static let languages: [(code: String, name: String)] = SongWish.languages
        .map { (code: $0, name: Locale.current.localizedString(forLanguageCode: $0) ?? $0) }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    @Binding var lyrics: String
    @Binding var language: String

    var body: some View {
        LabeledContent(L("Sözler")) {
            TextEditor(text: $lyrics).font(.body).frame(height: 130)
                .overlay(alignment: .topLeading) {
                    if lyrics.isEmpty {
                        Text(verbatim: "[Verse]\n…\n\n[Chorus]\n…").foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false)
                    }
                }
        }
        Picker(L("Sözlerin dili"), selection: $language) {
            ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
        }
    }
}

/// Asks what kind of song the AI is to write.
struct SongDialog: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var splitter = StemSplitter.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("songDescription") private var description = SongWish.Style.pop.description
    @AppStorage("songLyrics") private var lyrics = ""
    @AppStorage("songLanguage") private var language = LyricsFields.ownLanguage
    @AppStorage("songSings") private var sings = false
    @AppStorage("songLength") private var length = 60.0
    @AppStorage("partCount") private var count = 1
    @State private var usesTempo = false
    @State private var key: Key?

    var body: some View {
        let downloaded = splitter.store.hasPartModel
        let missing = downloaded ? 0 : PartModel.downloadSize + 1_000_000_000 - (splitter.store.freeSpace ?? .max / 2)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Yapay zekâ nasıl bir şarkı yazsın?")).font(.headline)
            Form {
                LabeledContent(L("Tarif")) {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField(L("Tarif"), text: $description, axis: .vertical).labelsHidden().lineLimit(3...5)
                        Menu(L("Bir tarzla başla")) {
                            ForEach(SongWish.Style.allCases) { style in Button(style.name) { description = style.description } }
                        }
                        .fixedSize()
                    }
                }
                Picker(L("Vokal"), selection: $sings) {
                    Text(L("Enstrümantal")).tag(false)
                    Text(L("Sözlü")).tag(true)
                }
                .pickerStyle(.segmented)
                if sings { LyricsFields(lyrics: $lyrics, language: $language) }
                Picker(L("Uzunluk"), selection: $length) {
                    ForEach(SongWish.lengths, id: \.self) { Text(Duration.seconds($0).formatted(.time(pattern: .minuteSecond))).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker(L("Tempo"), selection: $usesTempo) {
                    Text(L("Yapay zekâ seçsin")).tag(false)
                    Text(L("Projeninki: %@", session.project.tempo.bpm.formatted(.number.precision(.fractionLength(0...2))))).tag(true)
                }
                KeyPicker(key: $key, none: L("Yapay zekâ seçsin"))
                Picker(L("Kaç deneme"), selection: $count) {
                    ForEach(1...3, id: \.self) { Text(String($0)).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Text(sings
                ? L("Tarifi İngilizce yazarsanız model daha iyi anlar. Sözlerde bölümleri [Verse], [Chorus], [Bridge] gibi etiketlerle ayırın; bir dakikaya kabaca 12 ile 16 satır sığar.")
                : L("Tarifi İngilizce yazarsanız model daha iyi anlar: tarz, enstrümanlar, duygu."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !downloaded {
                ModelNotice(size: PartModel.downloadSize, author: PartModel.author, license: PartModel.license,
                            source: PartModel.source, licenseSource: PartModel.licenseSource)
            }
            if missing > 0 {
                Label(L("Diskte yeterli yer yok: %@ daha gerekiyor.", missing.formatted(.byteCount(style: .file))), systemImage: "exclamationmark.triangle")
            }
            Text(L("Şarkı bu Mac'te yazılır; yazdıklarınız hiçbir yere gönderilmez."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(downloaded ? L("Yaz") : L("İndir ve yaz")) {
                    dismiss()
                    let wish = SongWish(description: description, lyrics: sings ? lyrics : "", language: language, length: length,
                                        tempo: usesTempo ? session.project.tempo : nil, key: key, seed: .random(in: 0..<1_000_000))
                    splitter.writeSong(wish, count: count, download: !downloaded)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(missing > 0)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear {
            key = session.project.key
            // A project that has not begun yet takes the tempo of the song.
            usesTempo = !session.project.clips.isEmpty || session.project.tempo != Tempo()
        }
    }
}
