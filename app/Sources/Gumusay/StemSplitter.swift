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

/// The question which part the AI is to write.
struct PartQuestion: Identifiable {
    let id = UUID()
    /// Where in the song, in seconds.
    let loop: Range<Double>?
    let song: Range<Double>
    /// The track that is to play something new in the loop, instead of one more.
    var rewriting: (track: UUID, name: String)?
    /// What the dialog begins with.
    var wish: (instrument: PartInstrument, style: String)?
}

/// Splits songs into stems, hears notes and writes parts, one at a time: the work needs
/// most of the graphics processor and memory.
@MainActor
final class StemSplitter: ObservableObject {
    static let shared = StemSplitter()

    struct Work {
        var title: String
        var progress: ServiceProgress?
    }

    /// What the dialogs ask about.
    @Published var asking: StemRequest?
    @Published var askingNotes: NoteRequest?
    @Published var askingPart: PartQuestion?
    @Published var askingSong = false
    @Published var askingLyrics: LyricsQuestion?
    @Published var askingAssistant: AssistantQuestion?
    /// What the assistant understood.
    @Published private(set) var plan: Assistant.Plan?
    @Published private(set) var work: Work?
    let store = StemStore()
    private var task: Task<Void, Never>?

    /// The user has seen the license of the model if it has to be downloaded.
    func split(_ song: StemRequest, with model: StemModel, download: Bool) {
        start(L("“%@” stem'lere ayrılıyor…", song.name)) {
            let stems = try await self.stems(of: song, model: model, download: download)
            try await Session.shared.recordingEnds(in: Session.shared.opened)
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
            try await Session.shared.recordingEnds(in: Session.shared.opened)
            try Task.checkCancellation()
            Session.shared.addNotes(notes, of: request)
        }
    }

    /// Writes down what is sung on some tracks, or in the whole song.
    /// `separating` takes the voice out of the music first.
    func findLyrics(in tracks: Set<UUID>?, language: String?, separating model: StemModel?, download: Bool) {
        start(L("Sözler dinleniyor…")) {
            let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var song = folder.appending(path: "song.wav")
            let session = Session.shared, output = folder.appending(path: "words.json")
            try await session.finishStretching()
            try session.mix(tracks.map { session.project.dry($0) } ?? session.project, to: song)
            if let model {
                let stems = folder.appending(path: "stems")
                self.work?.title = L("Ses müzikten ayrılıyor…")
                try await self.run(ServiceJob(song: song, model: model, store: self.store, output: stems, download: download))
                song = stems.appending(path: "vocals.wav")
                self.work = Work(title: L("Sözler dinleniyor…"))
            }
            try await self.run(ServiceJob(wordsOf: song, language: language, store: self.store, output: output, download: download))
            try await session.recordingEnds(in: session.opened)
            try Task.checkCancellation()
            session.setLyrics(try JSONDecoder().decode(HeardLyrics.self, from: Data(contentsOf: output)).corrected)
        }
    }

