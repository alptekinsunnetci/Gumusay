// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// Who made the app, what is new in it, what it does with what is yours, and
/// the software of others in it.
@MainActor
enum AboutWindow {
    enum Page: String, CaseIterable, Identifiable {
        case overview, news, privacy, credits, licenses

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: L("Genel")
            case .news: L("Yenilikler")
            case .privacy: L("Gizlilik")
            case .credits: L("Teşekkürler")
            case .licenses: L("Lisanslar")
            }
        }
    }

    private static var window: NSWindow?
    fileprivate static let state = AboutState()

    static func show(_ page: Page = .overview) {
        state.page = page
        if window == nil {
            let host = NSHostingController(rootView: AboutView(state: state).environmentObject(Updater.shared).preferredColorScheme(.dark))
            host.sizingOptions = [] // it would add the height of the title bar, which is over the picture
            let new = NSWindow(contentViewController: host)
            new.styleMask = [.titled, .closable, .fullSizeContentView]
            new.title = L("Gümüşay Hakkında")
            // The picture goes up to the edge.
            new.titlebarAppearsTransparent = true
            new.titleVisibility = .hidden
            new.isMovableByWindowBackground = true
            new.appearance = NSAppearance(named: .darkAqua)
            new.isReleasedWhenClosed = false
            new.backgroundColor = NSColor(Theme.background)
            new.setContentSize(AboutView.size)
            new.center()
            window = new
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

/// The texts are read when somebody looks at them.
@MainActor
private final class AboutState: ObservableObject {
    @Published var page = AboutWindow.Page.overview
    @Published var chosenRelease: String?
    @Published var chosenLicense = 0

    static let isTurkish = Bundle.main.preferredLocalizations.first == "tr"

    lazy var history: ReleaseHistory = {
        let files = Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "Releases") ?? []
        var notes: [String: String] = [:]
        for file in files { notes[file.deletingPathExtension().lastPathComponent] = try? String(contentsOf: file, encoding: .utf8) }
        return ReleaseHistory(notes: notes, readme: Self.text(Self.isTurkish ? "README.tr" : "README", "md"), inTurkish: Self.isTurkish)
    }()

    lazy var credits = Credits(markdown: Self.text("THIRD_PARTY", "md"))
    lazy var licenses = LicenseTexts(own: Self.text("LICENSE", "txt"), others: Self.text("Licenses", "txt"))

    private static func text(_ name: String, _ type: String) -> String {
        Bundle.main.url(forResource: name, withExtension: type).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}

private struct AboutView: View {
    static let size = CGSize(width: 680, height: 620)

    @ObservedObject var state: AboutState

    var body: some View {
        VStack(spacing: 0) {
            if state.page == .overview { AboutBanner() } else { AboutHeader() }
            Picker("", selection: $state.page) {
                ForEach(AboutWindow.Page.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(.bottom, 12)
            Divider()
            Group {
                switch state.page {
                case .overview: OverviewPage()
                case .news: NewsPage(state: state)
                case .privacy: PrivacyPage()
                case .credits: CreditsPage(state: state)
                case .licenses: LicensesPage(state: state)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.background)
        .ignoresSafeArea()
    }
}

/// The logo with the sky around it, which ends in the color of the window.
private struct AboutBanner: View {
    var body: some View {
        ZStack {
            NightSky()
            if let logo = NSImage(named: "Logo") {
                // The moon and the name are a bit above the middle of the picture.
                Image(nsImage: logo).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 680, height: 453).offset(y: 16)
            }
        }
        .frame(width: 680, height: 280)
        .clipped()
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom).frame(height: 60)
        }
        .accessibilityElement()
        .accessibilityLabel("Gümüşay")
        .accessibilityAddTraits(.isImage)
    }
}

/// On the other pages, so that there is room for them.
private struct AboutHeader: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Gümüşay").font(.title3.bold()).foregroundStyle(Theme.silver)
                Text(L("Sürüm %@", AppInfo.version)).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 30).padding(.bottom, 12)
    }
}

private struct OverviewPage: View {
    @EnvironmentObject private var updater: Updater
    @State private var isCopied = false

