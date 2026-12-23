// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import AVFoundation
import GumusayCore

/// The permission of macOS to record. It covers every audio input, not only
/// the microphone of the Mac.
enum Microphone {
    @MainActor
    static func ask() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: break
        }
        let alert = NSAlert()
        alert.messageText = L("Gümüşay'ın mikrofona erişimi kapalı")
        alert.informativeText = L("Kayıt yapmak için Sistem Ayarları > Gizlilik ve Güvenlik > Mikrofon bölümünde Gümüşay'a izin verin.")
        alert.addButton(withTitle: L("Sistem Ayarları'nı aç"))
        alert.addButton(withTitle: L("İptal"))
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
        return false
    }
}
