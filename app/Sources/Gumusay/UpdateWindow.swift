// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

@MainActor
enum UpdateWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let host = NSHostingController(rootView: UpdateView().environmentObject(Updater.shared))
            host.sizingOptions = [.preferredContentSize]
            let new = NSWindow(contentViewController: host)
            new.styleMask = [.titled, .closable]
            new.title = L("Yazılım güncellemesi")
            new.isReleasedWhenClosed = false
            new.setContentSize(host.view.fittingSize) // or its corner would be in the center
            new.center()
            window = new
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static func close() { window?.close() }
}

struct UpdateView: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let notes {
                ScrollView {
                    Text(notes).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .frame(height: 200)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
            }
            switch updater.phase {
            case .idle, .checking, .installing: ProgressView().progressViewStyle(.linear)
            case .downloading(let fraction): ProgressView(value: fraction)
            default: EmptyView()
            }
            buttons
        }
        .padding(20)
        .frame(width: 500)
    }

    private var latest: String { updater.release?.version.description ?? "" }

    private var title: String {
        switch updater.phase {
        case .idle, .checking: L("Güncellemeler denetleniyor…")
        case .upToDate: L("Gümüşay güncel")
        case .available: L("Gümüşay'ın yeni bir sürümü var")
        case .downloading: L("Gümüşay %@ indiriliyor…", latest)
        case .installing: L("Gümüşay %@ kuruluyor…", latest)
        case .failed: L("Güncelleme yapılamadı")
        }
    }

    private var message: String {
        switch updater.phase {
        case .idle, .checking, .upToDate: L("Kullandığınız sürüm: %@", AppInfo.version)
        case .available, .downloading:
            L("Gümüşay %@ yayımlandı; kullandığınız sürüm %@.", latest, AppInfo.version)
        case .installing: L("Kurulum bitince Gümüşay yeniden açılacak.")
        case .failed(let text): text
        }
    }

    private var notes: AttributedString? {
        guard updater.phase == .available, let text = updater.release?.notes, !text.isEmpty else { return nil }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    private var buttons: some View {
        HStack {
            switch updater.phase {
            case .available:
                Button(L("Bu sürümü atla")) { updater.skipThisVersion() }
                Spacer()
                Button(L("Daha sonra")) { UpdateWindow.close() }.keyboardShortcut(.cancelAction)
                Button(L("Güncelle ve yeniden başlat")) { updater.install() }.keyboardShortcut(.defaultAction)
            case .downloading:
                Spacer()
                Button(L("İptal")) { updater.cancelDownload() }.keyboardShortcut(.cancelAction)
            case .failed:
                Link(L("İndirme sayfasını aç"), destination: UpdateClient.releasesPage)
                Spacer()
                Button(L("Kapat")) { UpdateWindow.close() }.keyboardShortcut(.cancelAction)
                Button(L("Yeniden dene")) { updater.checkNow() }.keyboardShortcut(.defaultAction)
            case .upToDate:
                Spacer()
                Button(L("Tamam")) { UpdateWindow.close() }.keyboardShortcut(.defaultAction)
            case .idle, .checking, .installing:
                EmptyView()
            }
        }
    }
}
