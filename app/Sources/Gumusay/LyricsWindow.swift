// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The window with the words of the song: the line that is sung is lit, a
/// click goes to one, and the text can be changed.
@MainActor
enum LyricsWindow {
    private static let panel = SidePanel()

    static func toggle(session: Session) {
        panel.toggle(L("Sözler"), at: { NSPoint(x: $0.maxX - $1.width - 24, y: $0.maxY - 130) }, resizes: true, closed: { (session.isWritingLyrics, session.cutsWords, session.chosenWords) = (false, false, nil) }) {
            LyricsPanel(session: session, playback: session.playback)
        }
    }

    static func show(session: Session) { if !panel.isOpen { toggle(session: session) } }
}

private struct LyricsPanel: View {
    @ObservedObject var session: Session
    @ObservedObject var playback: Session.Playback
    @ObservedObject private var splitter = StemSplitter.shared
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            if session.isWritingLyrics {
                TextEditor(text: $text).font(.title3).scrollContentBackground(.hidden).padding(8)
            } else if session.project.lyrics.isEmpty {
                empty
            } else if session.cutsWords {
                WordsView(session: session, playback: playback)
            } else {
                lines
            }
            Divider()
            buttons.padding(10)
        }
        .frame(minWidth: 320, idealWidth: 380, maxWidth: .infinity, minHeight: 260, idealHeight: 460, maxHeight: .infinity)
        .background(Theme.panel)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "text.quote").font(.largeTitle).foregroundStyle(.secondary)
            Text(L("Şarkının sözlerini yapay zekâ dinleyip yazabilir veya siz yazabilirsiniz."))
                .multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(L("Sözleri dinle ve yaz…")) { splitter.askingLyrics = session.lyricsQuestion }.disabled(!canListen)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var canListen: Bool { splitter.work == nil && !session.isRecording && session.lyricsQuestion != nil }

    private var lines: some View {
        let now = session.project.lyricLine(at: playback.position)
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(session.project.lyrics) { line in
                        let isNow = line.id == now?.id
                        LyricLineView(line: line, sung: isNow ? line.sung(at: playback.position) : nil).equatable()
                            .contentShape(Rectangle())
                            .onTapGesture { session.seek(line.start) }
                            .contextMenu { items(line) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { session.seek(line.start) }
                            .id(line.id)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: now?.id) { _, id in
                if let id { withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.3)) { scroll.scrollTo(id, anchor: .center) } }
            }
        }
    }

    @ViewBuilder private func items(_ line: Project.LyricLine) -> some View {
        Button(L("Çalma çizgisinde başlasın")) { session.moveLyrics(line.id, to: playback.position) }
        Button(L("Satırı sil")) { session.removeLyrics(line.id) }
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            if session.isWritingLyrics {
                Text(L("Değişmeyen sözlerin zamanı korunur.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("İptal")) { session.isWritingLyrics = false }.keyboardShortcut(.cancelAction)
                Button(L("Tamam")) {
                    session.isWritingLyrics = false
                    session.setLyrics(text: text)
                }
            } else if session.cutsWords, !session.project.lyrics.isEmpty {
                WordButtons(session: session)
            } else {
                Button(session.project.lyrics.isEmpty ? L("Kendim yazacağım") : L("Düzenle")) {
                    text = session.project.lyricText
                    session.isWritingLyrics = true
                }
                if !session.project.lyrics.isEmpty {
                    Button { session.cutsWords = true } label: { Label(L("Sözcük kes"), systemImage: "scissors") }
                        .help(L("Sözcükleri sesiyle birlikte çıkarır"))
                }
                Spacer()
                if !session.project.lyrics.isEmpty {
                    Menu {
                        Button(L("Konuşmayı temizle…")) { session.askSpeech() }.disabled(session.speechIsBusy)
                        Button(L("Yeniden dinle…")) { splitter.askingLyrics = session.lyricsQuestion }.disabled(!canListen)
                        Divider()
                        Button(L("Şarkı kâğıdı…")) { session.showsSongSheet = true }
                        Button(L("Söz videosu…")) { session.showsVideo = true }
                        Button(L("LRC olarak dışa aktar…")) { session.exportLyrics(.lrc) }
                        Button(L("Altyazı (SRT) olarak dışa aktar…")) { session.exportLyrics(.srt) }
                        Button(L("Düz metin olarak dışa aktar…")) { session.exportLyrics(.txt) }
                        Divider()
                        Button(L("Bütün sözleri sil")) { session.removeLyrics() }
                    } label: {
                        Image(systemName: "ellipsis.circle").accessibilityLabel(L("Sözler"))
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
            }
        }
    }
}

/// `sung`: how many of its words have begun, or nil for a line that is not
/// sung now.
private struct LyricLineView: View, Equatable {
    let line: Project.LyricLine
    let sung: Int?

    var body: some View {
        text.font(.title3.weight(sung == nil ? .regular : .semibold)).fixedSize(horizontal: false, vertical: true)
    }

    private var text: Text {
        guard let sung else { return Text(verbatim: line.text).foregroundStyle(.secondary) }
        return line.words.enumerated().reduce(Text(verbatim: "")) { text, word in
            text + Text(verbatim: (word.offset == 0 ? "" : " ") + word.element.text).foregroundStyle(word.offset < sung ? Theme.loop : Theme.silver)
        }
    }
}

/// The lines over the ruler. A click puts the playhead at the beginning of
/// one, dragging lets it begin elsewhere, and a double click opens the window.
struct LyricStrip: View {
    @EnvironmentObject private var session: Session
    let width: Double
    @State private var dragged: (id: UUID, time: Double)?

    var body: some View {
        let lines = shown.lyrics, scale = session.pointsPerSecond
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.15)
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                let next: Double = index + 1 < lines.count ? lines[index + 1].start : .infinity
                let length: Double = (min(line.end, next) - line.start) * scale - 1
                label(line, width: max(2, length)).offset(x: line.start * scale, y: 1)
            }
        }
        .frame(width: width, height: Theme.chordHeight, alignment: .topLeading)
        .clipped()
    }

    private func label(_ line: Project.LyricLine, width: Double) -> some View {
        Text(verbatim: line.text).font(.caption).lineLimit(1).truncationMode(.tail).foregroundStyle(Theme.silver)
            .padding(.horizontal, 4)
            .frame(width: width, height: Theme.chordHeight - 2, alignment: .leading)
            .background(Theme.loop.opacity(0.14), in: .rect(cornerRadius: 3))
            .contentShape(Rectangle())
            .gesture(drag(line))
            .help(line.text)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { session.seek(line.start) }
    }

    /// While one is dragged, as it will be.
    private var shown: Project {
        guard let dragged else { return session.project }
        var project = session.project
        project.moveLyrics(dragged.id, to: dragged.time)
        return project
    }

    private func drag(_ line: Project.LyricLine) -> some Gesture {
        // Not in its own space, which moves along.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if dragged != nil || abs(value.translation.width) >= 3 {
                    dragged = (line.id, max(0, line.start + value.translation.width / session.pointsPerSecond))
                }
            }
            .onEnded { _ in
                if let dragged {
                    session.moveLyrics(dragged.id, to: dragged.time)
                } else if NSApp.currentEvent?.clickCount == 2 {
                    LyricsWindow.show(session: session)
                } else {
                    session.seek(line.start)
                }
                dragged = nil
            }
    }
}

