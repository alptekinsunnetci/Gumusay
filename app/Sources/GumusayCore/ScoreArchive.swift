// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension ScoreFile {
    /// Those that programs for sheet music write.
    public static let fileExtensions = ["musicxml", "xml", "mxl"]

    /// An .mxl file is a ZIP archive with the MusicXML file and one that says
    /// where it is.
    public init(file: URL) throws {
        guard file.pathExtension.lowercased() == "mxl" else {
            try self.init(Data(contentsOf: file))
            return
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try DAWProjectFile.run("/usr/bin/unzip", ["-q", "-o", file.path, "-d", folder.path], in: folder, allowed: 0...1)
        let list = ParsedXML.read(try Data(contentsOf: folder.appending(path: "META-INF/container.xml")))
        guard let path = list?["rootfiles"]?["rootfile"]?.attributes["full-path"] else { throw Unreadable() }
        let score = folder.appending(path: path).resolvingSymlinksInPath()
        guard score.path.hasPrefix(folder.resolvingSymlinksInPath().path + "/") else { throw Unreadable() }
        try self.init(Data(contentsOf: score))
    }
}
