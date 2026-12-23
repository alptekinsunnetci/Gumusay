// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AudioToolbox
import Foundation

/// Reads and writes audio files in the form a model wants.
enum Sound {
    private static func check(_ status: OSStatus, _ what: String) throws {
        if status != noErr { throw Problem("\(what) the file: \(status)") }
    }

    private static func format(rate: Double, channels: UInt32) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4 * channels, mFramesPerPacket: 1, mBytesPerFrame: 4 * channels, mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
    }

    /// The whole file at the given rate, each frame of it through `mix`.
    private static func read(_ url: URL, rate: Double, _ mix: (UnsafeBufferPointer<Float>.SubSequence, inout [Float]) -> Void) throws -> [Float] {
        var opened: ExtAudioFileRef?
        try check(ExtAudioFileOpenURL(url as CFURL, &opened), "reading")
        guard let file = opened else { throw Problem("reading the file") }
        defer { ExtAudioFileDispose(file) }
        var own = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: own))
        try check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &own), "reading")
        let channels = Int(own.mChannelsPerFrame)
        var wanted = format(rate: rate, channels: own.mChannelsPerFrame)
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &wanted), "reading")

        let count = 65536
        var block = [Float](repeating: 0, count: count * channels), samples: [Float] = []
        while true {
            var frames = UInt32(count)
            try block.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: UInt32(channels), mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
                try check(ExtAudioFileRead(file, &frames, &list), "reading")
            }
            if frames == 0 { return samples }
            block.withUnsafeBufferPointer { buffer in
                for frame in 0..<Int(frames) { mix(buffer[frame * channels..<(frame + 1) * channels], &samples) }
            }
        }
    }

    static func mono(_ url: URL, rate: Double) throws -> [Float] {
        try read(url, rate: rate) { $1.append($0.reduce(0, +) / Float($0.count)) }
    }

    /// The left and the right channel in turn.
    static func stereo(_ url: URL, rate: Double) throws -> [Float] {
        try read(url, rate: rate) { $1.append($0.first!); $1.append($0.count > 1 ? $0[$0.startIndex + 1] : $0.first!) }
    }

    /// Writes a WAV file in floating point, with two channels.
    static func write(_ samples: [Float], rate: Double, to url: URL) throws {
        var form = format(rate: rate, channels: 2)
        var created: ExtAudioFileRef?
        try check(ExtAudioFileCreateWithURL(url as CFURL, kAudioFileWAVEType, &form, nil, AudioFileFlags.eraseFile.rawValue, &created), "writing")
        guard let file = created else { throw Problem("writing the file") }
        var samples = samples
        let status = samples.withUnsafeMutableBytes { bytes in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
            return ExtAudioFileWrite(file, UInt32(bytes.count / 8), &list)
        }
        let closed = ExtAudioFileDispose(file)
        try check(status, "writing")
        try check(closed, "writing")
    }
}
