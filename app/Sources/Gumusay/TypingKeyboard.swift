// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// Takes the keys of the computer before the menus and the views get them,
/// and plays notes with them.
@MainActor
final class TypingMonitor {
    private unowned let session: Session
    private var monitor: Any?
    /// The notes that sound, by the key that is held.
    private var held: [UInt16: Int] = [:]
    var octave = 3

    init(session: Session) {
        self.session = session
        // Another app gets the key when it is let go.
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.letGo() }
        }
    }

    var isOn = false {
        didSet {
            letGo()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard isOn else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.takes(event) ?? false } ? nil : event
            }
        }
    }

    private func letGo() {
        for pitch in held.values { session.engine.playKey(pitch, velocity: 0) }
        held = [:]
    }

    /// Whether the event was for the keyboard.
    private func takes(_ event: NSEvent) -> Bool {
        if event.type == .keyUp {
            guard let pitch = held.removeValue(forKey: event.keyCode) else { return false }
            session.engine.playKey(pitch, velocity: 0)
            return true
        }
        // Text, questions, the windows of plug-ins and commands keep theirs.
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]), NSApp.modalWindow == nil,
              let window = event.window, window.identifier?.rawValue.hasPrefix(AppDelegate.mainWindow) == true, window.attachedSheet == nil,
              !(window.firstResponder is NSText), let action = TypingKeyboard.action(ofKey: event.keyCode, octave: octave) else { return false }
        if event.isARepeat { return true }
        switch action {
        case .note(let pitch):
            held[event.keyCode] = pitch
            session.engine.playKey(pitch, velocity: 100)
        case .lower: session.moveTypingOctave(by: -1)
        case .higher: session.moveTypingOctave(by: 1)
        }
        return true
    }
}

/// How the keys play only what fits the song.
struct EasyKeysItems: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(L("Tuşların çaldığı"), selection: $session.easyKeys.notes) {
            Text(L("Kendi notaları")).tag(EasyKeys.Notes.all)
            Text(L("Yalnız şarkının tonundakiler")).tag(EasyKeys.Notes.key)
            Text(L("Beyaz tuşlarda şarkının gamı")).tag(EasyKeys.Notes.white)
            Text(L("Yalnız o an çalan akorunkiler")).tag(EasyKeys.Notes.chord)
        }
        Picker(L("Gam"), selection: $session.easyKeys.scale) {
            Text(L("Şarkının gamı")).tag(EasyKeys.Scale.song)
            Text(L("Pentatonik")).tag(EasyKeys.Scale.pentatonic)
            Text(L("Blues gamı")).tag(EasyKeys.Scale.blues)
        }
        .disabled(session.easyKeys.notes == .all || session.project.intonation != nil)
        Picker(L("Tek tuşla"), selection: $session.easyKeys.chords) {
            Text(L("Bir nota")).tag(EasyKeys.Chords.none)
            Text(L("Beşli (power chord)")).tag(EasyKeys.Chords.fifth)
            Text(L("Üç sesli akor")).tag(EasyKeys.Chords.triad)
            Text(L("Yedili akor")).tag(EasyKeys.Chords.seventh)
        }
        Toggle(L("Altına bas sesi ekle"), isOn: $session.easyKeys.bass)
        Divider()
        Picker(L("Basılı tutulan notalar"), selection: $session.keyArpeggio.pattern) {
            Text(L("Uzun çalınsın")).tag(KeyArpeggio.Pattern.none)
            Text(L("Yukarı doğru sırayla")).tag(KeyArpeggio.Pattern.up)
            Text(L("Aşağı doğru sırayla")).tag(KeyArpeggio.Pattern.down)
            Text(L("Yukarı ve aşağı sırayla")).tag(KeyArpeggio.Pattern.upAndDown)
            Text(L("Hep birlikte, tekrar tekrar")).tag(KeyArpeggio.Pattern.together)
        }
        Group {
            Picker(L("Arpejin hızı"), selection: $session.keyArpeggio.speed) {
                ForEach(KeyArpeggio.steps.indices, id: \.self) { Text(verbatim: KeyArpeggio.steps[$0].name).tag($0) }
            }
            Toggle(L("Tuşlar bırakılınca da sürsün"), isOn: $session.keyArpeggio.holds)
        }
        .disabled(session.keyArpeggio.pattern == .none)
        Divider()
        Button(L("Tuşlar kendi notalarını çalsın")) {
            session.easyKeys = EasyKeys()
            session.keyArpeggio.pattern = .none
        }
        .disabled(!session.easyKeys.isOn && session.keyArpeggio.pattern == .none)
    }
}

/// What the white keys of one octave play.
private struct KeyCaps: View {
    let session: Session

    var body: some View {
        let letters = session.isTyping ? ["A", "S", "D", "F", "G", "H", "J"] : ["C", "D", "E", "F", "G", "A", "B"]
        let lowest = session.isTyping ? 12 * (session.typingOctave + 2) : 60
        HStack(spacing: 10) {
            ForEach(Array(zip(letters, [0, 2, 4, 5, 7, 9, 11])), id: \.0) { letter, step in
                let name = lowest + step < 128 ? session.easyKeys.name(ofKey: lowest + step, in: session.keySong) : ""
                HStack(spacing: 4) {
                    Text(verbatim: letter).font(.caption2.bold()).foregroundStyle(.secondary)
                        .frame(width: 16, height: 16).background(Theme.line, in: RoundedRectangle(cornerRadius: 3))
                    Text(verbatim: name)
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(letter): \(name)")
            }
        }
    }
}

/// Says what the keys do while they play notes.
struct TypingBar: View {
    @EnvironmentObject private var session: Session

    var body: some View {
        let played = session.played
        // On a MIDI keyboard one plays without a word, unless its keys play
        // other notes than usual.
        if session.isTyping || session.changesKeys && !session.keyboards.isEmpty && !played.isEmpty {
            HStack(spacing: 14) {
                Image(systemName: "pianokeys").foregroundStyle(Theme.loop)
                Menu(L("Kolay çalma")) { EasyKeysItems(session: session) }
                    .menuStyle(.borderlessButton).fixedSize().foregroundStyle(session.changesKeys ? Theme.loop : .primary)
                if played.isEmpty {
                    Text(L("Çalmak için bir enstrüman kanalını R ile seçin"))
                } else {
                    Text(L("Çalınan: %@", played.joined(separator: ", "))).lineLimit(1)
                }
                if session.playsEasily {
                    KeyCaps(session: session)
                    if session.project.key == nil, session.project.intonation == nil {
                        Text(L("Şarkının tonu bilinmiyor, do majör sayılıyor")).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else if session.isTyping {
                    Text(L("A'dan başlayan sıra beyaz, üstündeki sıra siyah tuşlar")).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if session.isTyping {
                    Button { session.moveTypingOctave(by: -1) } label: { Image(systemName: "minus") }.named(L("Bir oktav aşağı (Z)"))
                    Text(L("Oktav %ld", session.typingOctave)).monospacedDigit().fixedSize()
                    Button { session.moveTypingOctave(by: 1) } label: { Image(systemName: "plus") }.named(L("Bir oktav yukarı (X)"))
                }
            }
            .font(.callout)
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Theme.panel)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        }
    }
}
