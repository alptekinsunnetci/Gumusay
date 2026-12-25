// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import XCTest
@testable import GumusayCore

final class SoundFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// Two seconds of a tone in floating point, as the engine writes a mix.
    private func mix(rate: Double, level: Float) throws -> URL {
        let url = folder.appending(path: "mix.wav")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: false))
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let count = Int(2 * rate), buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
        buffer.frameLength = AVAudioFrameCount(count)
        for frame in 0..<count {
            let value = level * sin(2 * .pi * 440 * Float(frame % Int(rate)) / Float(rate))
            buffer.floatChannelData![0][frame] = value
            buffer.floatChannelData![1][frame] = value / 2
        }
        try file.write(from: buffer)
        return url
    }

    private func read(_ url: URL) throws -> (file: AVAudioFile, sound: AVAudioPCMBuffer) {
        let file = try AVAudioFile(forReading: url)
        let sound = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: sound)
        return (file, sound)
    }

    /// Other programs find title and cover, and the sound is the same.
    func testDetails() async throws {
        let mix = try mix(rate: 48000, level: 0.5)
        var tags = SoundTags()
        (tags.details.title, tags.details.artist, tags.details.album) = ("Gümüş ay", "Demo", "Işık")
        tags.details.cover = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==")
        (tags.bpm, tags.key, tags.lyrics) = (100, "Am", "Bir\nİki")
        for format in SoundFile.Format.allCases {
            let plain = folder.appending(path: "plain-\(format).\(format.fileExtension)"), tagged = folder.appending(path: "tagged-\(format).\(format.fileExtension)")
            _ = try SoundFile.export(mix, to: plain, as: format, target: nil)
            _ = try SoundFile.export(mix, to: tagged, as: format, target: nil, tags: tags)
            XCTAssertGreaterThan(try Data(contentsOf: tagged).count, try Data(contentsOf: plain).count, "\(format)")
            let (one, other) = (try read(plain), try read(tagged))
            XCTAssertEqual(one.file.length, other.file.length, "\(format)")
            let count = Int(one.sound.frameLength)
            // For a CD there is another noise each time.
            XCTAssertTrue((0..<count).allSatisfy { abs(one.sound.floatChannelData![0][$0] - other.sound.floatChannelData![0][$0]) < 1e-3 }, "\(format)")
            let found = try await AVURLAsset(url: tagged).load(.commonMetadata)
            func text(_ key: AVMetadataIdentifier) async throws -> String? {
                guard let item = AVMetadataItem.metadataItems(from: found, filteredByIdentifier: key).first else { return nil }
                return try await item.load(.stringValue)
            }
            let title = try await text(.commonIdentifierTitle), artist = try await text(.commonIdentifierArtist)
            let picture = AVMetadataItem.metadataItems(from: found, filteredByIdentifier: .commonIdentifierArtwork).first
            print("Found in \(format): \(title ?? "-"), \(artist ?? "-"), \(picture == nil ? "no picture" : "a picture")")
            if format == .m4a {
                XCTAssertEqual([title, artist], ["Gümüş ay", "Demo"])
                let data = try await picture?.load(.dataValue)
                XCTAssertEqual(data, tags.details.cover)
            }
        }
    }

    func testHearsATempoInAFile() throws {
        // Clicks at 100 beats, louder at the beginning of each bar, in the right channel only.
        let url = folder.appending(path: "clicks.wav"), rate = 48000.0
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: false))
        do {
            let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16])
            let count = Int(20 * rate), buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
            buffer.frameLength = AVAudioFrameCount(count)
            for frame in 0..<count {
                let time = Double(frame) / rate, beat = (time / 0.6).rounded(.down), since = time - beat * 0.6
                buffer.floatChannelData![0][frame] = 0
                buffer.floatChannelData![1][frame] = Float((beat.truncatingRemainder(dividingBy: 4) == 0 ? 0.9 : 0.4) * sin(2 * .pi * 80 * since) * exp(-30 * since))
            }
            try file.write(from: buffer)
        }
        let all = try XCTUnwrap(HeardSong(file: url).tempo)
        XCTAssertEqual(all.bpm, 100)
        XCTAssertEqual(all.firstBar, 0, accuracy: 0.015)
        // From half a second on, the next bar is the first.
        let part = try XCTUnwrap(HeardSong(file: url, from: 0.5, length: 15).tempo)
        XCTAssertEqual(part.bpm, 100)
        XCTAssertEqual(part.firstBar, 1.9, accuracy: 0.015)
        XCTAssertThrowsError(try HeardSong(file: folder.appending(path: "none.wav")))
    }

    func testWritesWAV() throws {
        let mix = try mix(rate: 44100, level: 0.5), file = folder.appending(path: "Şarkı.wav")
        try Data("old".utf8).write(to: file)
        let result = try SoundFile.export(mix, to: file, as: .wav, target: nil)
        let (written, sound) = try read(file), before = try read(mix).sound
        XCTAssertEqual(written.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int, 24)
        XCTAssertEqual(written.fileFormat.sampleRate, 44100)
        XCTAssertEqual(sound.frameLength, before.frameLength)
        for channel in 0..<2 {
            for frame in stride(from: 0, to: Int(sound.frameLength), by: 7) {
                XCTAssertEqual(sound.floatChannelData![channel][frame], before.floatChannelData![channel][frame], accuracy: 1e-6)
            }
        }
        XCTAssertEqual(result.truePeak, -6.02, accuracy: 0.1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["mix.wav", "Şarkı.wav"].sorted())
    }

    func testWritesFLAC() throws {
        let mix = try mix(rate: 48000, level: 0.5), file = folder.appending(path: "song.flac")
        _ = try SoundFile.export(mix, to: file, as: .flac, target: nil)
        let (written, sound) = try read(file), before = try read(mix).sound
        XCTAssertEqual(written.fileFormat.settings[AVFormatIDKey] as? UInt32, kAudioFormatFLAC)
        XCTAssertEqual(written.fileFormat.sampleRate, 48000)
        XCTAssertEqual(sound.frameLength, before.frameLength)
        for channel in 0..<2 {
            for frame in stride(from: 0, to: Int(sound.frameLength), by: 7) {
                XCTAssertEqual(sound.floatChannelData![channel][frame], before.floatChannelData![channel][frame], accuracy: 1e-6, "all 24 bits")
            }
        }
    }

    /// How much of the tone of `mix` there is in the middle of a sound, at 44.1 kHz.
    private func tone(_ sound: AVAudioPCMBuffer) -> Double {
        let range = 11025..<(11025 + 44100)
        var (real, imaginary) = (0.0, 0.0)
        for frame in range {
            let angle = 2 * .pi * 440 * Double(frame) / 44100, value = Double(sound.floatChannelData![0][frame])
            (real, imaginary) = (real + value * cos(angle), imaginary + value * sin(angle))
        }
        return 2 * (real * real + imaginary * imaginary).squareRoot() / Double(range.count)
    }

    func testWritesForACD() throws {
        for (rate, level) in [(48000.0, Float(0.5)), (44100, 0.5), (48000, 0.4 / 32768), (44100, 0.4 / 32768)] {
            let file = folder.appending(path: "cd.wav")
            _ = try SoundFile.export(try mix(rate: rate, level: level), to: file, as: .cd, target: nil)
            let (written, sound) = try read(file)
            XCTAssertEqual(written.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int, 16)
            XCTAssertEqual(written.fileFormat.sampleRate, 44100)
            XCTAssertEqual(Double(sound.frameLength), 88200, accuracy: 2)
            // Even a tone that is quieter than the last bit is there, in noise.
            XCTAssertEqual(tone(sound) / Double(level), 1, accuracy: 0.05, "\(rate) Hz, \(level)")
        }
    }

    func testWritesAPart() throws {
        let mix = try mix(rate: 44100, level: 0.5), file = folder.appending(path: "part.wav"), before = try read(mix).sound
        _ = try SoundFile.export(mix, part: 0.5..<1.25, to: file, as: .wav, target: nil)
        var sound = try read(file).sound
        XCTAssertEqual(Int(sound.frameLength), 33075)
        for frame in stride(from: 0, to: 33075, by: 11) {
            XCTAssertEqual(sound.floatChannelData![0][frame], before.floatChannelData![0][22050 + frame], accuracy: 1e-6)
        }
        // A loop goes on after the last sound, so the file does.
        _ = try SoundFile.export(mix, part: 1.5..<3, to: file, as: .wav, target: nil)
        sound = try read(file).sound
        XCTAssertEqual(Int(sound.frameLength), 66150)
        XCTAssertEqual(sound.floatChannelData![0][25], before.floatChannelData![0][66150 + 25], accuracy: 1e-6)
        XCTAssertTrue((22050..<66150).allSatisfy { sound.floatChannelData![0][$0] == 0 })
        // The loudness is that of the part.
        XCTAssertEqual(try SoundFile.export(mix, part: 0..<1, to: file, as: .wav, target: .streaming).loudness, -14, accuracy: 0.15)
        XCTAssertEqual(try SoundFile.export(mix, part: 5..<6, to: file, as: .wav, target: nil).loudness, LoudnessMeter.silence)
    }

    /// A voice is mostly recorded with one channel.
    func testLevelsOfAVoice() throws {
        for channels: AVAudioChannelCount in [1, 2] {
            let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: channels)!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88200)!
            buffer.frameLength = 88200
            for channel in 0..<Int(channels) {
                for index in 0..<88200 { buffer.floatChannelData![channel][index] = index >= 44100 && channel == Int(channels) - 1 ? 0.5 : 0 }
            }
            let url = folder.appending(path: "voice \(channels).wav")
            try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
            let levels = try SoundFile.levels(of: url)
            XCTAssertEqual(levels.count, 200)
            XCTAssertLessThan(levels[50], -100)
            XCTAssertEqual(levels[150], -6.02, accuracy: 0.1)
        }
    }

    func testNamesOfFiles() {
        XCTAssertEqual(SoundFile.Format(fileExtension: "WAV"), .wav)
        XCTAssertEqual(SoundFile.Format(fileExtension: "flac"), .flac)
        XCTAssertNil(SoundFile.Format(fileExtension: "mp3"))
        XCTAssertEqual(SoundFile.Format.cd.fileExtension, "wav")
    }

    func testMastersM4A() throws {
        let file = folder.appending(path: "song.m4a")
        let result = try SoundFile.export(try mix(rate: 96000, level: 1.5), to: file, as: .m4a, target: .streaming)
        XCTAssertEqual(result.loudness, -14, accuracy: 0.15)
        let (written, sound) = try read(file)
        XCTAssertEqual(written.fileFormat.settings[AVFormatIDKey] as? UInt32, kAudioFormatMPEG4AAC)
        XCTAssertEqual(written.fileFormat.sampleRate, 48000)
        XCTAssertEqual(Double(sound.frameLength) / 48000, 2, accuracy: 0.05)
        // The loudness is of what an MP4 player hears.
        var meter = LoudnessMeter(rate: 48000)
        let samples = (0..<Int(sound.frameLength)).flatMap { [sound.floatChannelData![0][$0], sound.floatChannelData![1][$0]] }
        samples.withUnsafeBufferPointer { meter.add($0) }
        XCTAssertEqual(meter.integrated, -14, accuracy: 0.3)
        XCTAssertLessThan(meter.truePeak, -0.5)
    }

    /// The project as another program gets it, and gives it back.
    func testExchange() throws {
        let sound = try mix(rate: 44100, level: 0.5), file = folder.appending(path: "Şarkı.dawproject")
        var project = Project()
        project.addTrack(name: "Bas", file: project.addFile(sound.path, length: 2))
        project.splitClips([], at: 1)
        project.setGain({ _ in 12 }, clips: [project.tracks[0].clips[1].id])
        for _ in 0..<2 { // the second time it replaces the file
            try DAWProjectFile.write(project, title: "Şarkı", version: "1", to: file)
        }
        let imports = folder.appending(path: "imports")
        let new = try DAWProjectFile.read(file, into: imports) { _ in Project.Effect(plugin: "x", name: "x") }
        XCTAssertEqual(new.losses, [])
        let clips = new.project.clips
        XCTAssertEqual(clips.map(\.start), [0, 1])
        XCTAssertEqual(clips.map(\.length), [1, 1])
        XCTAssertEqual(clips.map(\.gain), [0, 0], "it is in the audio")
        for (clip, level) in zip(clips, [0.5, 0.5 * pow(10, 12 / 20.0)]) {
            let sound = try read(XCTUnwrap(new.project.file(XCTUnwrap(clip.file))).url).sound
            XCTAssertEqual(Double(sound.floatChannelData![0][25]), level * sin(2 * .pi * 440 * 25 / 44100), accuracy: 0.001)
        }

        try Data("no archive".utf8).write(to: file)
        XCTAssertThrowsError(try DAWProjectFile.read(file, into: folder.appending(path: "bad")) { _ in Project.Effect(plugin: "x", name: "x") })
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appending(path: "bad").path))
    }

    func testAFileThatIsNoSound() throws {
        let bad = folder.appending(path: "bad.wav"), file = folder.appending(path: "song.wav")
        try Data("no sound".utf8).write(to: bad)
        XCTAssertThrowsError(try SoundFile.export(bad, to: file, as: .wav, target: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