    /// Adds tracks with parts that fit what is heard now.
    func writeParts(_ request: PartRequest, count: Int, download: Bool) {
        let name = request.instrument.name
        start(L("“%@” yazılıyor…", name)) {
            let song = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString).wav")
            defer { try? FileManager.default.removeItem(at: song) }
            try await Session.shared.finishStretching()
            try Session.shared.engine.exportWAV(to: song)
            var parts: [URL] = []
            for number in 0..<count {
                if count > 1 { self.work?.title = L("“%@” yazılıyor… (%ld/%ld)", name, number + 1, count) }
                var request = request
                request.seed &+= UInt32(number)
                let file = self.store.parts.appending(path: "\(request.instrument.rawValue) \(request.seed) \(UUID().uuidString.prefix(8)).wav")
                try await self.run(ServiceJob(part: request, for: song, store: self.store, output: file, download: download))
                parts.append(file)
            }
            try await Session.shared.recordingEnds(in: Session.shared.opened)
            try Task.checkCancellation()
            Session.shared.addParts(parts, name: name, start: request.start)
        }
    }

    /// Adds new songs that nobody has to play along with.
    func writeSong(_ wish: SongWish, count: Int, download: Bool) {
        start(L("Şarkı yazılıyor…")) {
            var songs: [URL] = []
            for number in 0..<count {
                if count > 1 { self.work?.title = L("Şarkı yazılıyor… (%ld/%ld)", number + 1, count) }
                var wish = wish
                wish.seed &+= UInt32(number)
                let file = self.store.parts.appending(path: "song \(wish.seed) \(UUID().uuidString.prefix(8)).wav")
                try await self.run(ServiceJob(song: wish, store: self.store, output: file, download: download))
                songs.append(file)
            }
            try await Session.shared.recordingEnds(in: Session.shared.opened)
            try Task.checkCancellation()
            Session.shared.addSongs(songs)
        }
    }

    /// Lets a track play something new in a passage. The AI hears the others,
    /// and what the track plays before and after it.
    func rewrite(_ request: PartRequest, on track: UUID, name: String, download: Bool) {
        start(L("“%@” yeniden çalınıyor…", name)) {
            let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let song = folder.appending(path: "song.wav"), old = folder.appending(path: "part.wav")
            let session = Session.shared
            try await session.finishStretching()
            try session.mix(session.project.without(track), to: song)
            try session.mix(session.project.dry(track), to: old)
            let file = self.store.parts.appending(path: "\(request.instrument.rawValue) \(request.seed) \(UUID().uuidString.prefix(8)).wav")
            try await self.run(ServiceJob(part: request, for: song, old: old, store: self.store, output: file, download: download))
            try await session.recordingEnds(in: session.opened)
            try Task.checkCancellation()
            session.rewrite(request, on: track, with: file)
        }
    }

    /// Asks the assistant what a request means in the open project. It changes
    /// nothing: the dialog shows `plan`.
    func ask(_ request: String, download: Bool) {
        plan = nil
        let project = Session.shared.project, selected = Session.shared.trackInHand
        start(L("Asistan düşünüyor…")) {
            let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let question = folder.appending(path: "question.json"), output = folder.appending(path: "answer.json")
                try Assistant.question(request, project: project, selected: selected).write(to: question)
                try await self.run(ServiceJob(question: question, store: self.store, output: output, download: download))
                try Task.checkCancellation()
                self.plan = Assistant.plan(try Assistant.answers(in: Data(contentsOf: output)).first ?? "", for: project)
            } catch {
                // The dialog is open and covers any other message.
                if !Task.isCancelled { self.plan = Assistant.Plan(problems: [error.localizedDescription]) }
            }
        }
    }

    func forgetPlan() { plan = nil }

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

/// Asks what the AI is to play, where, and how.
struct PartDialog: View {
    let question: PartQuestion
    @ObservedObject private var splitter = StemSplitter.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("partInstrument") private var instrument = PartInstrument.bass
    @AppStorage("partCount") private var count = 1
    @AppStorage("songLyrics") private var lyrics = ""
    @AppStorage("songLanguage") private var language = LyricsFields.ownLanguage
    @State private var description = ""
    @State private var key: Key?
    @State private var wholeSong = false

    private var range: Range<Double> { wholeSong ? question.song : question.loop ?? question.song }

