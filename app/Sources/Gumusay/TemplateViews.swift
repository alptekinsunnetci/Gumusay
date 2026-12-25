// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// What the window shows before the project has a track: ways to begin, and
/// the projects of the last days.
struct EmptyProjectView: View {
    @EnvironmentObject private var session: Session
    private static let logo = Bundle.main.url(forResource: "Logo", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if let logo = Self.logo {
                    // There is only sky above the moon and below the name.
                    Image(nsImage: logo).resizable().scaledToFit().frame(maxWidth: 520)
                        .padding(.top, -34).padding(.bottom, -40)
                        .accessibilityHidden(true)
                }
                Text(L("Ses veya MIDI dosyalarını buraya bırakın")).font(.title2)
                Button { session.openExample() } label: { Label(L("Önce bir örnek şarkı dinleyin"), systemImage: "play.circle") }
                    .buttonStyle(.link).font(.title3)
                buttons
                cards.padding(.top, 10)
                if !session.recentProjects.isEmpty { recent.padding(.top, 6) }
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { NightSky() }
    }

    private var buttons: some View {
        HStack {
            Button(L("Ses, MIDI veya nota ekle…")) { session.chooseFiles() }
            Button(L("Kayda başla")) { session.toggleRecording() }
            Menu(L("Enstrüman ekle")) { InstrumentList(instruments: session.instruments, choose: session.addInstrumentTrack) }.fixedSize()
            Menu(L("Davul ritmi")) { RhythmList(fits: session.fits, choose: session.addRhythm) }.fixedSize()
            Button(L("Eşlik eden orkestra…")) { session.askBand() }
            Button(L("Yapay zekâ şarkı yazsın…")) { StemSplitter.shared.askingSong = true }
        }
        .controlSize(.large)
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Hazır bir düzenle başlayın")).font(.headline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 168, maximum: 220), spacing: 10)], alignment: .leading, spacing: 10) {
                ForEach(ProjectTemplate.all) { template in
                    TemplateCard(name: template.name, about: template.about, symbol: template.symbol) { session.newProject(from: template) }
                }
                ForEach(session.templates, id: \.url) { template in
                    TemplateCard(name: template.name, about: L("Kendi şablonunuz"), symbol: "star") { session.newProject(from: template) }
                        .contextMenu { Button(L("Şablonu sil"), role: .destructive) { session.remove(template: template) } }
                }
            }
        }
        .frame(maxWidth: 920)
    }

    private var recent: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(L("Son açtıklarınız")).font(.headline).foregroundStyle(.secondary)
            ForEach(session.recentProjects.prefix(5), id: \.self) { url in
                Button(ProjectPackage(url: url).name) { session.open([url]) }.buttonStyle(.link).lineLimit(1).help(url.path)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 920)
    }
}

private struct TemplateCard: View {
    let name: String
    let about: String
    let symbol: String
    let choose: () -> Void
    @State private var isUnderMouse = false

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Theme.loop).frame(height: 24)
                Text(name).fontWeight(.semibold).lineLimit(1)
                Text(about).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).lineLimit(2, reservesSpace: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isUnderMouse ? Theme.clip : Theme.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isUnderMouse = $0 }
        .accessibilityLabel(name)
        .accessibilityHint(about)
    }
}

/// The same for the File menu, also while a project is open.
struct TemplateMenu: View {
    @ObservedObject var session: Session

    var body: some View {
        Menu(L("Şablondan yeni proje")) {
            ForEach(ProjectTemplate.all) { template in Button(template.name) { session.newProject(from: template) } }
            if !session.templates.isEmpty {
                Divider()
                ForEach(session.templates, id: \.url) { template in Button(template.name) { session.newProject(from: template) } }
            }
        }
        Button(L("Şablon olarak sakla…")) { session.askTemplate() }.disabled(session.project.tracks.isEmpty)
    }
}
