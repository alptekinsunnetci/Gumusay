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
    /// Only asked for when somebody reads it: a drawing can have thousands.
    var label: (() -> String)?
    var value: (() -> Any?)?

    override func accessibilityLabel() -> String? { label?() ?? super.accessibilityLabel() }
    override func accessibilityValue() -> Any? { value.map { $0() } ?? super.accessibilityValue() }
    override func accessibilityFrame() -> NSRect { place() }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}

extension NSView {
    /// Where a part of the view is on the screen, as far as it can be seen in
    /// `area`.
    func placeOnScreen(_ rect: CGRect, in area: CGRect) -> NSRect {
        let seen = rect.intersection(area)
        return seen.isNull ? .zero : NSAccessibility.screenRect(fromView: self, rect: seen)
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

    /// Lets the selected clips begin or end softly, up to or from the playhead.
    func fadeAtPlayhead(_ edge: TimelineMath.TrimEdge) {
        let time = playback.position
        let clips = project.clips.filter { selection.contains($0.id) && !$0.hasNotes && $0.start < time && time < $0.end }
        guard !clips.isEmpty else {
            errorMessage = L("Önce çalma çizgisini seçili klibin içine getirin.")
            return
        }
        change { project in for clip in clips { project.fadeClip(clip.id, edge, to: time) } }
    }

    /// A track is chosen by its name. What is selected belongs to others.
    func choose(track id: UUID) {
        if !selection.isEmpty { selection = [] }
        if editedClip != nil, trackInHand != id { edit(nil) }
        chosenTrack = id
    }
}
