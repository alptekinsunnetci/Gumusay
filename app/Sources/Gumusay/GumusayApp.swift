// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

struct GumusayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Gümüşay", id: "main") {
            ArrangeView()
                .environmentObject(Session.shared)
                .preferredColorScheme(.dark)
                .frame(minWidth: 860, minHeight: 480)
        }
        .defaultSize(width: 1180, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L("Güncellemeleri denetle…")) { Updater.shared.checkNow() }
            }
            CommandGroup(replacing: .newItem) {
                Button(L("Ses dosyası ekle…")) { Session.shared.chooseFiles() }.keyboardShortcut("i")
                Button(L("Dışa aktar…")) { Session.shared.export() }.keyboardShortcut("e")
            }
            CommandMenu(L("Çalma")) {
                Button(L("Çal / Durdur")) { Session.shared.togglePlay() }.keyboardShortcut(.space, modifiers: [])
                Button(L("Başa dön")) { Session.shared.seek(0) }.keyboardShortcut(.return, modifiers: [])
            }
            CommandGroup(replacing: .help) {
                Link(L("Kaynak kodu"), destination: AppInfo.sourceURL)
            }
        }
        Settings {
            SettingsView().environmentObject(Updater.shared)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set when the question about the open project was already asked.
    static var mayQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Session.shared.add(CommandLineTool.filesToOpen(CommandLine.arguments))
        if CommandLine.arguments.contains("--play") { Session.shared.togglePlay() }
        if let song = Session.shared.tracks.first, let model = CommandLineTool.split(CommandLine.arguments) {
            if let model { StemSplitter.shared.split(song, with: model, download: false) } else { StemSplitter.shared.asking = song }
        }
        Updater.shared.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppDelegate.mayQuit || Session.shared.confirmClosing() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        StemSplitter.shared.cancel()
        Session.shared.close()
    }
}
