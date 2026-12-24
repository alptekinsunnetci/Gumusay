// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AudioToolbox
import Foundation

/// Writes a mix as the file that leaves the app.
public enum SoundFile {
    /// The raw value is the extension.
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        /// 24 bits.
        case wav
        /// AAC with 256 kbit/s.
        case m4a

        public var id: String { rawValue }
    }

    /// The source has two channels. The file appears when it is complete.
    public static func export(_ mix: URL, to file: URL, as format: Format, target: Mastering.Target?, progress: (Double) throws -> Void = { _ in }) throws -> Mastering.Result {
        let rate = try open(mix).rate
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let new = folder.appending(path: file.lastPathComponent)
        let writer = try Writer(new, format: format, rate: rate)
        let result: Mastering.Result
        do {
            result = try Mastering.master({ try read(mix, $0) }, rate: rate, target: target, progress: progress, write: writer.write)
        } catch {
            try? writer.close()
            throw error
        }
        try writer.close()
        if FileManager.default.fileExists(atPath: file.path) {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: new)
        } else {
            try FileManager.default.moveItem(at: new, to: file)
        }
        return result
    }

    /// What is in a file with two channels.
    public static func listen(to file: URL) throws -> TrackSound {
        var listener = TrackSound.Listener(rate: try open(file).rate)
        try read(file) { listener.add($0) }
        return listener.sound
    }

    /// When the last sound in a file with two channels ends, in seconds; nil if
    /// there is none that anyone could hear.
    public static func end(of file: URL) throws -> Double? {
        let rate = try open(file).rate
        var place = 0, last: Int?
        try read(file) { samples in
            if let index = samples.lastIndex(where: { abs($0) > 1e-5 }) { last = place + index / 2 + 1 }
            place += samples.count / 2
        }
        return last.map { Double($0) / rate }
    }

    // MARK: Reading

    private static func check(_ status: OSStatus) throws {
        if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    private static func client(rate: Double) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
    }

    /// Closes the file when nobody has it any more.
    private final class Handle {
        let file: ExtAudioFileRef
        let rate: Double
        private var closed = false

        init(_ file: ExtAudioFileRef, rate: Double) { (self.file, self.rate) = (file, rate) }

        func close() throws {
            if !closed {
                closed = true
                try SoundFile.check(ExtAudioFileDispose(file))
            }
        }

        deinit { try? close() }
    }

    private static func open(_ url: URL) throws -> Handle {
        var opened: ExtAudioFileRef?
        try check(ExtAudioFileOpenURL(url as CFURL, &opened))
        guard let file = opened else { throw CocoaError(.fileReadUnknown) }
        var own = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: own))
        let status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &own)
        let handle = Handle(file, rate: own.mSampleRate)
        try check(status)
        guard own.mChannelsPerFrame == 2 else { throw CocoaError(.fileReadCorruptFile) }
        var wanted = client(rate: own.mSampleRate)
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &wanted))
        return handle
    }

    private static func read(_ url: URL, _ block: (UnsafeBufferPointer<Float>) throws -> Void) throws {
        let handle = try open(url), count = 16384
        var samples = [Float](repeating: 0, count: 2 * count)
        while true {
            var frames = UInt32(count)
            try samples.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
                try check(ExtAudioFileRead(handle.file, &frames, &list))
            }
            if frames == 0 { return }
            try samples.withUnsafeBufferPointer { try block(UnsafeBufferPointer(rebasing: $0[..<(2 * Int(frames))])) }
        }
    }

    // MARK: Writing

    private final class Writer {
        private let handle: Handle

        init(_ url: URL, format: Format, rate: Double) throws {
            var form: AudioStreamBasicDescription, type = kAudioFileWAVEType
            switch format {
            case .wav:
                form = AudioStreamBasicDescription(
                    mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                    mBytesPerPacket: 6, mFramesPerPacket: 1, mBytesPerFrame: 6, mChannelsPerFrame: 2, mBitsPerChannel: 24, mReserved: 0)
            case .m4a:
                // The encoder goes up to 48 kHz.
                form = AudioStreamBasicDescription()
                form.mSampleRate = rate <= 48000 ? rate : rate.truncatingRemainder(dividingBy: 44100) == 0 ? 44100 : 48000
                (form.mFormatID, form.mChannelsPerFrame) = (kAudioFormatMPEG4AAC, 2)
                type = kAudioFileM4AType
            }
            var created: ExtAudioFileRef?
            try SoundFile.check(ExtAudioFileCreateWithURL(url as CFURL, type, &form, nil, AudioFileFlags.eraseFile.rawValue, &created))
            guard let file = created else { throw CocoaError(.fileWriteUnknown) }
            handle = Handle(file, rate: rate)
            var sound = SoundFile.client(rate: rate)
            try SoundFile.check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout.size(ofValue: sound)), &sound))
            if format == .m4a {
                var converter: AudioConverterRef?
                var size = UInt32(MemoryLayout<AudioConverterRef?>.size)
                try SoundFile.check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter))
                if let converter {
                    // Lower sample rates allow less; then the encoder decides.
                    var bits: UInt32 = 256_000
                    if AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 4, &bits) == noErr {
                        var changed: CFArray?
                        try SoundFile.check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig, UInt32(MemoryLayout<CFArray?>.size), &changed))
                    }
                }
            }
        }

        func write(_ samples: UnsafeBufferPointer<Float>) throws {
            guard !samples.isEmpty else { return }
            let bytes = UnsafeMutableRawPointer(mutating: samples.baseAddress)
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(4 * samples.count), mData: bytes))
            try SoundFile.check(ExtAudioFileWrite(handle.file, UInt32(samples.count / 2), &list))
        }

        func close() throws { try handle.close() }
    }
}
