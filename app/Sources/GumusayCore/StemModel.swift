// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A part of a song, in the order a mixer shows them. The raw value is the
/// name of its file.
public enum Stem: String, CaseIterable, Sendable {
    case vocals, drums, bass, guitar, piano, other

    public var name: String {
        switch self {
        case .vocals: L("Vokal")
        case .drums: L("Davul")
        case .bass: L("Bas")
        case .guitar: L("Gitar")
        case .piano: L("Piyano")
        case .other: L("Diğer")
        }
    }
}

/// A model that splits songs. None comes with the app: the user downloads it
/// after seeing where it comes from and what is known about its license.
public enum StemModel: String, CaseIterable, Identifiable, Sendable {
    case six = "htdemucs_6s"
    case four = "htdemucs"
    case fourFine = "htdemucs_ft"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .six: L("6 stem")
        case .four: L("4 stem")
        case .fourFine: L("4 stem, daha özenli")
        }
    }

    public var summary: String {
        switch self {
        case .six: L("Vokal, davul, bas, gitar, piyano ve diğer. Piyano öbürleri kadar temiz çıkmaz.")
        case .four: L("Vokal, davul, bas ve diğer.")
        case .fourFine: L("Vokal, davul, bas ve diğer; her biri için ayrı bir model. Yaklaşık dört kat uzun sürer.")
        }
    }

    /// In bytes; the service checks size and SHA-256 of what it downloads.
    public var downloadSize: Int64 {
        switch self {
        case .six: 109_730_885
        case .four: 168_010_080
        case .fourFine: 672_034_772
        }
    }

    public static let author = "Alexandre Défossez, Meta AI"
    public static let source = URL(string: "https://huggingface.co/ssmall256/demucs-mlx")!
    public static let licenseSource = URL(string: "https://github.com/adefossez/demucs#license")!

    /// What the author of Demucs says about the weights. The page they are
    /// downloaded from calls them MIT, which covers only the code.
    public var license: String {
        switch self {
        case .six: L("Lisansı belirsiz. Demucs'un yazarına göre büyük olasılıkla yalnızca ticari olmayan kullanıma izin var (CC BY-NC).")
        case .four, .fourFine: L("Lisansı belirsiz. Demucs'un yazarına göre eğitim verilerinin bir kısmı yalnızca araştırma içindi.")
        }
    }
}

/// Basic Pitch, the model that hears notes. It does not come with the app
/// either, although its license would allow that.
public enum NoteModel {
    public static let author = "Spotify"
    public static let license = "Apache-2.0"
    /// In bytes; the service checks the SHA-256 of each file.
    public static let downloadSize: Int64 = 269_600
    public static let source = URL(string: "https://github.com/spotify/basic-pitch")!
    public static let licenseSource = URL(string: "https://github.com/spotify/basic-pitch/blob/main/LICENSE")!
}

/// Whisper large-v3-turbo, which writes down what is sung.
public enum LyricsModel {
    public static let author = "OpenAI"
    public static let license = "MIT"
    /// In bytes; the service checks the SHA-256 of each file.
    public static let downloadSize: Int64 = 1_616_691_989
    public static let source = URL(string: "https://huggingface.co/mlx-community/whisper-large-v3-turbo")!
    public static let licenseSource = URL(string: "https://github.com/openai/whisper/blob/main/LICENSE")!
    /// The codes of those it knows.
    public static let languages = """
        af am ar as az ba be bg bn bo br bs ca cs cy da de el en es et eu fa fi fo fr gl gu ha he
        hi hr ht hu hy id is it ja ka kk km kn ko la lb ln lo lt lv mg mi mk ml mn mr ms mt my ne
        nl nn no oc pa pl ps pt ro ru sa sd si sk sl sn so sq sr su sv sw ta te tg th tk tl tr tt
        uk ur uz vi yi yo yue zh
        """.split(whereSeparator: \.isWhitespace).map(String.init)
}

