// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import GumusayCore
import SwiftUI
import UniformTypeIdentifiers

/// Shows how the film will look with its subtitles, and writes it.
struct FilmDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("filmShape") private var shape = FilmLook.Shape.same
    @AppStorage("filmSubtitles") private var subtitles = FilmLook.Subtitles.none
    @AppStorage("filmLetters") private var letters = 1.0
    @AppStorage("filmMastering") private var isLoud = true
    @State private var place = 0.5
    @State private var time = 0.0
    @State private var shown: CGImage?

    private struct Wish: Equatable {
        let look: FilmLook
        let time: Double
    }

    private var look: FilmLook { FilmLook(shape: shape, place: place, subtitles: session.project.lyrics.isEmpty ? .none : subtitles, size: letters) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Videoyu dışa aktar")).font(.headline)
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 8) {
                    ZStack {
                        Color.black
                        if let shown { Image(decorative: shown, scale: 1).resizable().aspectRatio(contentMode: .fit) } else { ProgressView().controlSize(.small) }
                    }
                    .frame(width: 480, height: 400).clipShape(.rect(cornerRadius: 6))
                    Slider(value: $time, in: 0...max(1, session.project.video?.end ?? 1)) { Text(L("Zaman")) }.labelsHidden()
                }
                form.frame(width: 290)
            }
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Videoyu kaydet…"), action: save).keyboardShortcut(.defaultAction).disabled(session.exportProgress != nil)
            }
        }
        .padding(20)
        .onAppear { time = session.project.lyrics.first.map { ($0.start + $0.end) / 2 } ?? min(1, session.project.video?.end ?? 0) }
        .task(id: Wish(look: look, time: time)) {
            // Not at every step of a slider.
            if shown != nil { try? await Task.sleep(for: .seconds(0.1)) }
            guard !Task.isCancelled, let video = session.project.video, let file = session.project.file(video.file)?.url else { return }
            if let new = try? await VideoFile.picture(video, of: file, look: look, project: session.project, at: time), !Task.isCancelled { shown = new }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(L("Biçim"), selection: $shape) {
                Text(L("Aynı")).tag(FilmLook.Shape.same)
                Text(verbatim: "1:1").tag(FilmLook.Shape.square)
                Text(verbatim: "9:16").tag(FilmLook.Shape.tall)
            }
            .pickerStyle(.segmented)
            if shape != .same {
                LabeledContent(L("Görünen kısım")) { Slider(value: $place, in: 0...1) }
            }
            Divider()
            if session.project.lyrics.isEmpty {
                Text(L("Altyazı için önce sözleri dinletin (Kanal > Sözleri dinle ve yaz…).")).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Picker(L("Altyazı"), selection: $subtitles) {
                    ForEach(FilmLook.Subtitles.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent(L("Harflerin boyu")) { Slider(value: $letters, in: 0.6...1.8) }.disabled(subtitles == .none)
            }
            Divider()
            Toggle(L("Ses yüksekliği yayın platformları için"), isOn: $isLoud)
            Text(L("Videonuzun kendisi değişmez; yeni bir MP4 dosyası yazılır.")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = session.name
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let look = look
        dismiss()
        session.writeFilm(to: file, look: look, isLoud: isLoud)
    }
}
