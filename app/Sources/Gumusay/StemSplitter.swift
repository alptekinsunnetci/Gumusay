// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// A song to split: an audio file and the track it is on.
struct StemRequest: Identifiable {
    let id = UUID()
    let track: UUID
    let name: String
    let file: Project.AudioFile
}

/// A track whose notes are to be heard, and the files of its clips.
struct NoteRequest: Identifiable {
    let id = UUID()
    let track: UUID
    let name: String
    let files: [Project.AudioFile]
}

/// Splits songs into stems and hears notes, one at a time: the work needs
/// most of the graphics processor and memory.
@MainActor
final class StemSplitter: ObservableObject {
    static let shared = StemSplitter()

    struct Work {
        let title: String
        var progress: ServiceProgress?
    }

    /// What the dialogs ask about.
    @Published var asking: StemRequest?
    @Published var askingNotes: NoteRequest?
    @Published private(set) var work: Work?
    let store = StemStore()
    private var task: Task<Void, Never>?

    /// The user has seen the license of the model if it has to be downloaded.
    func split(_ song: StemRequest, with model: StemModel, download: Bool) {
        start(L("“%@” stem'lere ayrılıyor…", song.name)) {
            let stems = try await self.stems(of: song, model: model, download: download)
            try Task.checkCancellation()
            Session.shared.addStems(stems, of: song)
        }
    }

    /// Adds a track with the notes that are heard in another one.
    func findNotes(_ request: NoteRequest, sensitivity: Double, download: Bool) {
        start(L("“%@” dinleniyor…", request.name)) {
            var notes: [UUID: [HeardNote]] = [:]
            for file in request.files {
                notes[file.id] = try await self.notes(in: file.url, sensitivity: sensitivity, download: download)
            }
            try Task.checkCancellation()
            Session.shared.addNotes(notes, of: request)
        }
    }

    private func start(_ title: String, _ job: @escaping () async throws -> Void) {
        guard work == nil else { return }
        work = Work(title: title)
        task = Task {
            do {
                try await job()
            } catch {
                // After a cancellation any error is only its consequence.
                if !Task.isCancelled { Session.shared.errorMessage = error.localizedDescription }
            }
            work = nil
        }
    }

    func cancel() { task?.cancel() }

    private func run(_ job: ServiceJob) async throws {
        try await job.run { progress in
            Task { @MainActor in self.work?.progress = progress }
        }
    }

    private func notes(in song: URL, sensitivity: Double, download: Bool) async throws -> [HeardNote] {
        let store = store
        let file = try await Task.detached { try store.pitchActivity(of: song) }.value
        if !FileManager.default.fileExists(atPath: file.path) {
            try await run(ServiceJob(notesOf: song, store: store, output: file, download: download))
        }
        return try await Task.detached { PitchActivity(data: try Data(contentsOf: file))?.notes(sensitivity: sensitivity) ?? [] }.value
    }

    private func stems(of song: StemRequest, model: StemModel, download: Bool) async throws -> [(stem: Stem, file: URL)] {
        let store = store
        let folder = try await Task.detached { try store.folder(for: song.file.url, model: model) }.value
        let finished = store.stems(in: folder)
        if !finished.isEmpty { return finished }
        try await run(ServiceJob(song: song.file.url, model: model, store: store, output: folder, download: download))
        return store.stems(in: folder)
    }
}

/// Asks for the model and, if it has to be downloaded, shows where it comes
/// from and what is known about its license.
struct StemDialog: View {
    let song: StemRequest
    @ObservedObject private var splitter = StemSplitter.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("stemModel") private var model = StemModel.six

    var body: some View {
        let downloaded = splitter.store.isDownloaded(model)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” stem'lere ayrılsın mı?", song.name)).font(.headline).lineLimit(2)
            Picker(L("Model"), selection: $model) {
                ForEach(StemModel.allCases) { model in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.title)
                        Text(model.summary).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .tag(model)
                    .padding(.vertical, 3)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            if !downloaded {
                ModelNotice(size: model.downloadSize, author: StemModel.author, license: model.license,
                            source: StemModel.source, licenseSource: StemModel.licenseSource)
            }
            Text(L("Ayrıştırma bu Mac'te yapılır; ses dosyanız hiçbir yere gönderilmez."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(downloaded ? L("Ayır") : L("İndir ve ayır")) {
                    dismiss()
                    splitter.split(song, with: model, download: !downloaded)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}

/// Asks how much is to be heard before a track is turned into notes.
struct NoteDialog: View {
    let request: NoteRequest
    @ObservedObject private var splitter = StemSplitter.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("noteSensitivity") private var sensitivity = 0.5

    var body: some View {
        let downloaded = splitter.store.hasNoteModel
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” notalara çevrilsin mi?", request.name)).font(.headline).lineLimit(2)
            Text(L("Duyulan notalar altına açılan yeni bir enstrüman kanalına yazılır; ses kanalı olduğu gibi kalır. En iyi sonuç tek bir enstrümanda veya vokalde alınır, davulda işe yaramaz. Karışık bir şarkıyı önce stem'lere ayırın."))
                .fixedSize(horizontal: false, vertical: true)
            Picker(L("Duyarlılık"), selection: $sensitivity) {
                Text(L("Yalnızca belirgin notalar")).tag(0.25)
                Text(L("Dengeli")).tag(0.5)
                Text(L("Sessiz notalar da")).tag(0.75)
            }
            .pickerStyle(.segmented)
            if !downloaded {
                ModelNotice(size: NoteModel.downloadSize, author: NoteModel.author, license: NoteModel.license,
                            source: NoteModel.source, licenseSource: NoteModel.licenseSource)
            }
            Text(L("Çevirme bu Mac'te yapılır; ses dosyanız hiçbir yere gönderilmez."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(downloaded ? L("Çevir") : L("İndir ve çevir")) {
                    dismiss()
                    splitter.findNotes(request, sensitivity: sensitivity, download: !downloaded)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}

private struct ModelNotice: View {
    let size: Int64
    let author, license: String
    let source, licenseSource: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("Bu model Gümüşay'la gelmez; önce indirilecek (%@).", size.formatted(.byteCount(style: .file))),
                  systemImage: "arrow.down.circle")
            row(L("Yapan"), author)
            row(L("Lisans"), license)
            HStack(spacing: 16) {
                Link(L("İndirme kaynağı"), destination: source)
                Link(L("Lisans açıklaması"), destination: licenseSource)
            }
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    private func row(_ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).foregroundStyle(.secondary).frame(width: 56, alignment: .leading)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The strip below the tracks while the AI works.
struct StemProgressBar: View {
    @ObservedObject private var splitter = StemSplitter.shared

    var body: some View {
        if let work = splitter.work {
            HStack(spacing: 12) {
                Text(text(work)).lineLimit(1).truncationMode(.middle)
                switch work.progress {
                case .downloading(let fraction), .working(let fraction): ProgressView(value: fraction)
                case nil: ProgressView().progressViewStyle(.linear)
                }
                Button(L("İptal")) { splitter.cancel() }.controlSize(.small)
            }
            .font(.callout)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Theme.panel)
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
        }
    }

    private func text(_ work: StemSplitter.Work) -> String {
        if case .downloading = work.progress { return L("Model indiriliyor…") }
        return work.title
    }
}