/// Where models and what they made are kept.
public struct StemStore: Sendable {
    public let models: URL
    public let stems: URL
    /// What the AI wrote itself.
    public let parts: URL
    /// Recordings that were corrected.
    public let corrected: URL
    /// The audio of projects from other programs.
    public let imports: URL
    /// What the model for notes heard; macOS may clear this folder.
    private let heard: URL

    public init(folder: URL = .applicationSupportDirectory.appending(path: "Gumusay"), caches: URL = .cachesDirectory.appending(path: "Gumusay")) {
        models = folder.appending(path: "Models")
        stems = folder.appending(path: "Stems")
        parts = folder.appending(path: "Parts")
        corrected = folder.appending(path: "Corrected")
        imports = folder.appending(path: "Imports")
        heard = caches.appending(path: "Notes")
    }

    private func files(of model: StemModel) -> [URL] {
        // The configuration comes last when a model is stored, so it goes first
        // when one is deleted: there is never one without its weights.
        ["_config.json", ".safetensors"].map { models.appending(path: model.rawValue + $0) }
    }

    public func isDownloaded(_ model: StemModel) -> Bool {
        files(of: model).allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    public func delete(_ model: StemModel) throws {
        for file in files(of: model) where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    private var noteModel: URL { models.appending(path: "basic-pitch") }
    public var hasNoteModel: Bool { FileManager.default.fileExists(atPath: noteModel.appending(path: "nmp.mlpackage/Manifest.json").path) }
    public func deleteNoteModel() throws { try FileManager.default.removeItem(at: noteModel) }

    private var partModel: URL { models.appending(path: "ace-step") }
    public var hasPartModel: Bool { FileManager.default.fileExists(atPath: partModel.appending(path: "config.json").path) }
    /// Whether there is anything of it, also a download that did not finish.
    public var hasSomeOfPartModel: Bool { FileManager.default.fileExists(atPath: partModel.path) }
    public func deletePartModel() throws { try FileManager.default.removeItem(at: partModel) }

    private var assistantModel: URL { models.appending(path: "qwen3-4b") }
    public var hasAssistantModel: Bool { FileManager.default.fileExists(atPath: assistantModel.appending(path: "config.json").path) }
    public var hasSomeOfAssistantModel: Bool { FileManager.default.fileExists(atPath: assistantModel.path) }
    public func deleteAssistantModel() throws { try FileManager.default.removeItem(at: assistantModel) }

    private var lyricsModel: URL { models.appending(path: "whisper-large-v3-turbo") }
    public var hasLyricsModel: Bool { FileManager.default.fileExists(atPath: lyricsModel.appending(path: "config.json").path) }
    public var hasSomeOfLyricsModel: Bool { FileManager.default.fileExists(atPath: lyricsModel.path) }
    public func deleteLyricsModel() throws { try FileManager.default.removeItem(at: lyricsModel) }

    /// The bytes that may be written where the models are; nil if unknown.
    public var freeSpace: Int64? {
        let folder = models.deletingLastPathComponent().deletingLastPathComponent()
        return (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
    }

    /// The folder for the stems of a song. It depends on the contents of the
    /// file and on the model, so that nothing is computed twice.
    public func folder(for song: URL, model: StemModel) throws -> URL {
        let digest = try UpdateClient.sha256(of: song).prefix(16)
        let name = song.deletingPathExtension().lastPathComponent.prefix(60)
        return stems.appending(path: "\(name) \(digest) \(model.rawValue)")
    }

    /// The file for what the model hears in a song, so that it listens to it
    /// only once.
    public func pitchActivity(of song: URL) throws -> URL {
        heard.appending(path: try UpdateClient.sha256(of: song).prefix(32) + ".pitch")
    }

    /// The finished stems in a folder, in mixer order.
    public func stems(in folder: URL) -> [(stem: Stem, file: URL)] {
        Stem.allCases.map { ($0, folder.appending(path: $0.rawValue + ".wav")) }
            .filter { FileManager.default.fileExists(atPath: $0.file.path) }
    }
}
