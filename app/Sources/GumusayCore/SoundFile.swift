// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AudioToolbox
import Foundation

/// Writes a mix as the file that leaves the app.
public enum SoundFile {
    public enum Format: String, CaseIterable, Identifiable, Sendable {
        /// 24 bits.
        case wav
        /// A WAV file as a CD needs it: 16 bits and 44.1 kHz.
        case cd
        /// 24 bits, without loss in about two thirds of the space.
        case flac
        /// AAC with 256 kbit/s.
        case m4a

        public var id: String { rawValue }
        public var fileExtension: String { self == .cd ? "wav" : rawValue }

        /// The usual one for files with this extension.
        public init?(fileExtension: String) {
            guard let format = Format.allCases.first(where: { $0.fileExtension == fileExtension.lowercased() }) else { return nil }
            self = format
        }
    }

    /// The source has two channels. The file appears when it is complete. With a
    /// part in seconds it has only that and is exactly so long, with silence
    /// after the end of the mix.
    public static func export(
        _ mix: URL, part: Range<Double>? = nil, to file: URL, as format: Format, target: Mastering.Target?, tags: SoundTags? = nil, progress: (Double) throws -> Void = { _ in }
    ) throws -> Mastering.Result {
        let rate = try open(mix).rate
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let new = folder.appending(path: file.lastPathComponent)
        let writer = try Writer(new, format: format, rate: rate)
        let result: Mastering.Result
        do {
            result = try Mastering.master({ try read(mix, part: part, $0) }, rate: rate, target: target, progress: progress, write: writer.write)
        } catch {
            try? writer.close()
            throw error
        }
        try writer.close()
        // Without them it is still the song.
        try? tags?.write(to: new)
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

    /// The loudness of a file with one or two channels, in LUFS.
    public static func loudness(of file: URL, progress: (Double) -> Void = { _ in }) throws -> Double {
        let handle = try open(file, mono: true)
        var meter = LoudnessMeter(rate: handle.rate), done = 0.0
        var frames: Int64 = 0, size = UInt32(MemoryLayout<Int64>.size)
        try check(ExtAudioFileGetProperty(handle.file, kExtAudioFileProperty_FileLengthFrames, &size, &frames))
        try read(file, mono: true) {
            meter.add($0)
            done += Double($0.count / 2)
            progress(min(1, done / Double(max(1, frames))))
            try Task.checkCancellation()
        }
        return meter.integrated
    }

    /// How loud each hundredth of a second of a file is.
    public static func levels(of file: URL) throws -> [Float] {
        var listener = VoiceLevels.Listener(rate: try open(file, mono: true).rate)
        try read(file, mono: true) { listener.add($0) }
        return listener.levels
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

    private static func open(_ url: URL, mono: Bool = false) throws -> Handle {
        var opened: ExtAudioFileRef?
        try check(ExtAudioFileOpenURL(url as CFURL, &opened))
        guard let file = opened else { throw CocoaError(.fileReadUnknown) }
        var own = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: own))
        let status = ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &own)
        let handle = Handle(file, rate: own.mSampleRate)
        try check(status)
        guard own.mChannelsPerFrame == 2 || mono && own.mChannelsPerFrame == 1 else { throw CocoaError(.fileReadCorruptFile) }
        var wanted = client(rate: own.mSampleRate)
        try check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &wanted))
        return handle
    }

    private static func read(_ url: URL, part: Range<Double>? = nil, mono: Bool = false, _ block: (UnsafeBufferPointer<Float>) throws -> Void) throws {
        let handle = try open(url, mono: mono), count = 16384
        var samples = [Float](repeating: 0, count: 2 * count)
        var left = Int.max
        if let part {
            let start = Int((max(0, part.lowerBound) * handle.rate).rounded())
            left = max(0, Int((part.upperBound * handle.rate).rounded()) - start)
            var length: Int64 = 0, size = UInt32(MemoryLayout<Int64>.size)
            try check(ExtAudioFileGetProperty(handle.file, kExtAudioFileProperty_FileLengthFrames, &size, &length))
            try check(ExtAudioFileSeek(handle.file, min(Int64(start), length)))
        }
        while left > 0 {
            var frames = UInt32(min(count, left))
            try samples.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
                try check(ExtAudioFileRead(handle.file, &frames, &list))
            }
            if frames == 0 { break }
            left -= Int(frames)
            try samples.withUnsafeBufferPointer { try block(UnsafeBufferPointer(rebasing: $0[..<(2 * Int(frames))])) }
        }
        guard part != nil, left > 0 else { return }
        samples = [Float](repeating: 0, count: 2 * count)
        while left > 0 {
            let frames = min(count, left)
            left -= frames
            try samples.withUnsafeBufferPointer { try block(UnsafeBufferPointer(rebasing: $0[..<(2 * frames)])) }
        }
    }

    // MARK: Writing

    private final class Writer {
        private let handle: Handle

        init(_ url: URL, format: Format, rate: Double) throws {
            var form: AudioStreamBasicDescription, type = kAudioFileWAVEType
            switch format {
            case .wav, .cd:
                let bytes: UInt32 = format == .cd ? 2 : 3
                form = AudioStreamBasicDescription(
                    mSampleRate: format == .cd ? 44100 : rate, mFormatID: kAudioFormatLinearPCM,
                    mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                    mBytesPerPacket: 2 * bytes, mFramesPerPacket: 1, mBytesPerFrame: 2 * bytes, mChannelsPerFrame: 2, mBitsPerChannel: 8 * bytes, mReserved: 0)
            case .flac:
                form = AudioStreamBasicDescription()
                (form.mSampleRate, form.mFormatID, form.mChannelsPerFrame) = (rate, kAudioFormatFLAC, 2)
                form.mFormatFlags = kAppleLosslessFormatFlag_24BitSourceData
                type = kAudioFileFLACType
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
            switch format {
            case .wav, .flac: break
            case .cd:
                // Noise below the 16 bits, so that quiet endings do not crackle.
                try set([(kAudioConverterPropertyDithering, 1), (kAudioConverterPropertyDitherBitDepth, 16)], of: file)
                if rate != 44100 { try set([(kAudioConverterSampleRateConverterQuality, UInt32(kAudioConverterQuality_Max))], of: file) }
            case .m4a:
                // Lower sample rates allow less; then the encoder decides.
                try? set([(kAudioConverterEncodeBitRate, 256_000)], of: file)
            }
        }

        private func set(_ properties: [(id: AudioConverterPropertyID, value: UInt32)], of file: ExtAudioFileRef) throws {
            var converter: AudioConverterRef?
            var size = UInt32(MemoryLayout<AudioConverterRef?>.size)
            try SoundFile.check(ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter))
            guard let converter else { return }
            for var property in properties { try SoundFile.check(AudioConverterSetProperty(converter, property.id, 4, &property.value)) }
            var changed: CFArray?
            try SoundFile.check(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig, UInt32(MemoryLayout<CFArray?>.size), &changed))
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
