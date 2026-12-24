// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import GumusayCore

/// Writes the pictures and the sound of a video with lyrics into an MP4 file:
/// H.264 and AAC, which every phone and every website plays.
enum LyricMovie {
    struct Failed: Error {}
    private static let rate: Int32 = 30

    static func write(_ picture: LyricPicture, sound: URL, to file: URL, progress: @escaping @Sendable (Double) -> Void) throws {
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let new = folder.appending(path: "new.mp4"), writer = try AVAssetWriter(outputURL: new, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let source = try AVAudioFile(forReading: sound), format = source.processingFormat, length = Double(source.length) / format.sampleRate
        guard length > 0, let block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else { throw Failed() }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: picture.width, AVVideoHeightKey: picture.height,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoExpectedSourceFrameRateKey: rate],
        ])
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate > 48000 ? 48000 : format.sampleRate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000,
        ])
        for input in [video, audio] {
            input.expectsMediaDataInRealTime = false
            guard writer.canAdd(input) else { throw Failed() }
            writer.add(input)
        }
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: picture.width, kCVPixelBufferHeightKey as String: picture.height,
        ])
        guard writer.startWriting() else { throw writer.error ?? Failed() }
        writer.startSession(atSourceTime: .zero)

        // Both go on together: the writer waits for the one that is behind.
        let count = max(1, Int((length * Double(rate)).rounded(.up)))
        var frame = 0, sounds = true, shown: (scene: LyricVideo.Scene, buffer: CVPixelBuffer)?
        while frame < count || sounds {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? Failed() }
            var didSomething = false
            if frame < count, video.isReadyForMoreMediaData {
                let time = Double(frame) / Double(rate), scene = picture.video.scene(at: time)
                if shown?.scene != scene {
                    var buffer: CVPixelBuffer?
                    guard let pool = pixels.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { throw Failed() }
                    picture.draw(scene, in: buffer)
                    shown = (scene, buffer)
                }
                guard pixels.append(shown!.buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: rate)) else { throw writer.error ?? Failed() }
                frame += 1
                if frame == count { video.markAsFinished() }
                if frame % 15 == 0 { progress(Double(frame) / Double(count)) }
                didSomething = true
            }
            if sounds, audio.isReadyForMoreMediaData {
                let start = source.framePosition
                try source.read(into: block)
                if block.frameLength > 0 {
                    guard audio.append(try sample(block, at: CMTime(value: start, timescale: CMTimeScale(format.sampleRate)))) else { throw writer.error ?? Failed() }
                }
                if source.framePosition >= source.length || block.frameLength == 0 {
                    sounds = false
                    audio.markAsFinished()
                }
                didSomething = true
            }
            if !didSomething { Thread.sleep(forTimeInterval: 0.002) }
        }
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? Failed() }
        if FileManager.default.fileExists(atPath: file.path) {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: new)
        } else {
            try FileManager.default.moveItem(at: new, to: file)
        }
    }

    private static func sample(_ block: AVAudioPCMBuffer, at time: CMTime) throws -> CMSampleBuffer {
        var sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(block.format.sampleRate)), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        guard CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: block.format.formatDescription,
                                   sampleCount: CMItemCount(block.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample) == noErr,
            let sample,
            CMSampleBufferSetDataBufferFromAudioBufferList(sample, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: block.audioBufferList) == noErr
        else { throw Failed() }
        return sample
    }
}
