// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import GumusayCore

/// Reads films and writes them with another sound.
enum VideoFile {
    static let fileExtensions: Set = ["mov", "mp4", "m4v"]
    private static let rate = 48000.0
    /// For times that fit together without gaps.
    private static let scale: CMTimeScale = 48000

    struct Failed: Error {}

    /// In seconds; nil if it has no pictures.
    static func length(of url: URL) async throws -> Double? {
        let film = AVURLAsset(url: url)
        guard try await film.loadTracks(withMediaType: .video).first != nil else { return nil }
        let length = try await film.load(.duration).seconds
        return length.isFinite && length > 0 ? length : nil
    }

    /// Writes the sound of a film into a WAV file that begins with the film.
    /// Returns false if it has none.
    static func writeSound(of url: URL, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> Bool {
        let film = AVURLAsset(url: url)
        guard let track = try await film.loadTracks(withMediaType: .audio).first else { return false }
        let length = try await film.load(.duration).seconds, reader = try AVAssetReader(asset: film)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else { throw Failed() }
        reader.add(output)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let sound = try AVAudioFile(forWriting: file, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: true)
        guard reader.startReading() else { throw reader.error ?? Failed() }
        var isFirst = true
        while let sample = output.copyNextSampleBuffer() {
            if isFirst {
                isFirst = false
                // It may begin a little after the pictures.
                let late = Int((sample.presentationTimeStamp.seconds * rate).rounded())
                if late > 0, let silence = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: AVAudioFrameCount(late)) {
                    silence.frameLength = AVAudioFrameCount(late)
                    if let data = silence.floatChannelData { data[0].update(repeating: 0, count: 2 * late) }
                    try sound.write(from: silence)
                }
            }
            let count = sample.numSamples
            guard count > 0, let data = sample.dataBuffer, let block = AVAudioPCMBuffer(pcmFormat: sound.processingFormat, frameCapacity: AVAudioFrameCount(count)),
                  let target = block.floatChannelData else { continue }
            block.frameLength = AVAudioFrameCount(count)
            guard CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: count * 8, destination: target[0]) == kCMBlockBufferNoErr else { throw Failed() }
            try sound.write(from: block)
            progress(min(1, sample.presentationTimeStamp.seconds / max(1, length)))
        }
        guard reader.status == .completed else { throw reader.error ?? Failed() }
        return !isFirst
    }

    /// The pictures of the film as the project has cut them, without sound.
    static func cut(_ video: Project.Video, of url: URL) async throws -> AVMutableComposition {
        let film = AVURLAsset(url: url), new = AVMutableComposition()
        guard let track = try await film.loadTracks(withMediaType: .video).first,
              let target = new.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failed() }
        let (whole, turned) = try await track.load(.timeRange, .preferredTransform)
        target.preferredTransform = turned // a phone that was held upright
        func time(_ seconds: Double) -> CMTime { CMTime(value: CMTimeValue((seconds * Double(scale)).rounded()), timescale: scale) }
        for piece in video.pieces {
            let start = time(piece.start), length = CMTimeSubtract(time(piece.end), start)
            let part = CMTimeRange(start: time(piece.offset), duration: length).intersection(whole)
            guard part.duration.seconds > 0 else { continue }
            if target.timeRange.end < start { target.insertEmptyTimeRange(CMTimeRange(start: target.timeRange.end, end: start)) }
            try target.insertTimeRange(part, of: track, at: start)
        }
        return new
    }

    /// As it is seen, also if it was filmed with a phone held upright.
    static func size(of film: AVMutableComposition) -> CGSize? {
        guard let track = film.tracks(withMediaType: .video).first else { return nil }
        let shown = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
        return shown.width == 0 || shown.height == 0 ? nil : CGSize(width: abs(shown.width), height: abs(shown.height))
    }

    /// One picture of the film as it would be written.
    static func picture(_ video: Project.Video, of url: URL, look: FilmLook, project: Project, at time: Double) async throws -> CGImage {
        let film = try await cut(video, of: url)
        let maker = AVAssetImageGenerator(asset: film)
        guard let size = size(of: film) else { throw Failed() }
        if look.isPlain { maker.appliesPreferredTrackTransform = true } else { maker.videoComposition = try await FilmPainter(look, captions: project, film: size).composition(for: film) }
        maker.maximumSize = CGSize(width: 960, height: 960)
        maker.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: scale)
        maker.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: scale)
        return try await maker.image(at: CMTime(seconds: min(time, max(0, video.end - 0.1)), preferredTimescale: scale)).image
    }

    /// The film with the sound of the song, and with the lyrics of `project` as
    /// subtitles if `look` wants them.
    static func write(_ video: Project.Video, of url: URL, look: FilmLook = FilmLook(), project: Project = Project(), sound: URL, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let film = try await cut(video, of: url), song = AVURLAsset(url: sound)
        let whole = CMTimeRange(start: .zero, end: film.duration)
        if let heard = try await song.loadTracks(withMediaType: .audio).first,
           let target = film.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try target.insertTimeRange(try await heard.load(.timeRange).intersection(whole), of: heard, at: .zero)
        }
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let new = folder.appending(path: "new.mp4")
        guard let export = AVAssetExportSession(asset: film, presetName: AVAssetExportPresetHighestQuality) else { throw Failed() }
        export.shouldOptimizeForNetworkUse = true
        export.timeRange = whole
        if !look.isPlain {
            guard let size = size(of: film) else { throw Failed() }
            export.videoComposition = try await FilmPainter(look, captions: project, film: size).composition(for: film)
        }
        let states = export.states(updateInterval: 0.3)
        let watching = Task { for await state in states { if case .exporting(let done) = state { progress(done.fractionCompleted) } } }
        defer { watching.cancel() }
        try await export.export(to: new, as: .mp4)
        if FileManager.default.fileExists(atPath: file.path) {
            _ = try FileManager.default.replaceItemAt(file, withItemAt: new)
        } else {
            try FileManager.default.moveItem(at: new, to: file)
        }
    }
}
