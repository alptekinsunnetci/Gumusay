// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Shows the notes of tracks as they will be on paper, to print, to keep as a
/// PDF file, or to go on with in a program for sheet music.
struct ScoreDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var chosen: Set<UUID> = []
    @State private var withChords = true
    @State private var withLyrics = true
    @State private var reader = Score.Reader.concert
    @AppStorage("scoreScale") private var scale = 0.9
    @State private var pdf = Data()
    @State private var isDrawing = true
    @State private var failed = false

    /// Everything that the picture depends on.
    private struct Wish: Equatable {
        let title: String, tracks: [UUID], withChords, withLyrics: Bool, reader: Score.Reader, scale: Double
    }

    private var tracks: [Project.Track] {
        let all = Score.tracks(of: session.project)
        return session.project.tracks.filter { all.contains($0.id) }
    }

    private var wish: Wish {
        Wish(title: title, tracks: tracks.map(\.id).filter(chosen.contains), withChords: withChords, withLyrics: withLyrics, reader: reader, scale: scale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Nota kâğıdı")).font(.headline)
            HStack(alignment: .top, spacing: 18) {
                paper.frame(width: 430, height: 560).clipShape(.rect(cornerRadius: 6))
                form.frame(width: 290)
            }
            HStack {
                Button(L("PDF olarak kaydet…")) { save(pdf, .pdf) }.disabled(!isReady)
                Button(L("MusicXML olarak kaydet…")) { save(Data(score(wish).musicXML.utf8), UTType(filenameExtension: "musicxml") ?? .xml) }.disabled(chosen.isEmpty)
                    .help(L("MuseScore, Sibelius, Dorico ve Finale için"))
                Spacer()
                Button(L("Kapat")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Yazdır…"), action: printOut).keyboardShortcut(.defaultAction).disabled(!isReady)
            }
        }
        .padding(20)
        .onAppear {
            title = session.package?.name ?? ""
            if session.project.intonation?.makam != nil { reader = .makam }
            let all = tracks.map(\.id)
            chosen = session.trackInHand.map { all.contains($0) ? [$0] : Set(all) } ?? Set(all)
        }
        .task(id: wish) { await draw() }
    }

    private var isReady: Bool { !pdf.isEmpty && !isDrawing && !chosen.isEmpty }

    private var paper: some View {
        ZStack {
            PaperView(pdf: pdf)
            if chosen.isEmpty {
                Text(L("En az bir kanal seçin.")).foregroundStyle(.secondary)
            } else if failed {
                Text(L("Nota çizilemedi.")).foregroundStyle(.secondary)
            } else if isDrawing {
                ProgressView().padding(14).background(.regularMaterial, in: .rect(cornerRadius: 10))
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(L("Başlık"), text: $title)
            Text(L("Kanallar")).font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(tracks) { track in Toggle(track.name, isOn: isChosen(track.id)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 190)
            .fixedSize(horizontal: false, vertical: true)
            Divider()
            if !session.project.chords.isEmpty { Toggle(L("Akorları yaz"), isOn: $withChords) }
            if !session.project.lyrics.isEmpty { Toggle(L("Sözleri yaz"), isOn: $withLyrics) }
            Picker(L("Çalacak olan"), selection: $reader) {
                if let makam = session.project.intonation?.makam { Text(L("%@ makamı, koma işaretleriyle", makam.name)).tag(Score.Reader.makam) }
                ForEach(Score.Reader.allCases.filter { $0 != .makam }, id: \.self) { Text($0.name).tag($0) }
            }
            Picker(L("Boy"), selection: $scale) {
                Text(L("Küçük")).tag(0.7)
                Text(L("Orta boy")).tag(0.9)
                Text(L("Büyük")).tag(1.15)
            }
            .pickerStyle(.segmented)
            if reader == .makam {
                Text(L("Makamın kararı Türk müziği notalarındaki yerine yazılır; duyulan ses başka bir perdedeyse nota ona göre kaydırılmıştır."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text(L("Notalar en yakın onaltılığa veya üçlemeye yazılır; projedeki notalar değişmez. Ses kanallarını önce Kanal > Kanalı notalara çevir… ile notaya dönüştürün."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func isChosen(_ track: UUID) -> Binding<Bool> {
        Binding { chosen.contains(track) } set: { if $0 { chosen.insert(track) } else { chosen.remove(track) } }
    }

    private func score(_ wish: Wish) -> Score {
        Score(session.project, tracks: wish.tracks, title: wish.title, withChords: wish.withChords, withLyrics: wish.withLyrics, for: wish.reader)
    }

    private func draw() async {
        let wish = wish
        guard !wish.tracks.isEmpty else { return }
        (isDrawing, failed) = (true, false)
        do {
            // Not at every key while the title is typed.
            try await Task.sleep(for: .seconds(pdf.isEmpty ? 0 : 0.3))
            let project = session.project
            let music = await Task.detached {
                Score(project, tracks: wish.tracks, title: wish.title, withChords: wish.withChords, withLyrics: wish.withLyrics, for: wish.reader).musicXML
            }.value
            let paper = NSPrintInfo.shared.paperSize
            let drawn = try await ScoreEngraver.shared.pdf(of: music, paper: paper.width > 100 ? paper : CGSize(width: 595, height: 842), scale: wish.scale)
            guard !Task.isCancelled else { return }
            (pdf, isDrawing) = (drawn, false)
        } catch {
            guard !Task.isCancelled else { return }
            NSLog("Sheet music: \(error)")
            (pdf, failed, isDrawing) = (Data(), true, false)
        }
    }

    private func printOut() {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        guard let operation = PDFDocument(data: pdf)?.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        operation.jobTitle = title.isEmpty ? L("Nota kâğıdı") : title
        operation.run()
    }

    private func save(_ data: Data, _ type: UTType) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = title.isEmpty ? session.name : title.replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try data.write(to: file, options: .atomic)
            dismiss()
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

extension Score.Reader {
    var name: String {
        switch self {
        case .concert: L("Piyano, gitar, keman, ses")
        case .bFlat: L("Si♭ klarnet, trompet")
        case .f: L("Fa korno")
        case .eFlat: L("Mi♭ alto saksafon")
        case .makam: L("Makam")
        }
    }
}
