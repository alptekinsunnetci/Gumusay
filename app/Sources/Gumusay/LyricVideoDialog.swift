// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI
import UniformTypeIdentifiers

/// Shows how a video with the lyrics will look, and writes it.
struct LyricVideoDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("videoShape") private var shape = LyricVideo.Shape.wide
    @AppStorage("videoTheme") private var theme = LyricLook.Theme.night
    @AppStorage("videoArtist") private var artist = ""
    @AppStorage("videoMastering") private var isLoud = true
    @State private var title = ""
    @State private var background: URL?
    @State private var withChords = false
    @State private var withoutVoice = false
    @State private var time = 0.0
    @State private var picture: LyricPicture?
    @State private var shown: CGImage?

    private struct Wish: Equatable {
        let shape: LyricVideo.Shape, look: LyricLook, withChords: Bool
    }

    private var wish: Wish { Wish(shape: shape, look: LyricLook(theme: theme, picture: background, title: title, artist: artist), withChords: withChords) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Söz videosu")).font(.headline)
            HStack(alignment: .top, spacing: 18) {
                VStack(spacing: 8) {
                    ZStack {
                        Color.black
                        if let shown { Image(decorative: shown, scale: 1).resizable().aspectRatio(contentMode: .fit) }
                    }
                    .frame(width: 480, height: 400).clipShape(.rect(cornerRadius: 6))
                    Slider(value: $time, in: 0...max(1, session.project.length)) { Text(L("Zaman")) }.labelsHidden()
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
        .onAppear {
            title = session.package?.name ?? ""
            time = LyricVideo(session.project, shape: shape).example
        }
        .task(id: wish) {
            // Not at every key while the title is typed.
            if picture != nil { try? await Task.sleep(for: .seconds(0.2)) }
            guard !Task.isCancelled else { return }
            let wish = wish, video = LyricVideo(session.project, shape: wish.shape, withChords: wish.withChords)
            let new = await Task.detached(priority: .userInitiated) { LyricPicture(video, shape: wish.shape, look: wish.look) }.value
            guard !Task.isCancelled else { return }
            picture = new
            shown = new.image(at: time)
        }
        .onChange(of: time) { _, time in shown = picture?.image(at: time) }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(L("Biçim"), selection: $shape) {
                Text("16:9").tag(LyricVideo.Shape.wide)
                Text("1:1").tag(LyricVideo.Shape.square)
                Text("9:16").tag(LyricVideo.Shape.tall)
            }
            .pickerStyle(.segmented)
            TextField(L("Başlık"), text: $title)
            TextField(L("Sanatçı"), text: $artist)
            Picker(L("Renkler"), selection: $theme) {
                ForEach(LyricLook.Theme.allCases) { Text($0.title).tag($0) }
            }
            HStack {
                Button(background == nil ? L("Arka plan resmi…") : L("Başka resim…"), action: choosePicture)
                if background != nil { Button(L("Resmi kaldır")) { background = nil } }
            }
            if !session.project.chords.isEmpty { Toggle(L("Akorları göster"), isOn: $withChords) }
            Divider()
            if LyricVideo.withoutVoice(session.project) != nil {
                Toggle(L("Vokal olmadan (karaoke)"), isOn: $withoutVoice)
            }
            Toggle(L("Ses yüksekliği yayın platformları için"), isOn: $isLoud)
            Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hint: String {
        LyricVideo.withoutVoice(session.project) == nil && session.project.tracks.count == 1
            ? L("Karaoke için önce kanalın menüsündeki Stem'lere ayır… ile vokali ayrı bir kanala alın.")
            : L("Her söz söylendiği anda renklenir. Uzun aralardan sonra üç nokta geri sayar. Şarkının ve resmin haklarına siz dikkat edin.")
    }

    private func choosePicture() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK { background = panel.url }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = title.isEmpty ? session.name : title.replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        let wish = wish
        dismiss()
        session.writeVideo(to: file, shape: wish.shape, look: wish.look, withChords: wish.withChords, withoutVoice: withoutVoice, isLoud: isLoud)
    }
}