/// Which voice is to be heard, and in which language.
struct LyricsQuestion: Identifiable {
    enum Source: Hashable { case song, vocals, track(UUID) }

    let id = UUID()
    /// Those with audio.
    let tracks: [(id: UUID, name: String)]
    /// Those that have only a voice, as their names say.
    let vocals: [UUID]
    let hasLyrics: Bool
    var source: Source
}

/// Asks which voice the words are to be written down from.
struct LyricsDialog: View {
    @State var question: LyricsQuestion
    @ObservedObject private var splitter = StemSplitter.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lyricsLanguage") private var language = ""
    @AppStorage("lyricsSeparates") private var separates = true

    private static let languages: [(code: String, name: String)] = LyricsModel.languages
        .map { (code: $0, name: Locale.current.localizedString(forLanguageCode: $0) ?? $0) }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    /// The one that takes the voice out of the music, which is there already
    /// if possible.
    private var model: StemModel { [.four, .fourFine, .six].first(where: splitter.store.isDownloaded) ?? .four }

    var body: some View {
        let hasModel = splitter.store.hasLyricsModel, isMixed = question.source != .vocals
        let hasStems = !isMixed || !separates || splitter.store.isDownloaded(model)
        let size = (hasModel ? 0 : LyricsModel.downloadSize) + (hasStems ? 0 : model.downloadSize)
        let missing = size == 0 ? 0 : size + 1_000_000_000 - (splitter.store.freeSpace ?? .max / 2)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Şarkının sözleri dinlenip yazılsın mı?")).font(.headline)
            Text(L("Her sözün zamanı da bulunur: çalarken sırası gelen söz parlar. Yanlış anlaşılan sözleri sonra düzeltebilirsiniz; bağırarak veya kalabalık bir müziğin içinde söylenenler zor anlaşılır."))
                .fixedSize(horizontal: false, vertical: true)
            Form {
                Picker(L("Kaynak"), selection: $question.source) {
                    if !question.vocals.isEmpty { Text(L("Vokal kanalları")).tag(LyricsQuestion.Source.vocals) }
                    Text(L("Bütün şarkı")).tag(LyricsQuestion.Source.song)
                    ForEach(question.tracks, id: \.id) { Text($0.name).tag(LyricsQuestion.Source.track($0.id)) }
                }
                Picker(L("Sözlerin dili"), selection: $language) {
                    Text(L("Kendisi bulsun")).tag("")
                    ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                if isMixed { Toggle(L("Önce sesi müzikten ayır"), isOn: $separates) }
            }
            if !hasModel {
                ModelNotice(size: LyricsModel.downloadSize, author: LyricsModel.author, license: LyricsModel.license,
                            source: LyricsModel.source, licenseSource: LyricsModel.licenseSource)
            }
            if !hasStems {
                ModelNotice(size: model.downloadSize, author: StemModel.author, license: model.license,
                            source: StemModel.source, licenseSource: StemModel.licenseSource)
            }
            if missing > 0 {
                Label(L("Diskte yeterli yer yok: %@ daha gerekiyor.", missing.formatted(.byteCount(style: .file))), systemImage: "exclamationmark.triangle")
            }
            if question.hasLyrics {
                Label(L("Projedeki sözlerin yerini yenileri alır."), systemImage: "exclamationmark.triangle").font(.callout)
            }
            Text(L("Sözler bu Mac'te yazılır; şarkınız hiçbir yere gönderilmez."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(size == 0 ? L("Yaz") : L("İndir ve yaz")) {
                    dismiss()
                    let tracks: Set<UUID>? = switch question.source {
                    case .song: nil
                    case .vocals: Set(question.vocals)
                    case .track(let id): [id]
                    }
                    splitter.findLyrics(in: tracks, language: language.isEmpty ? nil : language, separating: isMixed && separates ? model : nil, download: size > 0)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(missing > 0)
            }
        }
        .padding(20)
        .frame(width: 520)
    }
}
