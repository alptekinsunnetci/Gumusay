// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// The help: README in the language of the app, with its commands as buttons.
@MainActor
enum HelpWindow {
    private static let panel = SidePanel()
    fileprivate static let state = HelpState()

    static func toggle() { open(closes: true) }

    /// With what `words` finds.
    static func toggle(about words: String) {
        state.wanted = state.guide.search(about: words)
        state.chosen = state.found.first?.id
        open(closes: false)
    }

    fileprivate static func show(_ topic: Guide.Topic) {
        state.wanted = ""
        state.chosen = topic.id
        open(closes: false)
    }

    private static func open(closes: Bool) {
        if panel.isOpen, !closes { return }
        panel.toggle(L("Gümüşay Yardım"), at: { NSPoint(x: $0.midX - $1.width / 2, y: $0.maxY - 60) }, resizes: true) { HelpPanel(state: state) }
    }
}

@MainActor
private final class HelpState: ObservableObject {
    @Published var wanted = ""
    @Published var chosen: Int?

    let guide: Guide = {
        let file = Bundle.main.preferredLocalizations.first == "tr" ? "README.tr" : "README"
        let text = Bundle.main.url(forResource: file, withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return Guide(readme: text ?? "")
    }()

    var found: [Guide.Topic] { guide.search(wanted) }
}

/// The search field in the Help menu of macOS finds the topics too.
final class HelpSearch: NSObject, NSUserInterfaceItemSearching {
    static let shared = HelpSearch()

    func searchForItems(withSearch words: String, resultLimit limit: Int, matchedItemHandler: @escaping ([Any]) -> Void) {
        DispatchQueue.main.async {
            matchedItemHandler(HelpWindow.state.guide.search(words).prefix(limit).map { $0.id as NSNumber })
        }
    }

    func localizedTitles(forItem item: Any) -> [String] {
        MainActor.assumeIsolated { Self.topic(item).map { [$0.title] } ?? [] }
    }

    func performAction(forItem item: Any) {
        MainActor.assumeIsolated { if let topic = Self.topic(item) { HelpWindow.show(topic) } }
    }

    @MainActor private static func topic(_ item: Any) -> Guide.Topic? {
        guard let id = (item as? NSNumber)?.intValue else { return nil }
        return HelpWindow.state.guide.topics.first { $0.id == id }
    }
}

private struct HelpPanel: View {
    @ObservedObject var state: HelpState

    var body: some View {
        let found = state.found
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L("Ara"), text: $state.wanted).textFieldStyle(.plain)
                        .onSubmit { state.chosen = state.found.first?.id }
                }
                .padding(10)
                Divider()
                ScrollView { HelpList(state: state, topics: found).padding(8) }
            }
            .frame(width: 230)
            .background(Theme.panel)
            Divider()
            if let topic = found.first(where: { $0.id == state.chosen }) ?? found.first {
                HelpPage(state: state, topic: topic).id(topic.id)
            } else {
                Text(L("Yardımda bu sözler geçmiyor.")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 620, idealWidth: 780, maxWidth: .infinity, minHeight: 320, idealHeight: 560, maxHeight: .infinity)
        .background(Theme.background)
    }
}

private struct HelpList: View {
    @ObservedObject var state: HelpState
    let topics: [Guide.Topic]

    var body: some View {
        let shown = topics.first { $0.id == state.chosen } ?? topics.first
        LazyVStack(alignment: .leading, spacing: 1) {
            ForEach(topics) { topic in
                let isChapter = topic.title == topic.chapter
                Button { state.chosen = topic.id } label: {
                    Text(topic.title)
                        .fontWeight(isChapter ? .semibold : .regular)
                        .padding(.vertical, 4).padding(.trailing, 6)
                        // Among what was found, the order is another one.
                        .padding(.leading, isChapter || !state.wanted.isEmpty ? 6 : 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(topic.id == shown?.id ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(topic.id == shown?.id ? .isSelected : [])
            }
        }
    }
}

private struct HelpPage: View {
    @ObservedObject var state: HelpState
    let topic: Guide.Topic
    @State private var refused = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(topic.title).font(.title2.bold()).foregroundStyle(Theme.silver)
                ForEach(Array(topic.blocks.enumerated()), id: \.offset) { HelpBlock(block: $0.element) }
                let names = topic.names.filter { Shortcut.command($0) != nil }
                if !names.isEmpty {
                    Divider().padding(.vertical, 4)
                    Text(L("Buradan aç")).font(.headline)
                    ForEach(names, id: \.self) { name in
                        Button(name.last ?? "") { run(name) }
                    }
                    if refused { Text(L("Bu komut şu an kullanılamıyor. Önce bir klip veya kanal seçmeniz gerekebilir.")).foregroundStyle(.secondary) }
                }
            }
            .textSelection(.enabled)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.openURL, OpenURLAction { url in
            // To another topic, or to the documents on GitHub.
            guard let anchor = url.fragment(percentEncoded: false), let other = state.guide.topics.first(where: { $0.anchor == anchor }) else { return .systemAction }
            state.wanted = ""
            state.chosen = other.id
            return .handled
        })
    }

    private func run(_ name: [String]) {
        guard let item = Shortcut.command(name), item.isEnabled, let menu = item.menu else { return refused = true }
        refused = false
        menu.performActionForItem(at: menu.index(of: item))
    }
}

/// A piece of the help or of the release notes.
struct HelpBlock: View {
    let block: Guide.Block

    var body: some View {
        switch block {
        case .text(let words):
            Text(Self.styled(words)).lineSpacing(3)
        case .item(let mark, let words):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(mark).foregroundStyle(.secondary)
                Text(Self.styled(words)).lineSpacing(3)
            }
        case .code(let words):
            Text(words).font(.system(.body, design: .monospaced)).padding(8).background(Theme.panel, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    static func styled(_ words: String) -> AttributedString {
        let base = AppInfo.sourceURL.appendingPathComponent("blob/main/README.md")
        return (try? AttributedString(markdown: words, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace), baseURL: base)) ?? AttributedString(words)
    }
}
