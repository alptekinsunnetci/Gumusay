// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class UpdateTests: XCTestCase {
    func testVersionOrder() throws {
        let v = { (text: String) in try XCTUnwrap(AppVersion(text)) }
        XCTAssertLessThan(try v("0.0.9"), try v("0.0.10"))
        XCTAssertLessThan(try v("0.9.9"), try v("1.0"))
        XCTAssertEqual(try v("v1.2"), try v("1.2.0"))
        XCTAssertEqual(try v("v0.0.1").description, "0.0.1")
        for bad in ["", "v", "1..2", "1.2-beta", "+1", "1.2.3.4.5", "1. 2"] {
            XCTAssertNil(AppVersion(bad), bad)
        }
    }

    private func feed(tag: String = "v0.0.2", host: String = "https://github.com", image: String = "Gumusay-0.0.2.dmg") -> Data {
        let base = "\(host)/alptekinsunnetci/Gumusay/releases/download/\(tag)"
        return Data("""
        {"tag_name": "\(tag)", "body": "Notes", "published_at": "2026-12-23T10:00:00Z", "assets": [
          {"name": "\(image)", "size": 10, "browser_download_url": "\(base)/\(image)", "digest": "sha256:ABCD"},
          {"name": "SHA256SUMS.txt", "size": 5, "browser_download_url": "\(base)/SHA256SUMS.txt"}]}
        """.utf8)
    }

    func testReadsRelease() throws {
        let release = try Release.parse(feed())
        XCTAssertEqual(release.version, AppVersion("0.0.2"))
        XCTAssertEqual(release.image.sha256, "abcd")
        XCTAssertNil(release.checksums.sha256)
        XCTAssertNotNil(release.publishedAt)
    }

    func testRejectsBrokenFeeds() {
        XCTAssertThrowsError(try Release.parse(Data("{}".utf8)))
        XCTAssertThrowsError(try Release.parse(feed(tag: "nightly")))
        XCTAssertThrowsError(try Release.parse(feed(image: "Other-0.0.2.dmg"))) {
            XCTAssertEqual($0 as? UpdateError, .missingAsset("Gumusay-0.0.2.dmg"))
        }
    }

    func testChecksumFile() {
        let sum = String(repeating: "aB", count: 32)
        let text = "\(sum)  Gumusay-0.0.2.dmg\nshort  other.dmg\n"
        XCTAssertEqual(Release.checksum(of: "Gumusay-0.0.2.dmg", in: text), sum.lowercased())
        XCTAssertNil(Release.checksum(of: "other.dmg", in: text))
        XCTAssertNil(Release.checksum(of: "0.0.2.dmg", in: text))
    }

    func testOnlyTrustsOurReleases() throws {
        let client = UpdateClient(environment: [:])
        XCTAssertTrue(client.isTrusted(try Release.parse(feed()).image.url))
        XCTAssertFalse(client.isTrusted(try Release.parse(feed(host: "https://example.com")).image.url))
        XCTAssertFalse(client.isTrusted(try Release.parse(feed(host: "http://github.com")).image.url))
        XCTAssertFalse(client.isTrusted(URL(string: "https://github.com/other/Gumusay/releases/download/v1/x.dmg")!))
    }

    func testReleaseByItsTag() throws {
        let release = try Release.named("v0.0.2", at: UpdateClient.releases)
        let feed = try Release.parse(feed())
        XCTAssertEqual([release.image.url, release.checksums.url], [feed.image.url, feed.checksums.url])
        XCTAssertEqual(release.version, feed.version)
        XCTAssertThrowsError(try Release.named("latest", at: UpdateClient.releases), "there is no release yet")
    }

    func testFeedOverrideIsLocalOnly() {
        XCTAssertEqual(UpdateClient(environment: ["GUMUSAY_UPDATE_FEED": "https://example.com/feed"]).feed, UpdateClient.gitHubFeed)
        XCTAssertEqual(UpdateClient(environment: ["GUMUSAY_UPDATE_FEED": "http://127.0.0.1:8000/f.json"]).feed.port, 8000)
    }

    func testInstallSwapsAndKeepsTheOldApp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appending(path: "Gumusay.app")
        let copy = folder.appending(path: ".Gumusay-update-x/Gumusay.app")
        for (url, text) in [(app, "old"), (copy, "new")] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try text.write(to: url.appending(path: "mark"), atomically: true, encoding: .utf8)
        }
        let installer = UpdateInstaller(app: app, bundleID: "x")
        let old = try installer.install(copy)
        XCTAssertEqual(try String(contentsOf: app.appending(path: "mark"), encoding: .utf8), "new")
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path))
        installer.removeLeftovers()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Gumusay.app"])
    }

    func testRejectsUnsignedOrForeignApps() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: app) }
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "a.b", "CFBundleShortVersionString": "1.0"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        let version = try XCTUnwrap(AppVersion("1.0"))
        for id in ["other.id", "a.b"] { // wrong app; right app without a signature
            XCTAssertThrowsError(try UpdateInstaller(app: app, bundleID: id).verify(app, version: version))
        }
    }

    func testNeedsNewerSystem() {
        let system = OperatingSystemVersion(majorVersion: 15, minorVersion: 4, patchVersion: 1)
        for (least, isEnough) in [("15", true), ("15.0", true), ("15.4.1", true), ("14.9", true), ("15.4.2", false), ("15.5", false), ("26.0", false)] {
            XCTAssertEqual(UpdateInstaller.isEnough(system, for: least), isEnough, least)
        }
    }
}
