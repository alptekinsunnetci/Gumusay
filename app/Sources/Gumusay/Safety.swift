// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import AVFoundation
import GumusayCore
import GumusayEngine
import os

/// Something that takes long and that the user can stop.
final class Job: Sendable {
    private let stopped = OSAllocatedUnfairLock(initialState: false)
    var isStopped: Bool { stopped.withLock { $0 } }
    func stop() { stopped.withLock { $0 = true } }
    func check() throws { if isStopped { throw CancellationError() } }
}

/// Tells whether a file is still the one that was read.
struct FileState: Equatable {
    private let size: Int?, changed: Date?
    init(_ file: URL) {
        let values = try? URL(filePath: file.path).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        (size, changed) = (values?.fileSize, values?.contentModificationDate)
    }
}

extension NSAlert {
    /// Escape means the button that changes nothing. macOS only knows an
    /// English "Cancel".
    @MainActor
    func addCancelButton(_ title: String = L("İptal")) { addButton(withTitle: title).keyEquivalent = "\u{1b}" }

    /// Asks before something that cannot be undone.
    @MainActor
    static func confirms(_ question: String, _ text: String, _ button: String, cancel: String = L("İptal")) -> Bool {
        let alert = NSAlert()
        (alert.messageText, alert.informativeText) = (question, text)
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addCancelButton(cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// Says how far a mix is, and stops it. The engine works on the main thread,
/// so meanwhile nothing else can be used.
@MainActor
final class MixPanel {
    private let begun = Date.now
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 104), styleMask: [.titled], backing: .buffered, defer: true)
    private let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 56, width: 300, height: 16))
    private var session: NSApplication.ModalSession?
    private var isStopped = false

    init() {
        let label = NSTextField(labelWithString: L("Şarkı karıştırılıyor…")), button = NSButton(title: L("Durdur"), target: self, action: #selector(stop))
        panel.title = "Gümüşay"
        label.frame = NSRect(x: 20, y: 76, width: 300, height: 18)
        button.keyEquivalent = "\u{1b}"
        button.frame = NSRect(x: 230, y: 14, width: 94, height: 32)
        (bar.isIndeterminate, bar.minValue, bar.maxValue) = (false, 0, 1)
        bar.setAccessibilityLabel(label.stringValue)
        for view in [label, bar, button] as [NSView] { panel.contentView?.addSubview(view) }
        panel.isReleasedWhenClosed = false
    }

    @objc private func stop() { isStopped = true }

    /// Lets the window live for a moment. False if the user wants it to end.
    func goesOn(_ done: Double) -> Bool {
        // What is done at once needs no window.
        guard Date.now.timeIntervalSince(begun) > 0.6 else { return true }
        bar.doubleValue = done
        if session == nil {
            panel.center()
            session = NSApp.beginModalSession(for: panel)
        }
        if let session { NSApp.runModalSession(session) }
        return !isStopped
    }

    func close() {
        if let session { NSApp.endModalSession(session) }
        session = nil
        panel.orderOut(nil)
    }
}

extension Session {
    /// Says that something did not work, and why if the Mac knows. What the
    /// user has stopped is no error.
    func fail(_ text: String, _ error: Error) {
        if error is CancellationError || (error as? CocoaError)?.code == .userCancelled { return }
        NSLog("\(text) \(error)")
        var reason = (error as? AudioEngineError)?.detail ?? (text.isEmpty ? error.localizedDescription : "")
        if [NSCocoaErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain, AVFoundationErrorDomain].contains((error as NSError).domain) { reason = error.localizedDescription }
        errorMessage = [text, reason].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// What is going on that would have to begin again from the start.
    private var runningWork: String? { StemSplitter.shared.work?.title ?? (exportProgress != nil ? L("Dışa aktarılıyor…") : nil) }

    /// While this is true the app must not quit by itself, nor show another
    /// project.
    var isBusy: Bool { isRecording || isMixing || askingBand != nil || isWorking || runningWork != nil }

    /// Whether something is listened to, written or exported. Only one of them
    /// at a time: they share the progress, the button that stops it, and `job`.
    var isWorking: Bool { exportProgress != nil || balanceProgress != nil || tuning != nil }

    /// What the stop button stops, while there is something.
    var runningJob: Job? { isWorking ? job : nil }

    /// Ends what is listened to, written or exported.
    func stopWork() {
        job.stop()
        videoTask?.cancel()
        filmTask?.cancel()
    }

    /// Before the project is closed. False if the user would rather wait.
    func confirmStopping() -> Bool {
        guard let runningWork else { return true }
        guard NSAlert.confirms(L("Süren iş durdurulsun mu?"), runningWork, L("Durdur"), cancel: L("Sürsün")) else { return false }
        StemSplitter.shared.cancel()
        stopWork()
        return true
    }

    /// Closes the questions about a project that is not open any more.
    func forgetQuestions() {
        (askingSpeech, askingChord, askingBand, askingHeard, askingStretch, askingBalance) = (nil, nil, nil, nil, nil, nil)
        (askingTuning, askingTiming, askingHarmony, askingNoise, askingSilence, askingRide) = (nil, nil, nil, nil, nil, nil)
        (askingBeat, askingOther, askingPlan, askingTone) = (nil, nil, nil, nil)
        (exporting, exportsFilm, showsVersions, showsMakam, showsTranspose) = (false, false, false, false, false)
        (showsSongSheet, showsScore, showsVideo, askingTrainer) = (false, false, false, false)
        (renaming, renamingSection, renamingFolder) = (nil, nil, nil)
        let splitter = StemSplitter.shared
        (splitter.asking, splitter.askingNotes, splitter.askingPart, splitter.askingLyrics) = (nil, nil, nil, nil)
        players = [:]
    }

    /// Of a disk that can be unplugged, or a folder that is emptied by itself.
    /// Not if the project is on the same disk.
    func isFleeting(_ file: URL) -> Bool {
        let path = file.resolvingSymlinksInPath().path
        if ["/private/var/folders/", "/var/folders/", "/private/tmp/", "/tmp/"].contains(where: path.hasPrefix) { return true }
        guard let disk = try? file.resourceValues(forKeys: [.volumeIdentifierKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey]),
              disk.volumeIsRemovable == true || disk.volumeIsEjectable == true || disk.volumeIsLocal == false else { return false }
        return ![URL.homeDirectory, package?.url].compactMap { $0 }.contains { place in
            (try? place.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier?.isEqual(disk.volumeIdentifier) ?? false
        }
    }
}
