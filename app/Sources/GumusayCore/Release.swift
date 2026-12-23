// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

public enum UpdateError: LocalizedError, Equatable {
    case badFeed
    case http(Int)
    case missingAsset(String)
    case badChecksum
    case untrustedAddress(String)
    case badImage(String)
    case wrongApp(String)
    case notInstallable(String)

    public var errorDescription: String? {
        switch self {
        case .badFeed: return L("Sürüm bilgisi okunamadı.")
        case .http(let code): return L("Sunucu %ld yanıtını verdi.", code)
        case .missingAsset(let name): return L("Sürümde %@ dosyası yok.", name)
        case .badChecksum: return L("İndirilen dosyanın sağlaması tutmuyor; dosya kurulmadı.")
        case .untrustedAddress(let url): return L("Beklenmeyen indirme adresi: %@", url)
        case .badImage(let text): return L("Disk görüntüsü açılamadı: %@", text)
        case .wrongApp(let text): return L("İndirilen uygulama doğrulanamadı: %@", text)
        case .notInstallable(let text): return text
        }
    }
}

/// The newest release, as GitHub's "latest release" API describes it.
public struct Release: Sendable, Equatable {
    public struct Asset: Sendable, Equatable {
        public let name: String
        public let size: Int64
        public let url: URL
        /// The SHA-256 GitHub computed on upload, in lower-case hex.
        public let sha256: String?
    }

    public let version: AppVersion
    public let notes: String
    public let publishedAt: Date?
    public let image: Asset
    public let checksums: Asset

    public static let checksumsName = "SHA256SUMS.txt"
    public static func imageName(_ version: AppVersion) -> String { "Gumusay-\(version).dmg" }

    public static func parse(_ data: Data) throws -> Release {
        struct Raw: Decodable {
            struct Asset: Decodable {
                let name: String
                let size: Int64
                let browser_download_url: URL
                let digest: String?
            }
            let tag_name: String
            let body: String?
            let published_at: String?
            let assets: [Asset]
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data), let version = AppVersion(raw.tag_name) else {
            throw UpdateError.badFeed
        }
        func asset(_ name: String) throws -> Asset {
            guard let found = raw.assets.first(where: { $0.name == name }) else {
                throw UpdateError.missingAsset(name)
            }
            var sha: String?
            if let digest = found.digest, digest.hasPrefix("sha256:") {
                sha = digest.dropFirst("sha256:".count).lowercased()
            }
            return Asset(name: name, size: found.size, url: found.browser_download_url, sha256: sha)
        }
        return Release(
            version: version,
            notes: raw.body ?? "",
            publishedAt: raw.published_at.flatMap { ISO8601DateFormatter().date(from: $0) },
            image: try asset(imageName(version)),
            checksums: try asset(checksumsName)
        )
    }

    /// A release of which only the tag is known. Its files have fixed names.
    public static func named(_ tag: String, at releases: URL) throws -> Release {
        guard let version = AppVersion(tag) else { throw UpdateError.badFeed }
        let files = releases.appending(path: "download").appending(path: tag)
        func asset(_ name: String) -> Asset { Asset(name: name, size: 0, url: files.appending(path: name), sha256: nil) }
        return Release(version: version, notes: "", publishedAt: nil, image: asset(imageName(version)), checksums: asset(checksumsName))
    }

    /// The checksum of a file in the output of `shasum -a 256`.
    public static func checksum(of name: String, in text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard fields.count == 2 else { continue }
            let file = fields[1].drop { $0 == " " || $0 == "*" }
            if file == name, fields[0].count == 64, fields[0].allSatisfy(\.isHexDigit) {
                return fields[0].lowercased()
            }
        }
        return nil
    }
}
