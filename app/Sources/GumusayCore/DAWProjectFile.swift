// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation

/// A .dawproject file: a ZIP archive with the project in XML and its audio.
public enum DAWProjectFile {
    public static let fileExtension = "dawproject"

    /// Audio goes in as WAV files, which every program reads. `presets` has
    /// the settings of the plug-ins, by effect.
    public static func write(_ project: Project, title: String, version: String, presets: [UUID: Data] = [:], to file: URL) throws {
        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: file, create: true)
        defer { try? files.removeItem(at: folder) }
        let audio = folder.appending(path: "audio")
        try files.createDirectory(at: audio, withIntermediateDirectories: true)

        var written: [DAWProject.Use: DAWProject.Audio] = [:], names: Set<String> = []
        for use in DAWProject.uses(of: project).sorted(by: { ($0.file.uuidString, $0.gain) < ($1.file.uuidString, $1.gain) }) {
            guard let source = project.file(use.file)?.url else { continue }
            let base = source.deletingPathExtension().lastPathComponent
            let name = (1...).lazy.map { $0 == 1 ? "\(base).wav" : "\(base) \($0).wav" }.first { !names.contains($0.lowercased()) }!
            names.insert(name.lowercased())
            let copy = audio.appending(path: name)
            if use.gain == 0, source.pathExtension.lowercased() == "wav" {
                try files.copyItem(at: source, to: copy)
            } else {
                try convert(source, to: copy, gain: use.gain)
            }
            let format = try AVAudioFile(forReading: copy)
            written[use] = DAWProject.Audio(path: "audio/\(name)", channels: Int(format.fileFormat.channelCount), rate: Int(format.fileFormat.sampleRate),
                                            length: Double(format.length) / format.fileFormat.sampleRate)
        }
        try files.createDirectory(at: folder.appending(path: "plugins"), withIntermediateDirectories: true)
        for effect in project.effects {
            if let path = DAWProject.path(ofPreset: effect, presets) { try presets[effect.id]?.write(to: folder.appending(path: path)) }
        }
        try DAWProject.xml(project, version: version, audio: written, presets: presets).write(to: folder.appending(path: "project.xml"), atomically: false, encoding: .utf8)
        try DAWProject.metadata(title: title).write(to: folder.appending(path: "metadata.xml"), atomically: false, encoding: .utf8)

        let new = folder.appending(path: "new.zip")
        try run("/usr/bin/zip", ["-q", "-r", "-X", "-1", "new.zip", "project.xml", "metadata.xml", "audio", "plugins"], in: folder)
        if files.fileExists(atPath: file.path) {
            _ = try files.replaceItemAt(file, withItemAt: new)
        } else {
            try files.moveItem(at: new, to: file)
        }
    }

    /// `folder` is made for the audio of the project. `plugins` are those of
    /// this Mac, and `instrument` plays the notes of one that is not there.
    public static func read(_ file: URL, into folder: URL, plugins: [Plugin] = [],
                            instrument: @escaping (String) -> Project.Effect) throws -> DAWProject.Imported {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            // Its paths cannot lead out of the folder.
            try run("/usr/bin/unzip", ["-q", "-o", file.path, "-d", folder.path], in: folder, allowed: 0...1)
            let inside = folder.resolvingSymlinksInPath().path + "/"
            return try DAWProject.read(Data(contentsOf: folder.appending(path: "project.xml")), plugins: plugins, instrument: instrument, preset: { path in
                let url = folder.appending(path: path)
                return url.resolvingSymlinksInPath().path.hasPrefix(inside) ? try? Data(contentsOf: url) : nil
            }) { path, external in
                let url = external ? URL(filePath: path, relativeTo: file.deletingLastPathComponent()) : folder.appending(path: path)
                guard external || url.resolvingSymlinksInPath().path.hasPrefix(inside), let sound = try? AVAudioFile(forReading: url), sound.length > 0 else { return nil }
                return (url.standardizedFileURL.path, Double(sound.length) / sound.fileFormat.sampleRate)
            }
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    private static func run(_ program: String, _ arguments: [String], in folder: URL, allowed: ClosedRange<Int32> = 0...0) throws {
        let process = Process()
        process.executableURL = URL(filePath: program)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        // For names with letters beyond ASCII.
        process.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try process.run()
        process.waitUntilExit()
        guard allowed.contains(process.terminationStatus) else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// A WAV file with 24 bits, or in floating point if a level could make it
    /// louder than full scale.
    private static func convert(_ source: URL, to file: URL, gain: Double) throws {
        let input = try AVAudioFile(forReading: source), format = input.processingFormat
        let output = try AVAudioFile(forWriting: file, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: gain == 0 ? 24 : 32, AVLinearPCMIsFloatKey: gain != 0, AVLinearPCMIsBigEndianKey: false,
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1 << 16) else { throw CocoaError(.fileReadCorruptFile) }
        let factor = Float(pow(10, gain / 20))
        while input.framePosition < input.length {
            try input.read(into: buffer)
            guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { break }
            for channel in 0..<Int(format.channelCount) {
                for frame in 0..<Int(buffer.frameLength) { channels[channel][frame] *= factor }
            }
            try output.write(from: buffer)
        }
    }
}
