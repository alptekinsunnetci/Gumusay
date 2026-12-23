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

/// Splits songs into stems, one at a time: the work needs most of the
/// graphics processor and memory.
@MainActor
final class StemSplitter: ObservableObject {
    static let shared = StemSplitter()

    struct Work {
        let song: StemRequest
        var progress: StemProgress?
    }

    /// What the dialog asks about.
    @Published var asking: StemRequest?
    @Published private(set) var work: Work?
    let store = StemStore()
    private var task: Task<Void, Never>?

    /// The user has seen the license of the model if it has to be downloaded.
    func split(_ song: StemRequest, with model: StemModel, download: Bool) {
        guard work == nil else { return }
        work = Work(song: song)
        task = Task {
            do {
                let stems = try await stems(of: song, model: model, download: download)
                try Task.checkCancellation()
                Session.shared.addStems(stems, of: song)
            } catch {
                // After a cancellation any error is only its consequence.
                if !Task.isCancelled { Session.shared.errorMessage = error.localizedDescription }
            }
            work = nil
        }
    }

    func cancel() { task?.cancel() }

    private func stems(of song: StemRequest, model: StemModel, download: Bool) async throws -> [(stem: Stem, file: URL)] {
        let store = store
        let folder = try await Task.detached { try store.folder(for: song.file.url, model: model) }.value
        let finished = store.stems(in: folder)
        if !finished.isEmpty { return finished }
        try await StemJob(song: song.file.url, model: model, store: store, output: folder, download: download).run { progress in
            Task { @MainActor in self.work?.progress = progress }
        }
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
            if !downloaded { ModelNotice(model: model) }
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

private struct ModelNotice: View {
    let model: StemModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L("Bu model Gümüşay'la gelmez; önce indirilecek (%@).", model.downloadSize.formatted(.byteCount(style: .file))),
                  systemImage: "arrow.down.circle")
            row(L("Yapan"), StemModel.author)
            row(L("Lisans"), model.license)
            HStack(spacing: 16) {
                Link(L("İndirme kaynağı"), destination: StemModel.source)
                Link(L("Lisans açıklaması"), destination: StemModel.licenseSource)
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

/// The strip below the tracks while a song is being split.
struct StemProgressBar: View {
    @ObservedObject private var splitter = StemSplitter.shared

    var body: some View {
        if let work = splitter.work {
            HStack(spacing: 12) {
                Text(text(work)).lineLimit(1).truncationMode(.middle)
                switch work.progress {
                case .downloading(let fraction), .separating(let fraction): ProgressView(value: fraction)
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
        return L("“%@” stem'lere ayrılıyor…", work.song.name)
    }
}
