// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import Security

/// Takes the new app out of a downloaded disk image, checks it and puts it
/// in the place of the installed one.
public struct UpdateInstaller: Sendable {
    let app: URL
    let bundleID: String

    /// The folder a prepared update waits in. It is next to the app, so
    /// that swapping the two is a rename on one volume.
    private static let stagingPrefix = ".Gumusay-update-"

    public init(app: URL = Bundle.main.bundleURL, bundleID: String = Bundle.main.bundleIdentifier ?? "") {
        self.app = app
        self.bundleID = bundleID
    }

    private var folder: URL { app.deletingLastPathComponent() }

    /// Says before the download why an update could not be installed.
    public func checkInstallable() throws {
        guard app.pathExtension == "app" else {
            throw UpdateError.notInstallable(L("Gümüşay bir uygulama paketinden çalışmıyor; güncellenemez."))
        }
        if app.path.contains("/AppTranslocation/") || app.path.hasPrefix("/Volumes/") {
            throw UpdateError.notInstallable(L("Önce Gümüşay'ı Uygulamalar klasörüne taşıyın, sonra yeniden deneyin."))
        }
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            throw UpdateError.notInstallable(L("%@ klasörüne yazma izniniz yok.", folder.path))
        }
    }

    /// Removes what an interrupted update left behind.
    public func removeLeftovers() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(Self.stagingPrefix) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }

    /// Copies the app out of the image and checks it. Returns the copy.
    public func prepare(image: URL, version: AppVersion) throws -> URL {
        try checkInstallable()
        let staging = folder.appending(path: Self.stagingPrefix + UUID().uuidString)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        do {
            let mount = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: mount) }
            try run("/usr/bin/hdiutil", [
                "attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, image.path,
            ])
            defer { try? run("/usr/bin/hdiutil", ["detach", "-force", mount.path]) }

            let copy = staging.appending(path: "Gumusay.app")
            try run("/usr/bin/ditto", ["--noqtn", mount.appending(path: "Gumusay.app").path, copy.path])
            try verify(copy, version: version)
            return copy
        } catch {
            try? FileManager.default.removeItem(at: staging)
            throw error
        }
    }

    /// Swaps the prepared copy with the installed app. Returns the folder
    /// that now holds the old app, to be removed after quitting.
    public func install(_ copy: URL) throws -> URL {
        if renamex_np(copy.path, app.path, UInt32(RENAME_SWAP)) != 0 {
            // Volumes other than APFS cannot swap: move the old app aside first.
            let old = copy.deletingLastPathComponent().appending(path: "old.app")
            try FileManager.default.moveItem(at: app, to: old)
            do {
                try FileManager.default.moveItem(at: copy, to: app)
            } catch {
                try? FileManager.default.moveItem(at: old, to: app)
                throw error
            }
        }
        return copy.deletingLastPathComponent()
    }

    /// Starts a helper that waits until this process has ended, removes the
    /// old app and opens the new one.
    public func relaunchAfterExit(removing old: URL) throws {
        let script = #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.1; done; /bin/rm -rf "$2"; exec /usr/bin/open "$3""#
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script, "gumusay-relaunch", String(getpid()), old.path, app.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    // MARK: - Checks

    func verify(_ copy: URL, version: AppVersion) throws {
        let plist = copy.appending(path: "Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw UpdateError.wrongApp("Info.plist")
        }
        guard info["CFBundleIdentifier"] as? String == bundleID else {
            throw UpdateError.wrongApp("CFBundleIdentifier")
        }
        guard let text = info["CFBundleShortVersionString"] as? String, AppVersion(text) == version else {
            throw UpdateError.wrongApp("CFBundleShortVersionString")
        }
        // The new one would be in place of the old one and not start.
        if let least = info["LSMinimumSystemVersion"] as? String, !Self.isEnough(ProcessInfo.processInfo.operatingSystemVersion, for: least) {
            throw UpdateError.notInstallable(L("Gümüşay %@ için macOS %@ veya daha yenisi gerekiyor.", version.description, least))
        }
        let team = try Self.checkSignature(copy)
        // Once Gümüşay is signed with a Developer ID, only that team's apps
        // may replace it. The ad-hoc signature of today has no team.
        if let current = try? Self.checkSignature(app), current != team {
            throw UpdateError.wrongApp("Team ID")
        }
    }

    /// Whether a version of macOS is at least the one that is written there.
    static func isEnough(_ system: OperatingSystemVersion, for least: String) -> Bool {
        let wanted = least.split(separator: ".").map { Int($0) ?? 0 }
        return ![system.majorVersion, system.minorVersion, system.patchVersion].lexicographicallyPrecedes(wanted + Array(repeating: 0, count: max(0, 3 - wanted.count)))
    }

    /// Fails unless the signature is intact; returns the team, if it has one.
    @discardableResult
    static func checkSignature(_ app: URL) throws -> String? {
        var code: SecStaticCode?
        var status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        if status == errSecSuccess, let code {
            let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
            status = SecStaticCodeCheckValidity(code, flags, nil)
            if status == errSecSuccess {
                var info: CFDictionary?
                SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
            }
        }
        let text = SecCopyErrorMessageString(status, nil) as String? ?? String(status)
        throw UpdateError.wrongApp(text)
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let errors = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.badImage(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
