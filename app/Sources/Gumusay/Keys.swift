// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// Many commands have a key without ⌘, such as R for recording. Where text is
/// typed, those keys belong to the text; and the arrows belong to the notes, or
/// to the window in front, if they are not over the tracks.
@MainActor
enum KeyGuard {
    private static var monitor: Any?

    static func start() {
        monitor = monitor ?? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { takes(event) } ? nil : event
        }
    }

    /// Gives the key to what has the keyboard, past the menus.
    private static func takes(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]), let window = event.window, let responder = window.firstResponder else { return false }
        // Return, enter, escape and tab do something in the window of the text.
        if let text = responder as? NSText, text.isEditable, ![36, 76, 53, 48].contains(event.keyCode) {
            text.keyDown(with: event)
            return true
        }
        // Return is a command too, but not where a cell was reached with the arrows.
        if let cells = responder as? BeatCellsView, cells.hasCursor, [36, 76].contains(event.keyCode) {
            cells.keyDown(with: event)
            return true
        }
        guard event.modifierFlags.isDisjoint(with: .option), [.leftArrow, .rightArrow, .upArrow, .downArrow].contains(event.specialKey) else { return false }
        let isMain = window.identifier?.rawValue.hasPrefix(AppDelegate.mainWindow) == true
        if isMain, window.attachedSheet == nil, NSApp.modalWindow == nil, !(responder is PianoRollView), !(responder is BeatCellsView) { return false }
        responder.keyDown(with: event)
        return true
    }
}

extension View {
    /// What VoiceOver calls something that only shows a picture; the mouse
    /// shows it too.
    func named(_ name: String) -> some View { help(name).accessibilityLabel(name) }
}

extension Session {
    /// Goes to the next clip; `adding` keeps the others chosen.
    func step(_ step: ClipStep, adding: Bool = false) {
        guard let id = project.clip(step, from: selection, at: playback.position) else { return NSSound.beep() }
        selection = adding ? selection.union([id]) : [id]
        clipToShow = id
        // VoiceOver says where it is.
        if let clip = project.clip(id), let row = project.trackIndex(ofClip: id) {
            AccessibilityNotification.Announcement("\(project.tracks[row].name), \(Timecode.text(clip.start))").post()
        }
    }

    /// Of the tracks of the selected clips: all of them, or none if all are.
    func toggleMuteOfTracks() {
        let ids = tracksForFolder, all = project.tracks.filter { ids.contains($0.id) }.allSatisfy(\.mute)
        change(whileRecording: true) { project in for id in ids { project.update(track: id) { $0.mute = !all } } }
    }

    func toggleSoloOfTracks() {
        let ids = tracksForFolder, all = project.tracks.filter { ids.contains($0.id) }.allSatisfy(\.solo)
        change(whileRecording: true) { project in for id in ids { project.update(track: id) { $0.solo = !all } } }
    }
}

/// The arrow keys, in the menu of the clips.
struct StepItems: View {
    @ObservedObject var session: Session

    var body: some View {
        Group {
            Button(L("Önceki klip")) { session.step(.earlier) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button(L("Sonraki klip")) { session.step(.later) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button(L("Üst kanaldaki klip")) { session.step(.above) }.keyboardShortcut(.upArrow, modifiers: [])
            Button(L("Alt kanaldaki klip")) { session.step(.below) }.keyboardShortcut(.downArrow, modifiers: [])
            Divider()
            Button(L("Önceki klibi de seç")) { session.step(.earlier, adding: true) }.keyboardShortcut(.leftArrow, modifiers: .shift)
            Button(L("Sonraki klibi de seç")) { session.step(.later, adding: true) }.keyboardShortcut(.rightArrow, modifiers: .shift)
            Button(L("Üsttekini de seç")) { session.step(.above, adding: true) }.keyboardShortcut(.upArrow, modifiers: .shift)
            Button(L("Alttakini de seç")) { session.step(.below, adding: true) }.keyboardShortcut(.downArrow, modifiers: .shift)
        }
        .disabled(session.project.clips.isEmpty || session.isNaming || session.showsTempo)
    }
}
