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

/// Says what the keys do while they play notes.
struct TypingBar: View {
    @EnvironmentObject private var session: Session

    var body: some View {
        if session.isTyping {
            HStack(spacing: 14) {
                Image(systemName: "pianokeys").foregroundStyle(Theme.loop)
                let played = session.played
                if played.isEmpty {
                    Text(L("Çalmak için bir enstrüman kanalını R ile seçin"))
                } else {
                    Text(L("Çalınan: %@", played.joined(separator: ", "))).lineLimit(1)
                }
                Text(L("A'dan başlayan sıra beyaz, üstündeki sıra siyah tuşlar")).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button { session.moveTypingOctave(by: -1) } label: { Image(systemName: "minus") }.named(L("Bir oktav aşağı (Z)"))
                Text(L("Oktav %ld", session.typingOctave)).monospacedDigit()
                Button { session.moveTypingOctave(by: 1) } label: { Image(systemName: "plus") }.named(L("Bir oktav yukarı (X)"))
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
