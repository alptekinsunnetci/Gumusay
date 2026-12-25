// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import SwiftUI

/// A small window that stays above the main one, which keeps the keyboard. It
/// moves with the main window and does not cover other programs.
@MainActor
final class SidePanel: NSObject, NSWindowDelegate {
    private var window: NSPanel?
    private var closed: () -> Void = {}
    private var left: () -> Void = {}

    var isOpen: Bool { window != nil }

    /// Opens it, or closes it if it is open. `place` gives the upper left
    /// corner from the frame of the main window and the size of this one.
    /// `left` is called when it is closed or another window gets the keyboard.
    func toggle(_ title: String, at place: (NSRect, NSSize) -> NSPoint, resizes: Bool = false, closed: @escaping () -> Void = {}, left: @escaping () -> Void = {}, content: () -> some View) {
        if let window { return window.close() }
        let host = NSHostingView(rootView: content().preferredColorScheme(.dark))
        let new = NSPanel(contentRect: .zero, styleMask: resizes ? [.titled, .closable, .utilityWindow, .resizable] : [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        new.contentView = host
        new.setContentSize(host.fittingSize)
        new.title = title
        new.appearance = NSAppearance(named: .darkAqua)
        new.becomesKeyOnlyIfNeeded = true
        new.hidesOnDeactivate = false
        new.isReleasedWhenClosed = false
        new.delegate = self
        // While another program is in front, no window is the main one.
        let main = NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
        new.setFrameTopLeftPoint(place(main?.frame ?? NSScreen.main?.visibleFrame ?? .zero, new.frame.size))
        window = new
        (self.closed, self.left) = (closed, left)
        if let main { main.addChildWindow(new, ordered: .above) } else { new.orderFront(nil) }
        // It would choose its first text field by itself, and the keys of the
        // main window would seem to belong to that.
        new.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak new] in if let new, !new.isKeyWindow { new.makeFirstResponder(nil) } }
    }

    /// Nobody writes in it anymore, or its text field would go on taking the
    /// keys of the main window.
    func windowDidResignKey(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        left()
    }

    /// Nothing goes on in it while nobody looks.
    func windowWillClose(_ notification: Notification) {
        guard let window else { return }
        window.parent?.removeChildWindow(window)
        window.contentView = nil
        self.window = nil
        left()
        closed()
        (closed, left) = ({}, {})
    }
}
