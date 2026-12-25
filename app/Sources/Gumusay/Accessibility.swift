// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// A part of a drawing, such as a note, that VoiceOver can read and press.
final class DrawnElement: NSAccessibilityElement {
    /// Where it is on the screen now.
    var place: () -> NSRect = { .zero }
    var press: () -> Void = {}

    override func accessibilityFrame() -> NSRect { place() }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}

extension View {
    /// For a window with nothing to cancel: Escape closes it as well.
    func closes(withEscape close: @escaping () -> Void) -> some View {
        background { Button(L("Kapat"), action: close).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }
}

enum PanText {
    /// "30% left"
    static func text(_ pan: Double) -> String {
        let percent = Int((abs(pan) * 100).rounded())
        return percent == 0 ? L("Ortada") : pan < 0 ? L("Yüzde %ld sol", percent) : L("Yüzde %ld sağ", percent)
    }
}

extension Session {
    /// The clip with notes that is selected, if it is only one.
    var selectedNotesClip: UUID? { selection.count == 1 ? selection.first { project.clip($0)?.hasNotes == true } : nil }

    /// The loop goes around the selected clips.
    func loopSelection() {
        let clips = project.clips.filter { selection.contains($0.id) }
        guard let start = clips.map(\.start).min(), let end = clips.map(\.end).max(), end - start >= Loop.shortest else { return NSSound.beep() }
        setLoop(Loop(start: start, end: end))
    }

    /// Lets the selected clip begin or end softly, up to or from the playhead.
    func fadeAtPlayhead(_ edge: TimelineMath.TrimEdge) {
        let time = playback.position
        guard let id = selectedAudioClip, let clip = project.clip(id), clip.start < time, time < clip.end else {
            errorMessage = L("Önce çalma çizgisini seçili klibin içine getirin.")
            return
        }
        fade(id, edge, to: time)
    }

    /// A track is chosen by its name. What is selected belongs to others.
    func choose(track id: UUID) {
        if !selection.isEmpty { selection = [] }
        if editedClip != nil, trackInHand != id { edit(nil) }
        chosenTrack = id
    }
}
