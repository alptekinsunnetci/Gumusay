// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// The chains that were kept, and the one that was copied from a track.
@MainActor
final class ChainShelf: ObservableObject {
    static let shared = ChainShelf()
    private let store = ChainStore(file: .applicationSupportDirectory.appending(path: "Gumusay/Chains.json"))
    @Published private(set) var own: [EffectChain]
    @Published var copied: EffectChain?

    private init() { own = store.all }

    func save(_ chain: EffectChain) throws {
        try store.save(chain)
        own = store.all
    }

    func remove(_ chain: EffectChain) throws {
        try store.remove(chain.name)
        own = store.all
    }
}

extension Session {
    /// The effects of a track with the settings that they have now.
    private func chain(of id: UUID, named name: String = "") -> EffectChain? {
        engine.withEffectStates(project).strips.first { $0.id == id }.map { EffectChain(name: name, of: $0) }
    }

    /// Puts it in place of the effects that are there.
    func setChain(_ chain: EffectChain, of id: UUID) {
        guard !isRecording else { return NSSound.beep() }
        // So that going back, and a chain that does not load, bring the effects
        // back as they were set.
        keepEffectStates()
        var new = project
        new.setChain(chain, of: id)
        let failed = tryOut(new)
        if !failed.isEmpty { return errorMessage = L("Şunlar yüklenemedi: %@", failed.joined(separator: ", ")) }
        change { $0 = engine.withEffectStates(new) }
    }

    func copyChain(of id: UUID) { ChainShelf.shared.copied = chain(of: id) }

    /// Asks for a name and keeps the effects of a track.
    func askChain(of id: UUID) {
        guard let strip = project.strips.first(where: { $0.id == id }) else { return }
        let alert = NSAlert(), field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.messageText = L("Zincirin adı")
        alert.informativeText = L("Efektler, sıraları ve ayarları saklanır; her projede kullanabilirsiniz. Aynı adlı zincirin yerine geçer.")
        field.stringValue = strip.name
        alert.accessoryView = field
        alert.addButton(withTitle: L("Sakla"))
        alert.addButton(withTitle: L("İptal"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let chain = chain(of: id, named: name) else { return }
        do { try ChainShelf.shared.save(chain) } catch { errorMessage = error.localizedDescription }
    }

    func forget(_ chain: EffectChain) {
        do { try ChainShelf.shared.remove(chain) } catch { errorMessage = error.localizedDescription }
    }
}

/// The part of the effect menu with whole chains.
struct ChainItems: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var shelf = ChainShelf.shared
    let strip: Project.Track

    var body: some View {
        let kind = EffectChain.Kind(of: strip)
        Menu(L("Hazır zincirler")) {
            // What suits the track is there at once.
            if let kind {
                Section(kind.name) { chains(kind.chains) }
                Divider()
            }
            ForEach(EffectChain.Kind.allCases.filter { $0 != kind }) { other in
                Menu(other.name) { chains(other.chains) }
            }
            if !shelf.own.isEmpty {
                Section(L("Benim zincirlerim")) { chains(shelf.own) }
            }
            Divider()
            Button(L("Bu efektleri sakla…")) { session.askChain(of: strip.id) }.disabled(strip.effects.isEmpty)
            if !shelf.own.isEmpty {
                Menu(L("Sakladığım zinciri sil")) {
                    ForEach(shelf.own) { chain in Button(chain.name, role: .destructive) { session.forget(chain) } }
                }
            }
        }
        Button(L("Efektleri kopyala")) { session.copyChain(of: strip.id) }.disabled(strip.effects.isEmpty)
        Button(L("Efektleri yapıştır")) { if let chain = shelf.copied { session.setChain(chain, of: strip.id) } }.disabled(shelf.copied == nil)
    }

    private func chains(_ chains: [EffectChain]) -> some View {
        ForEach(chains) { chain in
            Button(chain.name) { session.setChain(chain, of: strip.id) }
                .help(chain.effects.map(\.name).joined(separator: " → "))
        }
    }
}
