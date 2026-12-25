// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// What the exported file says about the song.
struct SongDetailsForm: View {
    @Binding var details: SongDetails
    /// Used if there is no title.
    let name: String
    let hasLyrics: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Şarkı bilgileri")).font(.subheadline.bold())
            HStack(alignment: .top, spacing: 14) {
                CoverWell(cover: $details.cover)
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    row(L("Başlık"), $details.title, prompt: name)
                    row(L("Sanatçı"), $details.artist)
                    row(L("Albüm"), $details.album)
                    GridRow {
                        Text(L("Yıl")).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField(L("Yıl"), text: $details.year).labelsHidden().frame(width: 60)
                            Text(L("Tür")).foregroundStyle(.secondary)
                            TextField(L("Müzik türü"), text: $details.genre).labelsHidden()
                        }
                    }
                }
            }
            if hasLyrics { Toggle(L("Sözleri de ekle"), isOn: $details.withLyrics) }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func row(_ title: String, _ text: Binding<String>, prompt: String = "") -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            TextField(title, text: text, prompt: Text(prompt)).labelsHidden()
        }
    }
}

/// The picture of the song: a click chooses one, and one can be dropped here.
private struct CoverWell: View {
    @Binding var cover: Data?
    @State private var isAimedAt = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 4) {
            Button(action: choose) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.panel)
                    if let picture = cover.flatMap(NSImage.init(data:)) {
                        Image(nsImage: picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Label(L("Kapak"), systemImage: "photo").labelStyle(.iconOnly).font(.title).foregroundStyle(.secondary)
                    }
                    RoundedRectangle(cornerRadius: 6).strokeBorder(isAimedAt ? Theme.silver : Theme.line, lineWidth: isAimedAt ? 2 : 1)
                }
                .frame(width: 96, height: 96)
            }
            .buttonStyle(.plain)
            .named(L("Kapak resmi seç veya buraya bırak"))
            .dropDestination(for: URL.self) { files, _ in files.first.map(use) ?? false } isTargeted: { isAimedAt = $0 }
            if cover != nil {
                Button(L("Kaldır")) { cover = nil }.buttonStyle(.link).controlSize(.small)
            } else if failed {
                Text(L("Resim açılamadı")).font(.caption).foregroundStyle(.red)
            }
        }
        .frame(width: 96)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let file = panel.url { _ = use(file) }
    }

    private func use(_ file: URL) -> Bool {
        let picture = SongDetails.cover(from: file)
        failed = picture == nil
        if let picture { cover = picture }
        return picture != nil
    }
}

extension SongDetails {
    /// A picture small enough to go into every file, without what a camera
    /// wrote into it, such as the place.
    static func cover(from file: URL) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1000,
        ]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let paper = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // What is transparent would become black.
        let all = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        paper.setFillColor(CGColor(gray: 1, alpha: 1))
        paper.fill(all)
        paper.draw(picture, in: all)
        guard let image = paper.makeImage() else { return nil }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { return nil }
        return data as Data
    }
}

extension Session {
    /// Those of the project; for a new one the artist is the last one.
    var detailsToExport: SongDetails {
        var details = project.details
        if details == SongDetails() { details.artist = UserDefaults.standard.string(forKey: "artist") ?? "" }
        return details
    }

    func setDetails(_ details: SongDetails) {
        UserDefaults.standard.set(details.artist, forKey: "artist")
        keep(details)
    }

    /// For pictures and checks: title, artist, album, year and genre between
    /// bars.
    func setDetails(_ list: String, cover: URL?) {
        var details = SongDetails(), parts = list.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        parts += Array(repeating: "", count: max(0, 5 - parts.count))
        (details.title, details.artist, details.album) = (parts[0], parts[1], parts[2])
        (details.year, details.genre) = (parts[3], parts[4])
        details.cover = cover.flatMap(SongDetails.cover)
        keep(details)
    }
}