    var body: some View {
        VStack(spacing: 14) {
            Text(L("Yapay zekâsı Mac'inizde çalışan müzik stüdyosu")).font(.title3.weight(.medium)).foregroundStyle(Theme.silver)
            VStack(spacing: 5) {
                Text(L("Geliştiren: %@", AppInfo.author)).foregroundStyle(Theme.silver)
                HStack(spacing: 6) {
                    Text(L("Sürüm %@ (%@)", AppInfo.version, AppInfo.build)).textSelection(.enabled)
                    Button { copy() } label: { Image(systemName: isCopied ? "checkmark" : "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .help(L("Sürümü ve bu Mac'in bilgilerini kopyala"))
                        .accessibilityLabel(isCopied ? L("Kopyalandı") : L("Sürümü ve bu Mac'in bilgilerini kopyala"))
                }
                UpdateLine()
            }
            HStack(alignment: .top, spacing: 12) {
                fact("lock.laptopcomputer", L("Müziğiniz sizde kalır"), L("Kayıtlarınız ve projeleriniz bu Mac'ten çıkmaz."))
                fact("chevron.left.forwardslash.chevron.right", L("Kaynak kodu açık"), L("Herkes inceleyebilir, değiştirebilir ve paylaşabilir."))
                fact("infinity", L("Abonelik yok"), L("Hesap açmanız gerekmez, süresi dolmaz."))
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
            HStack(spacing: 18) {
                Link(L("GitHub sayfası"), destination: AppInfo.sourceURL)
                Button(L("Yardım")) { HelpWindow.toggle() }
                Button(L("Sorun bildir…")) { ProblemWindow.toggle() }
            }
            .buttonStyle(.link)
            VStack(spacing: 3) {
                Text(AppInfo.copyright)
                Text(L("Gümüşay özgür yazılımdır ve hiçbir garanti vermez. GNU AGPL 3.0 koşullarıyla değiştirebilir ve dağıtabilirsiniz."))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.top, 14).padding(.bottom, 16).padding(.horizontal, 20)
    }

    private func fact(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Theme.silver).frame(height: 24).accessibilityHidden(true)
            Text(title).font(.callout.weight(.semibold))
            Text(text).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .frame(height: 104, alignment: .top)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    /// What somebody who helps asks for first.
    private func copy() {
        let report = Session.shared.problemReport
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Gümüşay \(report.version) (\(AppInfo.build)), macOS \(report.system), \(report.machine), \(report.memory) GB", forType: .string)
        isCopied = true
    }
}

/// If this version is the newest one, as far as known.
private struct UpdateLine: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        HStack(spacing: 8) {
            switch updater.phase {
            case .upToDate:
                Label(L("Gümüşay güncel"), systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            case .available:
                Label(L("Yeni sürüm: %@", updater.release?.version.description ?? ""), systemImage: "arrow.down.circle.fill").foregroundStyle(Theme.loop)
                Button(L("Güncelle…")) { UpdateWindow.show() }
            case .checking, .downloading, .installing:
                ProgressView().controlSize(.small)
                Button(L("Göster")) { UpdateWindow.show() }
            case .idle, .failed:
                Button(L("Güncellemeleri denetle…")) { updater.checkNow() }
            }
        }
        .font(.callout).controlSize(.small).frame(height: 20)
    }
}

/// A list on the left, and what is chosen in it on the right.
private struct AboutList<Item: Identifiable, Row: View, Detail: View>: View {
    let items: [Item]
    @Binding var chosen: Item.ID?
    @ViewBuilder let row: (Item) -> Row
    @ViewBuilder let detail: (Item) -> Detail

    var body: some View {
        let shown = items.first { $0.id == chosen } ?? items.first
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(items) { item in
                        Button { chosen = item.id } label: {
                            row(item)
                                .padding(.vertical, 5).padding(.horizontal, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(item.id == shown?.id ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item.id == shown?.id ? .isSelected : [])
                    }
                }
                .padding(8)
            }
            .frame(width: 220)
            .background(Theme.panel)
            Divider()
            if let shown { detail(shown).id(shown.id).frame(maxWidth: .infinity, maxHeight: .infinity) } else { Spacer() }
        }
    }
}

private struct NewsPage: View {
    @ObservedObject var state: AboutState

    var body: some View {
        AboutList(items: state.history.entries, chosen: $state.chosenRelease) { entry in
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.version.description).fontWeight(.semibold).monospacedDigit()
                if let title = entry.title { Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
            }
        } detail: { entry in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(entry.title ?? L("Sürüm %@", entry.version.description)).font(.title3.bold()).foregroundStyle(Theme.silver)
                    ForEach(Array(entry.blocks.enumerated()), id: \.offset) { HelpBlock(block: $0.element) }
                }
                .textSelection(.enabled)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct PrivacyPage: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                part("lock.laptopcomputer", L("Sizde kalanlar"),
                     L("Kayıtlar, projeler ve yazdıklarınız yalnızca bu Mac'tedir. Stem ayırma, parça yazma, söz yazma ve asistan da burada çalışır. Gümüşay kullanımınızı ölçmez, reklam göstermez ve hesap istemez."))
                part("network", L("İnternete ne zaman bağlanır"),
                     L("Günde bir kez GitHub'a en yeni sürümü sorar; sizin veya projeleriniz hakkında bir bilgi göndermez.")) {
                    Toggle(L("Yeni sürümleri günde bir kez denetle"), isOn: $updater.automaticChecks)
                }
                part("arrow.down.circle", L("Modeller"),
                     L("Bir yapay zekâ modelini ancak siz onaylayınca indirir: Hugging Face'ten, sesten notaya çeviren modeli GitHub'dan. Her sunucu gibi onlar da internet adresinizi görür. İndikten sonra model internetsiz çalışır."))
                part("ladybug", L("Sorun bildirimi"),
                     L("Raporu gönderilmeden önce görürsünüz. Onu siz, kendi GitHub hesabınızla gönderirsiniz."))
                part("puzzlepiece.extension", L("Eklentiler"),
                     L("Kurduğunuz AU ve VST3 eklentileri başkalarının yazılımıdır ve internete kendileri bağlanabilir. Bunun için yapımcılarının açıklamasına bakın."))
                part("mic", L("Mikrofon"),
                     L("Mikrofonu yalnızca kayıt yaparken, kendinizi dinlerken ve akort ederken kullanır. İzni Sistem Ayarları'nda geri alabilirsiniz."))
                part("folder", L("Bu Mac'teki yeri"),
                     L("Modeller, şablonlar ve kurtarma kayıtları Gümüşay'ın klasöründedir. Projeler sizin kaydettiğiniz yerdedir.")) {
                    Button(L("Klasörü Finder'da göster")) {
                        let folder = URL.applicationSupportDirectory.appending(path: "Gumusay")
                        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(folder)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func part(_ symbol: String, _ title: String, _ text: String, @ViewBuilder below: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.silver).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                below()
            }
        }
    }
}

private struct CreditsPage: View {
    @ObservedObject var state: AboutState

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                Text(L("Gümüşay bu projelerin emeği üzerinde duruyor. Hepsine teşekkürler.")).foregroundStyle(.secondary)
                ForEach(state.credits.sections) { section in
                    Text(title(section)).font(.headline).foregroundStyle(Theme.silver).padding(.top, 10)
                    ForEach(Array(section.entries.enumerated()), id: \.offset) { row($0.element) }
                }
                Divider().padding(.vertical, 6)
                Link(L("Fikir aldığı projeler"), destination: AppInfo.sourceURL.appending(path: "blob/main/docs/REFERENCES.md"))
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(_ entry: Credits.Entry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(HelpBlock.styled(entry.name))
                // The list is in English.
                if !AboutState.isTurkish, !entry.detail.isEmpty {
                    Text(HelpBlock.styled(entry.detail)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(HelpBlock.styled(entry.license)).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing).frame(width: 170, alignment: .trailing)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func title(_ section: Credits.Section) -> String {
        switch section.title {
        case "Copied code": L("Başka projelerden kod")
        case "Recordings that networks were trained with": L("Ağların eğitildiği kayıtlar")
        case "Audio engine": L("Ses motoru")
        case "Sheet music": L("Nota kâğıdı")
        case "AI service": L("Yapay zekâ servisi")
        case "Models": L("Modeller (siz indirince)")
        default: section.title
        }
    }
}

private struct LicensesPage: View {
    @ObservedObject var state: AboutState

    var body: some View {
        AboutList(items: state.licenses.entries, chosen: Binding { state.chosenLicense } set: { state.chosenLicense = $0 ?? 0 }) { entry in
            Text(entry.name).fontWeight(entry.id == 0 ? .semibold : .regular)
        } detail: { entry in
            LongText(text: entry.text)
        }
    }
}

/// SwiftUI needs seconds for a text as long as a license.
private struct LongText: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.drawsBackground = false
            view.textContainerInset = NSSize(width: 12, height: 14)
            view.font = .monospacedSystemFont(ofSize: 10.5, weight: .regular)
            view.textColor = .labelColor
            view.string = text
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
        view.scroll(.zero)
    }
}
