// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A recording that is still running, as the recovery copy remembers it.
public struct Take: Codable, Equatable, Sendable {
    public let track: UUID
    public let path: String
    public let start: Double
    /// If it goes round and round.
    public var loop: Loop?
    /// If only what is played there counts.
    public var part: Loop?

    public init(track: UUID, path: String, start: Double) {
        (self.track, self.path, self.start) = (track, path, start)
    }
}

/// A WAV file gets its length when it is closed. After a crash the sound is
/// there, but the file says that it is empty.
public enum WavRepair {
    /// Writes the lengths into the header. False if this is no WAV file with
    /// sound in it.
    @discardableResult
    public static func repair(_ file: URL) throws -> Bool {
        let handle = try FileHandle(forUpdating: file)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()

        func number(at offset: UInt64, bytes: Int) throws -> UInt64 {
            try handle.seek(toOffset: offset)
            guard let data = try handle.read(upToCount: bytes), data.count == bytes else { return 0 }
            return data.reversed().reduce(0) { $0 << 8 | UInt64($1) }
        }
        func text(at offset: UInt64) throws -> String {
            try handle.seek(toOffset: offset)
            return String(decoding: try handle.read(upToCount: 4) ?? Data(), as: UTF8.self)
        }
        func write(_ value: UInt64, at offset: UInt64) throws {
            try handle.seek(toOffset: offset)
            try handle.write(contentsOf: withUnsafeBytes(of: UInt32(min(value, UInt64(UInt32.max - 1))).littleEndian) { Data($0) })
        }

        guard size > 44, try text(at: 0) == "RIFF", try text(at: 8) == "WAVE" else { return false }
        var position: UInt64 = 12
        var frame: UInt64 = 1 // bytes of all channels at one moment
        while position + 8 < size {
            let name = try text(at: position)
            let start = position + 8
            if name == "data" { // the last part of a recording
                let length = (size - start) / frame * frame
                guard length > 0 else { return false }
                try write(length, at: position + 4)
                try write(size - 8, at: 4)
                return true
            }
            if name == "fmt " { frame = max(1, try number(at: start + 12, bytes: 2)) }
            let length = try number(at: position + 4, bytes: 4)
            position = start + length + length % 2
        }
        return false
    }
}
