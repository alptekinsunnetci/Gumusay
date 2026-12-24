// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// A command in the menus with the keys that call it.
struct Shortcut: Hashable {
    let menu, title, keys: String

    /// All that are in the menus now: so the list is always right.
    @MainActor static func all(in main: NSMenu? = NSApp.mainMenu) -> [Shortcut] {
        func items(of menu: NSMenu, in name: String) -> [Shortcut] {
            menu.update()
            return menu.items.flatMap { item -> [Shortcut] in
                if let submenu = item.submenu { return items(of: submenu, in: name) }
                // Those that macOS adds for another state of the keys are no commands of their own.
                guard !item.keyEquivalent.isEmpty, !item.isAlternate, !item.isHidden, !item.title.isEmpty else { return [] }
                return [Shortcut(menu: name, title: item.title, keys: text(item.keyEquivalent, item.keyEquivalentModifierMask))]
            }
        }
        // The first menu has the name of the app.
        return (main?.items ?? []).flatMap { item in item.submenu.map { items(of: $0, in: item.title.isEmpty ? $0.title : item.title) } ?? [] }
    }

    /// The command with this name, such as ["File", "Save"]; the menus only
    /// tell which one of two with the same name. Nil if there is none now.
    @MainActor static func command(_ path: [String], in main: NSMenu? = NSApp.mainMenu) -> NSMenuItem? {
        var found: (item: NSMenuItem, same: Int)?
        func look(in menu: NSMenu, below names: [String]) {
            menu.update()
            for item in menu.items {
                if let submenu = item.submenu {
                    look(in: submenu, below: names + [item.title])
                } else if item.title == path.last, !item.isHidden, !item.isAlternate {
                    let same = names.count { path.contains($0) }
                    if same > found?.same ?? -1 { found = (item, same) }
                }
            }
        }
        if let main { look(in: main, below: []) }
        return found?.item
    }

    /// "⇧⌘S", in the order of macOS.
    static func text(_ key: String, _ modifiers: NSEvent.ModifierFlags) -> String {
        let signs: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let names: [Character: String] = [
            " ": L("Boşluk"), "\r": "↩", "\u{3}": "⌤", "\t": "⇥", "\u{8}": "⌫", "\u{7f}": "⌫", "\u{1b}": "⎋",
            "\u{f700}": "↑", "\u{f701}": "↓", "\u{f702}": "←", "\u{f703}": "→", "\u{f728}": "⌦",
        ]
        // A capital letter means shift.
        var modifiers = modifiers
        if key.count == 1, key != key.lowercased() { modifiers.insert(.shift) }
        return signs.filter { modifiers.contains($0.0) }.map(\.1).joined() + (key.first.flatMap { names[$0] } ?? key.uppercased())
    }

    /// Keys that call two commands: of those only one works.
    static func doubles(_ all: [Shortcut]) -> [String] {
        Dictionary(grouping: all, by: \.keys).filter { $0.value.count > 1 }.map { "\($0.key): \($0.value.map(\.title).joined(separator: ", "))" }.sorted()
    }

    /// What the mouse and the arrows do besides, which no menu tells.
    static var others: [Shortcut] {
        let time = L("Zaman çizgisi"), notes = L("Piano roll"), mix = L("Mikser ve ayarlar")
        return [
            Shortcut(menu: time, title: L("Klipleri tek tek seç"), keys: L("⇧ tıkla")),
            Shortcut(menu: time, title: L("Izgaraya yaslamadan taşı"), keys: L("⌘ sürükle")),
            Shortcut(menu: time, title: L("Sesi uzat veya kısalt"), keys: L("⌥ sağ kenarı sürükle")),
            Shortcut(menu: time, title: L("Otomasyon noktasını sil"), keys: L("Çift tıkla")),
            Shortcut(menu: notes, title: L("Notaları yarım ses taşı"), keys: "↑ ↓"),
            Shortcut(menu: notes, title: L("Notaları bir oktav taşı"), keys: "⇧↑ ⇧↓"),
            Shortcut(menu: notes, title: L("Notaları ızgara adımıyla taşı"), keys: "← →"),
            Shortcut(menu: notes, title: L("Piano roll'u kapat"), keys: "⎋"),
            Shortcut(menu: mix, title: L("Ayarı ilk değerine döndür"), keys: L("Değere çift tıkla")),
        ]
    }
}

/// All keys on one page, to look something up or to print it.
@MainActor
enum ShortcutsWindow {
    private static let panel = SidePanel()

    static func toggle() {
        panel.toggle(L("Klavye kısayolları"), at: { NSPoint(x: $0.midX - $1.width / 2, y: $0.maxY - 60) }, resizes: true) {
            ShortcutsPanel(all: Shortcut.all() + Shortcut.others)
        }
    }
}

private struct ShortcutsPanel: View {
    let all: [Shortcut]
    @State private var wanted = ""

    var body: some View {
        let found = wanted.isEmpty ? all : all.filter { "\($0.menu) \($0.title) \($0.keys)".localizedStandardContains(wanted) }
        let menus = found.reduce(into: [String]()) { if $0.last != $1.menu { $0.append($1.menu) } }
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Ara"), text: $wanted).textFieldStyle(.plain)
            }
            .padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(menus, id: \.self) { menu in
                        Text(menu).font(.headline).foregroundStyle(Theme.silver).padding(.top, 10)
                        ForEach(found.filter { $0.menu == menu }, id: \.self) { shortcut in
                            HStack {
                                Text(shortcut.title)
                                Spacer(minLength: 16)
                                Text(shortcut.keys).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    if found.isEmpty { Text(L("Böyle bir kısayol yok.")).foregroundStyle(.secondary).padding(.top, 20).frame(maxWidth: .infinity) }
                }
                .padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
        .frame(minWidth: 360, idealWidth: 440, maxWidth: .infinity, minHeight: 260, idealHeight: 540, maxHeight: .infinity)
        .background(Theme.panel)
    }
}
