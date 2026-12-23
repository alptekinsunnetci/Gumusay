// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import CryptoKit
import Foundation

/// Asks GitHub for the newest release and downloads it.
public struct UpdateClient: Sendable {
    public static let gitHubFeed = URL(string: "https://api.github.com/repos/alptekinsunnetci/Gumusay/releases/latest")!
    static let releases = URL(string: "https://github.com/alptekinsunnetci/Gumusay/releases")!
    public static let releasesPage = releases.appending(path: "latest")

    let feed: URL

    /// GUMUSAY_UPDATE_FEED names another feed, but only one on this Mac:
    /// the update test of the build serves a pretended release that way.
    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let text = environment["GUMUSAY_UPDATE_FEED"], let url = URL(string: text), Self.isLocal(url) {
            feed = url
        } else {
            feed = Self.gitHubFeed
        }
    }

    static func isLocal(_ url: URL) -> Bool { url.scheme == "http" && url.host() == "127.0.0.1" }

    func isTrusted(_ url: URL) -> Bool {
        if Self.isLocal(feed) { return Self.isLocal(url) }
        return url.scheme == "https" && url.host() == "github.com"
            && url.path().hasPrefix("/alptekinsunnetci/Gumusay/releases/download/")
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Gumusay", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func get(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request(url))
        try Self.check(response)
        return data
    }

    static func check(_ response: URLResponse?) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw UpdateError.http(code) }
    }

    public func latest() async throws -> Release {
        let release: Release
        do {
            release = try Release.parse(try await get(feed))
        } catch UpdateError.http(let code) where [403, 429].contains(code) && feed == Self.gitHubFeed {
            // GitHub answers 60 questions an hour for each internet address,
            // and many people can share one.
            release = try await latestFromPage()
        }
        for asset in [release.image, release.checksums] where !isTrusted(asset.url) {
            throw UpdateError.untrustedAddress(asset.url.absoluteString)
        }
        return release
    }

    /// The page of the newest release has its tag in the address.
    func latestFromPage() async throws -> Release {
        let (_, response) = try await URLSession.shared.data(for: request(Self.releasesPage))
        try Self.check(response)
        return try Release.named(response.url?.lastPathComponent ?? "", at: Self.releases)
    }

    /// Downloads the disk image into a folder and compares it with the
    /// checksum in SHA256SUMS.txt and the one GitHub computed itself.
    public func download(
        _ release: Release, to folder: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let sums = String(decoding: try await get(release.checksums.url), as: UTF8.self)
        guard let expected = Release.checksum(of: release.image.name, in: sums),
              release.image.sha256 == nil || release.image.sha256 == expected else {
            throw UpdateError.badChecksum
        }
        let target = folder.appending(path: release.image.name)
        try await Downloader(target: target, progress: progress).run(request(release.image.url))
        guard try Self.sha256(of: target) == expected else {
            try? FileManager.default.removeItem(at: target)
            throw UpdateError.badChecksum
        }
        return target
    }

    public static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// One download with progress. The async methods of URLSession do not
/// report progress, hence the delegate.
private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let target: URL
    private let progress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?
    private var moveError: Error?

    init(target: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.target = target
        self.progress = progress
    }

    func run(_ request: URLRequest) async throws {
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData written: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite total: Int64
    ) {
        if total > 0 { progress(Double(totalBytesWritten) / Double(total)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            try UpdateClient.check(downloadTask.response)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: location, to: target)
        } catch {
            moveError = error
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = moveError ?? error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
        continuation = nil
    }
}
