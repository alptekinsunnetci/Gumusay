// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class StemTests: XCTestCase {
    private var folder: URL!
    private var store: StemStore { StemStore(folder: folder) }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// A stand-in for the service: a shell script that gets its arguments.
    private func job(_ script: String, download: Bool = false) throws -> ServiceJob {
        let service = folder.appending(path: "service")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: service)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: service.path)
        return ServiceJob(
            song: folder.appending(path: "şarkı.wav"), model: .six, store: store, output: folder.appending(path: "out"),
            download: download, service: service)
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [ServiceProgress] = []
        func add(_ progress: ServiceProgress) { lock.withLock { entries.append(progress) } }
        var all: [ServiceProgress] { lock.withLock { entries } }
    }

    func testMessages() {
        XCTAssertEqual(ServiceJob.Message(line: #"{"event":"downloading","fraction":0.25}"#), .progress(.downloading(0.25)))
        XCTAssertEqual(ServiceJob.Message(line: #"{"event":"separating","fraction":1}"#), .progress(.working(1)))
        XCTAssertEqual(ServiceJob.Message(line: #"{"event":"listening","fraction":0.5}"#), .progress(.working(0.5)))
        XCTAssertEqual(ServiceJob.Message(line: #"{"event":"finished","seconds":2.5,"stems":["bass"]}"#), .finished)
        XCTAssertEqual(ServiceJob.Message(line: #"{"event":"failed","message":"no"}"#), .failed(.failed("no")))
        XCTAssertEqual(ServiceJob.Message(line: #"{"event":"unreadable"}"#), .failed(.unreadable))
        XCTAssertNil(ServiceJob.Message(line: "something a library prints"))
        XCTAssertNil(ServiceJob.Message(line: #"{"event":"new in a later version"}"#))
    }

    func testReportsProgress() async throws {
        let log = Log()
        try await job("""
        echo '{"event":"separating","fraction":0}'
        echo 'a library says something'
        echo '{"event":"separating","fraction":0.5}'
        echo '{"event":"finished","stems":[]}'
        """).run(log.add)
        XCTAssertEqual(log.all, [.working(0), .working(0.5)])
    }

    func testDownloadsOnlyWithConsent() async throws {
        let echo = #"echo "$@" > "$(dirname "$0")/arguments"; echo '{"event":"finished"}'"#
        let arguments = folder.appending(path: "arguments")
        try await job(echo).run { _ in }
        XCTAssertFalse(try String(contentsOf: arguments, encoding: .utf8).contains("--download"))
        try await job(echo, download: true).run { _ in }
        XCTAssertTrue(try String(contentsOf: arguments, encoding: .utf8).contains("--download"))
    }

    func testFailures() async throws {
        do {
            try await job(#"echo '{"event":"failed","message":"no space"}'; exit 1"#).run { _ in }
            XCTFail("a failure was not reported")
        } catch { XCTAssertEqual(error as? ServiceError, .failed("no space")) }
        do {
            try await job("kill -9 $$").run { _ in }
            XCTFail("a crash was not reported")
        } catch { XCTAssertEqual(error as? ServiceError, .crashed(9)) }
        do {
            // The result does not count if the process then fails.
            try await job(#"echo '{"event":"finished"}'; exit 3"#).run { _ in }
            XCTFail("a crash at the end was not reported")
        } catch { XCTAssertEqual(error as? ServiceError, .crashed(3)) }
    }

    func testCancelling() async throws {
        let job = try job("echo '{\"event\":\"separating\",\"fraction\":0}'; exec sleep 30")
        let started = expectation(description: "started")
        let task = Task { try await job.run { _ in started.fulfill() } }
        await fulfillment(of: [started], timeout: 10)
        let begin = Date()
        task.cancel()
        do {
            try await task.value
            XCTFail("it went on")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertLessThan(Date().timeIntervalSince(begin), 5)
    }

    func testStore() throws {
        XCTAssertFalse(store.isDownloaded(.six))
        try FileManager.default.createDirectory(at: store.models, withIntermediateDirectories: true)
        try Data().write(to: store.models.appending(path: "htdemucs_6s.safetensors"))
        XCTAssertFalse(store.isDownloaded(.six), "the configuration is missing")
        try Data().write(to: store.models.appending(path: "htdemucs_6s_config.json"))
        XCTAssertTrue(store.isDownloaded(.six))
        XCTAssertFalse(store.isDownloaded(.four))
        try store.delete(.six)
        XCTAssertFalse(store.isDownloaded(.six))

        let song = folder.appending(path: "song.wav")
        try Data("a".utf8).write(to: song)
        let first = try store.folder(for: song, model: .six)
        XCTAssertNotEqual(first, try store.folder(for: song, model: .four))
        try Data("b".utf8).write(to: song)
        XCTAssertNotEqual(first, try store.folder(for: song, model: .six), "the file has changed")

        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)
        for name in ["other", "vocals", "bass"] { try Data().write(to: first.appending(path: name + ".wav")) }
        XCTAssertEqual(store.stems(in: first).map(\.stem), [.vocals, .bass, .other])
    }
}