    var body: some View {
        let downloaded = splitter.store.hasPartModel
        let length = range.upperBound - range.lowerBound
        let tooLong = length + (question.rewriting == nil ? 0 : 2 * PartRequest.surroundings) > PartRequest.longest
        let missing = downloaded ? 0 : PartModel.downloadSize + 1_000_000_000 - (splitter.store.freeSpace ?? .max / 2)
        VStack(alignment: .leading, spacing: 14) {
            if let rewriting = question.rewriting {
                Text(L("“%@” bu bölümü yeniden çalsın mı?", rewriting.name)).font(.headline).lineLimit(2)
                Text(L("Yapay zekâ duyulan öbür kanalları ve bu kanalın bölümden önce ve sonra çaldığını dinler, %@ – %@ arasında yeni bir şey çalar. Kanalın gerisi değişmez; beğenmezseniz geri alıp yeniden deneyin.",
                       Timecode.text(range.lowerBound), Timecode.text(range.upperBound)))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("Şarkıya bir enstrüman eklensin mi?")).font(.headline)
                Text(L("Yapay zekâ şu an duyulan kanalları dinler ve onlara uyan yeni bir parti çalar. Sonuç yeni bir ses kanalına gelir; susturduğunuz kanalları duymaz."))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Form {
                Picker(L("Enstrüman"), selection: $instrument) {
                    ForEach(PartInstrument.allCases) { Text($0.name).tag($0) }
                }
                TextField(L("Nasıl çalsın"), text: $description, prompt: Text(instrument.description), axis: .vertical)
                    .lineLimit(2...4)
                if instrument.sings { LyricsFields(lyrics: $lyrics, language: $language) }
                if question.loop != nil, question.rewriting == nil {
                    Picker(L("Nerede"), selection: $wholeSong) {
                        Text(L("Döngü aralığında")).tag(false)
                        Text(L("Tüm şarkıda")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                KeyPicker(key: $key, none: L("Şarkıdan duysun"))
                if question.rewriting == nil {
                    Picker(L("Kaç deneme"), selection: $count) {
                        ForEach(1...3, id: \.self) { Text(String($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            Text(question.rewriting == nil
                ? L("Açıklamayı İngilizce yazarsanız model daha iyi anlar. Birden çok deneme tek bir klibin kayıtları olarak gelir: önce ilki duyulur, ⌥↓ sonrakine geçer.")
                : L("Açıklamayı İngilizce yazarsanız model daha iyi anlar."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !downloaded {
                ModelNotice(size: PartModel.downloadSize, author: PartModel.author, license: PartModel.license,
                            source: PartModel.source, licenseSource: PartModel.licenseSource)
            }
            if instrument.sings {
                Text(L("Yalnızca bu aralıkta söylenecek sözleri yazın; bir dakikaya kabaca 12 ile 16 satır sığar."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if tooLong {
                Label(L("En çok 5 dakikalık bir bölüm olabilir. Önce daha kısa bir döngü aralığı seçin."), systemImage: "exclamationmark.triangle")
            } else if missing > 0 {
                Label(L("Diskte yeterli yer yok: %@ daha gerekiyor.", missing.formatted(.byteCount(style: .file))), systemImage: "exclamationmark.triangle")
            }
            Text(L("Parti bu Mac'te yazılır; şarkınız hiçbir yere gönderilmez."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(downloaded ? L("Çal") : L("İndir ve çal")) {
                    dismiss()
                    let tempo = Session.shared.project.tempo(at: range.lowerBound), seed = UInt32.random(in: 0..<1_000_000)
                    if let rewriting = question.rewriting {
                        var request = PartRequest.rewriting(range, songLength: question.song.upperBound, instrument: instrument,
                                                            description: description, key: key, tempo: tempo, seed: seed)
                        (request.lyrics, request.language) = (lyrics, language)
                        splitter.rewrite(request, on: rewriting.track, name: rewriting.name, download: !downloaded)
                    } else {
                        var request = PartRequest(instrument: instrument, description: description, key: key, start: range.lowerBound, length: length,
                                                  tempo: tempo, seed: seed)
                        (request.lyrics, request.language) = (lyrics, language)
                        splitter.writeParts(request, count: count, download: !downloaded)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(tooLong || missing > 0 || instrument.sings && lyrics.allSatisfy(\.isWhitespace))
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear {
            key = Session.shared.project.key
            if let wish = question.wish { (instrument, description) = (wish.instrument, wish.style) }
            // The tracks that the AI has made are named like this.
            guard let name = question.rewriting?.name else { return }
            instrument = PartInstrument.allCases.first { name.hasPrefix($0.name) } ?? instrument
        }
    }
}

struct ModelNotice: View {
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
