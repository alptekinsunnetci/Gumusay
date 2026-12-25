// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore

/// Drives an update and publishes how far it is. Unless turned off in
/// Settings it looks for a new version once a day by itself.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Phase: Equatable {
        case idle, checking, upToDate, available, installing
        case downloading(Double)
        case failed(String)
    }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var release: Release?
    @Published var automaticChecks: Bool {
        didSet { UserDefaults.standard.set(automaticChecks, forKey: Keys.automatic) }
    }

    private enum Keys {
        static let automatic = "checkForUpdates"
        static let lastCheck = "lastUpdateCheck"
        static let skipped = "skippedUpdateVersion"
    }

    private static let day: TimeInterval = 24 * 60 * 60
    private let client = UpdateClient()
    private let installer = UpdateInstaller()
    private var download: Task<Void, Never>?

    private init() {
        automaticChecks = UserDefaults.standard.object(forKey: Keys.automatic) as? Bool ?? true
    }

    /// Called once at launch: cleans up, then checks whenever a day passed.
    func start() {
        installer.removeLeftovers()
        Task {
            try? await Task.sleep(for: .seconds(5))
            while true {
                let last = UserDefaults.standard.object(forKey: Keys.lastCheck) as? Date ?? .distantPast
                if automaticChecks, !isBusy, phase != .available, Date.now.timeIntervalSince(last) >= Self.day {
                    await check(byUser: false)
                }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    private var isBusy: Bool {
        switch phase {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    func checkNow() {
        UpdateWindow.show()
        if !isBusy { Task { await check(byUser: true) } }
    }

    private func check(byUser: Bool) async {
        phase = .checking
        do {
            let latest = try await client.latest()
            UserDefaults.standard.set(Date.now, forKey: Keys.lastCheck)
            guard let current = AppVersion(AppInfo.version), current < latest.version else {
                phase = .upToDate
                return
            }
            release = latest
            phase = .available
            if byUser || UserDefaults.standard.string(forKey: Keys.skipped) != latest.version.description {
                UpdateWindow.show()
            }
        } catch {
            // Without a network the daily check stays quiet and tries again.
            phase = byUser ? .failed(error.localizedDescription) : .idle
        }
    }

    func skipThisVersion() {
        UserDefaults.standard.set(release?.version.description, forKey: Keys.skipped)
        UpdateWindow.close()
    }

    /// Downloads, checks and installs the new version, then restarts.
    func install() {
        guard let release, phase == .available, Session.shared.confirmClosing() else { return }
        var answered = Session.shared.project
        phase = .downloading(0)
        download = Task {
            do {
                try installer.checkInstallable()
                let folder = try UpdateDownloadFolder()
                defer { folder.remove() }
                let image = try await client.download(release, to: folder.url) { fraction in
                    Task { @MainActor in
                        if case .downloading = self.phase { self.phase = .downloading(fraction) }
                    }
                }
                try Task.checkCancellation()
                // The work went on during the download. What is recorded, tried or
                // computed now is not ended by an update.
                while Session.shared.isBusy { try await Task.sleep(for: .seconds(0.5)) }
                guard Session.shared.confirmClosing(answered: answered) else {
                    phase = .available
                    return
                }
                answered = Session.shared.project
                phase = .installing
                let installer = installer
                let old = try await Task.detached {
                    try installer.install(try installer.prepare(image: image, version: release.version))
                }.value
                try installer.relaunchAfterExit(removing: old)
                // Asks once more if something was changed since then. If that is
                // answered with "Cancel", the new version starts with the next
                // time that the app is quit.
                phase = .idle
                AppDelegate.answered = answered
                NSApp.terminate(nil)
                AppDelegate.answered = nil
            } catch {
                let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
                phase = cancelled ? .available : .failed(error.localizedDescription)
            }
        }
    }

    func cancelDownload() { download?.cancel() }
}
