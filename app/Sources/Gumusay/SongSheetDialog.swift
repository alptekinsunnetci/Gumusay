// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import CoreText
import GumusayCore
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Shows the words and the chords of the song as they will be on paper, to
/// print or to give to others.
struct SongSheetDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var capo = 0
    @AppStorage("songSheetSize") private var size = 12.0

    var body: some View {
        let easiest = SongSheet.easiestCapo(for: session.project)
        let sheet = SongSheet(session.project, capo: capo), paper = SongPaper(sheet: sheet, title: title, tempo: session.project.tempo, size: size)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Şarkı kâğıdı")).font(.headline)
            HStack(alignment: .top, spacing: 18) {
                PaperView(pdf: paper.pdf).frame(width: 400, height: 520).clipShape(.rect(cornerRadius: 6))
                Form {
                    TextField(L("Başlık"), text: $title)
                    if !session.project.chords.isEmpty {
                        Picker(L("Kapo"), selection: $capo) {
                            Text(L("Kapo yok")).tag(0)
                            ForEach(1...7, id: \.self) { fret in
                                Text(fret == easiest ? L("%ld. perde (gitarda en kolayı)", fret) : L("%ld. perde", fret)).tag(fret)
                            }
                        }
                    }
                    Picker(L("Yazı boyu"), selection: $size) {
                        Text(L("Küçük")).tag(10.0)
                        Text(L("Orta boy")).tag(12.0)
                        Text(L("Büyük")).tag(15.0)
                    }
                    .pickerStyle(.segmented)
                    Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 280)
            }
            HStack {
                Menu(L("Dışa aktar")) {
                    Button(L("PDF olarak kaydet…")) { save(paper.pdf, .pdf) }
                    Button(L("ChordPro olarak kaydet…")) { save(Data(sheet.chordPro(title: title).utf8), UTType(filenameExtension: "cho") ?? .plainText) }
                    Button(L("Düz metin olarak kaydet…")) { save(Data(sheet.plain(title: title).utf8), .plainText) }
                }
                .fixedSize()
                Spacer()
                Button(L("Kapat")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Yazdır…")) { paper.printOut() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .onAppear { title = session.package?.name ?? "" }
    }

    private var hint: String {
        if session.project.lyrics.isEmpty { return L("Projede söz yok. Kanal > Sözleri dinle ve yaz… komutu onları ekler; akorlar şimdiden kâğıtta.") }
        if session.project.chords.isEmpty { return L("Projede akor yok. Akor > Akorları bul komutu onları ekler; sözler şimdiden kâğıtta.") }
        return L("Sözler, akorlar ve bölüm adları projeden gelir; değiştirmek için projeyi düzenleyin.")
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

/// Draws a song sheet on pages of the size that the printer has.
struct SongPaper {
    let sheet: SongSheet
    let title: String
    let tempo: Tempo
    let size: Double

    private static let margin = 48.0

    private func font(_ style: SongSheet.Style) -> NSFont {
        switch style {
        case .title: .systemFont(ofSize: 1.6 * size, weight: .bold)
        case .note: .systemFont(ofSize: 0.85 * size)
        case .section: .systemFont(ofSize: size, weight: .bold)
        case .chord: .systemFont(ofSize: 0.95 * size, weight: .semibold)
        case .word: .systemFont(ofSize: size)
        }
    }

    private func line(_ text: String, _ style: SongSheet.Style) -> CTLine {
        let color: NSColor = switch style {
        case .chord: NSColor(srgbRed: 0.12, green: 0.25, blue: 0.62, alpha: 1)
        case .note: NSColor(white: 0.4, alpha: 1)
        default: .black
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font(style), .foregroundColor: color]))
    }

    private var note: String {
        var parts = [tempo.text]
        if let key = sheet.key { parts.insert(key.name, at: 0) }
        if sheet.capo > 0 { parts.append(L("Kapo: %ld. perde", sheet.capo)) }
        return parts.joined(separator: "   ")
    }

    var pdf: Data {
        let paper = NSPrintInfo.shared.paperSize, data = NSMutableData()
        var box = CGRect(origin: .zero, size: paper.width > 100 ? paper : CGSize(width: 595, height: 842))
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextCreator: "Gümüşay", kCGPDFContextTitle: title] as CFDictionary) else { return Data() }
        let pages = sheet.pages(title: title, note: note, page: (box.width, box.height), margin: Self.margin, size: size) {
            CTLineGetTypographicBounds(line($0, $1), nil, nil, nil)
        }
        for page in pages {
            context.beginPDFPage(nil)
            for text in page {
                context.textPosition = CGPoint(x: text.x, y: box.height - text.y)
                CTLineDraw(line(text.text, text.style), context)
            }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    @MainActor func printOut() {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        guard let operation = PDFDocument(data: pdf)?.printOperation(for: info, scalingMode: .pageScaleNone, autoRotate: false) else { return }
        operation.jobTitle = title.isEmpty ? L("Şarkı kâğıdı") : title
        operation.run()
    }
}

private struct PaperView: NSViewRepresentable {
    let pdf: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = NSColor(white: 0.25, alpha: 1)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        // A document that is the same would jump back to its first page.
        guard context.coordinator.shown != pdf else { return }
        context.coordinator.shown = pdf
        view.document = PDFDocument(data: pdf)
    }

    func makeCoordinator() -> Shown { Shown() }

    final class Shown { var shown = Data() }
}
