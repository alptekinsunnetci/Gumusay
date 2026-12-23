// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

struct GumusayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Gümüşay", id: "main") {
            WelcomeView()
                .environmentObject(Updater.shared)
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L("Güncellemeleri denetle…")) { Updater.shared.checkNow() }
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
    func applicationDidFinishLaunching(_ notification: Notification) {
        Updater.shared.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
