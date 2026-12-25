// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import GumusayEngine

/// What Gumusay.app/Contents/MacOS/Gumusay does without a window:
///
///   --version                  prints the version
///   --self-update [--relaunch] installs the newest release in place of
///                              this app, like the update window does
///   --scan-plugin <file> <result>
///                              looks into a VST3 file; the app starts itself
///                              with it (gm_plugins_scan)
///
/// and with a window:
///
///   --open=<file>              opens a project or adds an audio file; may be
///                              repeated. (A path on its own would make macOS
///                              open a document instead of the window.)
///   --stretch[=<speed>,<semitones>]
///                              plays the first clip that much faster and
///                              higher, or asks how
///   --template=<name>          begins with it (ProjectTemplate.swift)
///   --versions                 shows the earlier states of the project
///   --rhythm=<name>            adds a drum track that plays it (Rhythm.swift)
///   --tune[=now]               shows how the pitch of the first clip would be
///                              corrected, or does it
///   --harmony[=now]            asks which voices are to sing with the first
///                              clip, or adds a third above and below
///   --timing[=now]             shows how the hits of the first clip would go
///                              to the grid, or moves them there
///   --noise[=now]              asks how much quieter the noise of the first
///                              clip is to be, or makes it 15 dB quieter
///   --silence[=now]            shows the silence in the first clip, or cuts
///                              it out
///   --melody                   finds chords for the first clip and asks for a
///                              band that plays them
///   --even[=now]               shows how loud the phrases of the first clip
///                              are, or evens them out with automation
///   --beatbox[=now]            asks which drums the hits of the first clip
///                              are, or puts them on a drum track
///   --remark=<seconds>:<text>  adds a comment there, or with no number about
///                              the whole song; --remarks shows them
///   --tracks-from=<project>    asks which tracks of a project to add;
///                              --tracks-from-now=<project> adds them
///   --reverse                  plays the first clip backwards
///   --tone=<file>              asks how near the tone is to come to that of
///                              a song; --tone-now=<file> does it
///   --compare=<file>           compares the mix with a song
///   --freeze                   freezes the first track
///   --bounce                   turns the first track into audio
///   --makam=<name>             gives the project its notes (Makam.swift), and
///                              shows them with --shows-makam
///   --tuner=<Hz>               shows the tuner as if it heard that tone
///   --measure=<audio file>     says how long the window does not answer while
///                              it works with a big project
///   --play                     starts playing
///   --build=<form>             asks how the loop becomes a song: pop, ballad,
///                              rap, dance or short; --build-now does it
///   --built=<project>          saves the project after that
///   --capture                  plays to the song on the last track with an
///                              instrument and captures it
///   --captured=<project>       and saves the project there then
///   --split[=<model>]          asks how to split the first file into stems,
///                              or does it with a model that is already there
///   --part[=<instrument>]      asks what the AI is to play along, or lets it
///                              play if the model is there
///   --again[=<instrument>]     the same for the first clip
///   --song[=<description>]     asks what song the AI is to write, or lets it
///                              write a short one if the model is there
///   --ask[=<request>]          opens the assistant, or asks it if the model
///                              is there
///   --lyrics[=<file>]          asks which voice the words are to be written
///                              down from, or shows those that the AI service
///                              wrote into a file
///   --sheet                    shows the words and the chords as on paper
///   --score                    shows the notes of the tracks as on paper
///   --video                    shows how a video with the lyrics would look
///   --video=<file>             writes one
///   --score=<file>             writes them into a PDF file, and as MusicXML
///   --chords                   finds the chords of the song
///   --notes                    turns the first track into notes, or asks
///                              whether to download the model for that
///   --save=<project>           saves the project there
///   --exchange=<file>          exports the project as DAWproject
///   --export[=<file>]          exports the song as WAV or M4A, or asks how;
///   --target=<name>            as loud as that: streaming, loud, broadcast
///   --example                  opens the example song
///   --problem                  opens the report of a problem
///   --feel                     plays the notes of the last track like the first
///   --details=<a|b|c|d|e>      title, artist, album, year and genre of the song
///   --cover=<file>             and its picture
///   --export-tracks=<folder>   exports each track as WAV
///
/// The tests of the releases use them.
enum CommandLineTool {
    /// The exit status, or nil if there is no option for this tool.
    static func run(_ arguments: [String]) -> Int32? {
        if arguments.contains("--version") {
            print(AppInfo.version)
            return 0
        }
        if arguments.count == 4, arguments[1] == "--scan-plugin" {
            // Some plug-ins want an application, but this one is not to be seen.
            MainActor.assumeIsolated { _ = NSApplication.shared.setActivationPolicy(.prohibited) }
            return AudioEngine.scan(plugin: arguments[2], result: arguments[3]) ? 0 : 1
        }
        guard arguments.contains("--self-update") else { return nil }
        let relaunch = arguments.contains("--relaunch")
        var status: Int32 = 1
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await selfUpdate(relaunch: relaunch)
                status = 0
            } catch {
                FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            }
            done.signal()
        }
        done.wait()
        return status
    }

    static func filesToOpen(_ arguments: [String]) -> [URL] {
        arguments.filter { $0.hasPrefix("--open=") }.map { URL(filePath: String($0.dropFirst("--open=".count))) }
    }

    static func projectToSave(_ arguments: [String]) -> URL? {
        arguments.first { $0.hasPrefix("--save=") }.map { URL(filePath: String($0.dropFirst("--save=".count))) }
    }

    static func value(of option: String, _ arguments: [String]) -> String? {
        arguments.first { $0.hasPrefix(option + "=") }.map { String($0.dropFirst(option.count + 1)) }
    }

    /// nil without the option; .some(nil) if the user is to be asked.
    static func split(_ arguments: [String]) -> StemModel?? {
        guard let option = arguments.first(where: { $0.hasPrefix("--split") }) else { return nil }
        return .some(StemModel(rawValue: String(option.dropFirst("--split=".count))))
    }

    /// nil without the option; .some(nil) if the user is to be asked.
    static func part(_ arguments: [String], option name: String = "--part") -> PartInstrument?? {
        guard let option = arguments.first(where: { $0.hasPrefix(name) }) else { return nil }
        return .some(PartInstrument(rawValue: String(option.dropFirst(name.count + 1))))
    }

    private static func selfUpdate(relaunch: Bool) async throws {
        guard let current = AppVersion(AppInfo.version) else { throw UpdateError.badFeed }
        let client = UpdateClient()
        let installer = UpdateInstaller()
        let release = try await client.latest()
        guard current < release.version else {
            print("up to date: \(current)")
            return
        }
        try installer.checkInstallable()
        print("updating: \(current) -> \(release.version)")
        let folder = try UpdateDownloadFolder()
        defer { folder.remove() }
        let image = try await client.download(release, to: folder.url)
        print("downloaded and verified: \(release.image.name)")
        let old = try installer.install(try installer.prepare(image: image, version: release.version))
        print("installed: \(release.version)")
        if relaunch {
            try installer.relaunchAfterExit(removing: old)
        } else {
            try? FileManager.default.removeItem(at: old)
        }
    }
}

/// A temporary folder for one download.
struct UpdateDownloadFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "gumusay-download-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    func remove() { try? FileManager.default.removeItem(at: url) }
}
