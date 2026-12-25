// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

extension Mastering.Target {
    var title: String {
        switch self {
        case .streaming: L("Yayın platformları (−14 LUFS)")
        case .loud: L("Yüksek (−9 LUFS)")
        case .broadcast: L("Radyo ve televizyon (−23 LUFS)")
        }
    }

    var summary: String {
        switch self {
        case .streaming: L("Spotify, YouTube ve benzerleri şarkıları bu yükseklikte çalar.")
        case .loud: L("Dinamiği azaltır; kulüp ve ses sistemi için.")
        case .broadcast: L("Avrupa yayın standardı EBU R 128.")
        }
    }
}

extension SoundFile.Format {
    var title: String {
        switch self {
        case .wav: "WAV"
        case .cd: L("CD için WAV")
        case .flac: "FLAC"
        case .m4a: "M4A"
        }
    }

    var summary: String {
        switch self {
        case .wav: L("24 bit, projenin örnekleme hızında. Başka programlar ve yayın hizmetleri için.")
        case .cd: L("16 bit, 44,1 kHz.")
        case .flac: L("24 bit, WAV ile aynı ses, daha küçük dosya.")
        case .m4a: L("AAC, saniyede 256 kbit. Göndermek ve telefonda dinlemek için küçük dosya.")
        }
    }
}

/// Asks for the format of the file and how loud the song is to be, or for a
/// file of each track.
struct ExportDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var format = SoundFile.Format.wav
    /// Empty: as it is.
    @AppStorage("exportTarget") private var target = ""
    @State private var separate = false
    @State private var loopOnly = false
    @State private var slowed = false
    @State private var details = Session.shared.detailsToExport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Şarkıyı dışa aktar")).font(.headline)
            Picker(L("Biçim"), selection: $format) {
                ForEach(SoundFile.Format.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(format.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Picker(L("İçerik"), selection: $separate) {
                Text(L("Şarkının tamamı")).tag(false)
                Text(L("Her kanal ayrı dosya")).tag(true)
            }
            .pickerStyle(.segmented)
            if session.loopToExport != nil {
                Toggle(L("Yalnızca döngü"), isOn: $loopOnly)
                    .help(L("Dosya tam döngünün başında başlar ve sonunda biter."))
            }
            if session.practiceSpeed != 1, !separate {
                Toggle(L("Çalışma hızında (%@)", session.practiceSpeed.formatted(.percent)), isOn: $slowed)
            }
            if separate {
                Text(L("Duyulan her kanal, efektleri, düzeyi ve bus gönderimleriyle ayrı bir dosya olur. Dosyaların hepsi aynı yerden başlar, böylece başka bir programda üst üste oturur. Ana çıkışın efektleri uygulanmaz."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("Mastering")).font(.subheadline.bold())
                Picker(L("Mastering"), selection: $target) {
                    row(L("Olduğu gibi"), L("Miksinize dokunulmaz, yalnızca ses yüksekliği ölçülür.")).tag("")
                    ForEach(Mastering.Target.allCases) { row($0.title, $0.summary).tag($0.rawValue) }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text(L("Mastering miksi hedef yüksekliğe getirir, duyulmayan en alt sesleri keser ve tepeleri −1 dB'de tutar. Projeniz değişmez."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            SongDetailsForm(details: $details, name: session.package?.name ?? "", hasLyrics: !separate && !session.project.lyrics.isEmpty)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Dışa aktar…")) {
                    session.setDetails(details)
                    dismiss()
                    // The panel for the file waits until this one has gone.
                    DispatchQueue.main.async {
                        let part = loopOnly ? session.loopToExport : nil
                        if separate {
                            session.exportTracks(as: format, part: part)
                        } else {
                            session.export(as: format, target: Mastering.Target(rawValue: target), part: part, slowed: slowed)
                        }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(session.exportProgress != nil)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func row(_ title: String, _ summary: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 3)
    }
}

/// Says how loud the exported song is.
struct ExportedView: View {
    let exported: Exported
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let result = exported.result
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” hazır", exported.file.lastPathComponent)).font(.headline).lineLimit(2)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                row(L("Ses yüksekliği"), result.loudness > LoudnessMeter.silence ? String(format: "%.1f LUFS", result.loudness) : L("Sessiz"))
                row(L("En yüksek tepe"), String(format: "%.1f dBTP", result.truePeak))
                if exported.target != nil { row(L("Tepeler en çok"), L("%@ dB kısıldı", String(format: "%.1f", result.limited))) }
            }
            if let note {
                Label(note, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(L("Finder'da göster")) {
                    NSWorkspace.shared.activateFileViewerSelecting([exported.file])
                    dismiss()
                }
                Button(L("Tamam")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
        .closes(withEscape: { dismiss() })
    }

    private var note: String? {
        let result = exported.result
        guard let target = exported.target else {
            return result.truePeak > 0 ? L("Miks tam ölçeği aşıyor ve bozuk duyulabilir. Kanalları kısın veya bir mastering seçin.") : nil
        }
        return result.loudness < target.loudness - 0.5 && result.loudness > LoudnessMeter.silence
            ? L("Şarkı hedeften sessiz kaldı: daha yükseği, tepeleri duyulur biçimde bozardı. Vurgulu kanalları mikste kısmak yardımcı olur.") : nil
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}
