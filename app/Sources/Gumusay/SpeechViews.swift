// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The words of the lyrics one by one: those that are chosen can be cut out of
/// the recording.
struct WordsView: View {
    @ObservedObject var session: Session
    @ObservedObject var playback: Session.Playback

    var body: some View {
        let now = session.project.lyricLine(at: playback.position)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(Array(session.project.lyrics.enumerated()), id: \.element.id) { row, line in
                    WordRow(row: row, line: line, chosen: chosen(in: row, line), spoken: line.id == now?.id ? line.sung(at: playback.position) : nil) { word in
                        session.choose(WordPlace(row, word), extending: NSEvent.modifierFlags.contains(.shift))
                    }
                    .equatable()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func chosen(in row: Int, _ line: Project.LyricLine) -> Range<Int>? {
        guard let words = session.chosenWords, words.lowerBound.line <= row, words.upperBound.line >= row else { return nil }
        let first = words.lowerBound.line == row ? words.lowerBound.word : 0
        let last = words.upperBound.line == row ? words.upperBound.word : line.words.count - 1
        return first <= last ? first..<last + 1 : nil
    }
}

private struct WordRow: View, Equatable {
    let row: Int
    let line: Project.LyricLine
    let chosen: Range<Int>?
    /// How many words have begun, or nil if the line is not heard now.
    let spoken: Int?
    let choose: (Int) -> Void

    static func == (a: Self, b: Self) -> Bool { a.row == b.row && a.line == b.line && a.chosen == b.chosen && a.spoken == b.spoken }

    var body: some View {
        WordFlow {
            ForEach(Array(line.words.enumerated()), id: \.offset) { index, word in
                let isChosen = chosen?.contains(index) == true
                Text(verbatim: word.text)
                    .foregroundStyle(isChosen ? Color.black : (spoken ?? 0) - 1 == index ? Theme.loop : Theme.silver)
                    .padding(.horizontal, 3).padding(.vertical, 1)
                    .background(isChosen ? Theme.loop : Color.clear, in: .rect(cornerRadius: 4))
                    .contentShape(Rectangle())
                    .onTapGesture { choose(index) }
                    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}

/// Lets words follow each other in lines as wide as there is room.
private struct WordFlow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        places(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for (view, place) in zip(subviews, places(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified)
        }
    }

    private func places(_ views: Subviews, width: Double) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x = 0.0, y = 0.0, height = 0.0, widest = 0.0
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, height) = (0, y + height + 2, 0) }
            points.append(CGPoint(x: x, y: y))
            x += size.width
            (height, widest) = (max(height, size.height), max(widest, x))
        }
        return (points, CGSize(width: widest, height: y + height))
    }
}

/// Below the words.
struct WordButtons: View {
    @ObservedObject var session: Session
    @AppStorage(Session.cutsOnlyVoices) private var onlyVoices = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.hasOtherTracks {
                Toggle(L("Müzik ve öbür kanallar yerinde kalsın"), isOn: $onlyVoices).font(.callout)
            }
            HStack {
                Button(L("Kes")) { session.cutChosenWords() }.disabled(session.chosenWords == nil || session.speechIsBusy)
                    .help(L("Seçili sözcükleri sesiyle birlikte çıkarır (⌫)"))
                Text(L("⇧ ile birden çok sözcük seçin.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("Bitti")) { (session.cutsWords, session.chosenWords) = (false, nil) }
            }
        }
    }
}

/// What can go from a talk without anybody missing it.
struct SpeechQuestion: Identifiable {
    let id = UUID()
    let flaws: [SpeechFlaw]
    /// Of the voices alone, and of all that is heard.
    let voices, all: VoiceLevels
}

/// Asks which sounds and pauses are to go.
struct SpeechDialog: View {
    let question: SpeechQuestion
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<WordPlace>
    @State private var pauses: [Range<Double>] = []
    @AppStorage("speechShortensPauses") private var shortens = true
    @AppStorage("speechPauseLimit") private var limit = 1.0
    @AppStorage("speechPauseRest") private var rest = 0.5
    @AppStorage(Session.cutsOnlyVoices) private var onlyVoices = false

    init(question: SpeechQuestion) {
        self.question = question
        // A word that is said twice may be meant so.
        _chosen = State(initialValue: Set(question.flaws.filter { $0.kind == .filler }.map(\.place)))
    }

    private var words: [ClosedRange<WordPlace>] { question.flaws.filter { chosen.contains($0.place) }.map { $0.place...$0.place } }
    private var cuts: [Range<Double>] { session.project.cuts(words, pauses: shortens ? pauses : [], levels: question.voices) }

    var body: some View {
        let cuts = cuts, saved = cuts.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Konuşma temizlensin mi?")).font(.headline)
            flaws
            Form {
                Toggle(L("Uzun sessizlikleri kısalt"), isOn: $shortens)
                Group {
                    LabeledContent(L("Şundan uzunlarsa")) { slider($limit, 0.4...3) }
                    LabeledContent(L("Kalan sessizlik")) { slider($rest, 0.1...1.5) }
                }
                .disabled(!shortens)
                if session.hasOtherTracks { Toggle(L("Müzik ve öbür kanallar yerinde kalsın"), isOn: $onlyVoices) }
            }
            Text(cuts.isEmpty ? L("Çıkacak bir şey yok.") : L("%ld yerden kesilir, konuşma %@ sn kısalır.", cuts.count, String(format: "%.1f", saved))).monospacedDigit()
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Ayıkla")) {
                    dismiss()
                    session.cleanSpeech(words, pauses: shortens ? pauses : [], levels: question.voices)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(cuts.isEmpty || session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 560)
        .task(id: [limit, rest, onlyVoices ? 1 : 0]) {
            let levels = onlyVoices ? question.voices : question.all, (limit, rest) = (limit, min(rest, limit))
            let found = await Task.detached { levels.pauses(longerThan: limit, leaving: rest) }.value
            if !Task.isCancelled { pauses = found }
        }
    }

    @ViewBuilder private var flaws: some View {
        if question.flaws.isEmpty {
            Text(session.project.lyrics.isEmpty ? L("Duraksama sesleri için önce sözleri dinletin (Kanal > Sözleri dinle ve yaz…).") : L("Yazılan sözlerin içinde duraksama sesi yok."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(question.flaws) { flaw in
                        HStack {
                            Toggle(isOn: Binding(get: { chosen.contains(flaw.place) }, set: { if $0 { chosen.insert(flaw.place) } else { chosen.remove(flaw.place) } })) {
                                sentence(flaw).lineLimit(1)
                            }
                            Spacer()
                            Button { session.hear(flaw.time) } label: { Image(systemName: "play.fill").accessibilityLabel(L("Dinle")) }.buttonStyle(.borderless)
                        }
                    }
                }
                .padding(10)
            }
            .frame(height: min(220, 24 * Double(question.flaws.count) + 20))
            .background(Theme.background, in: .rect(cornerRadius: 8))
        }
    }

    private func sentence(_ flaw: SpeechFlaw) -> Text {
        let before = Text(verbatim: flaw.before.isEmpty ? "" : "… \(flaw.before) ").foregroundStyle(.secondary)
        let after = Text(verbatim: flaw.after.isEmpty ? "" : " \(flaw.after) …").foregroundStyle(.secondary)
        return before + Text(verbatim: flaw.text).bold().foregroundStyle(Theme.loop) + after
    }

    private func slider(_ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Slider(value: value, in: range)
            Text(verbatim: L("%@ sn", String(format: "%.1f", value.wrappedValue))).monospacedDigit().frame(width: 56, alignment: .trailing)
        }
    }
}

extension Session {
    static let cutsOnlyVoices = "cutsOnlyVoices"

    /// Whether something would go on under a voice that is cut alone.
    var hasOtherTracks: Bool {
        let spoken = project.spokenTracks
        return project.tracks.contains { !spoken.contains($0.id) && !$0.clips.isEmpty }
    }

    var speechIsBusy: Bool { isRecording || tuning != nil || !project.tracks.contains { $0.clips.contains { !$0.hasNotes } } }

    func choose(_ word: WordPlace, extending: Bool) {
        if !selection.isEmpty { selection = [] }
        if !selectedNotes.isEmpty { selectedNotes = [] }
        if extending, let chosen = chosenWords {
            chosenWords = min(chosen.lowerBound, word)...max(chosen.upperBound, word)
        } else {
            chosenWords = chosenWords == word...word ? nil : word...word
        }
        if project.lyrics.indices.contains(word.line), project.lyrics[word.line].words.indices.contains(word.word) { seek(project.lyrics[word.line].words[word.word].start) }
    }

    /// Plays from a little before a time.
    func hear(_ time: Double) {
        if engine.isPlaying { stop() }
        seek(max(0, time - 1.5))
        togglePlay()
    }

    func cutChosenWords() {
        guard let words = chosenWords, !speechIsBusy else { return NSSound.beep() }
        let song = project
        Task {
            guard let levels = await levels(of: song.spokenTracks, in: song), project == song else { return }
            chosenWords = nil
            cleanSpeech([words], pauses: [], levels: levels)
        }
    }

    func cleanSpeech(_ words: [ClosedRange<WordPlace>], pauses: [Range<Double>], levels: VoiceLevels) {
        let only = UserDefaults.standard.bool(forKey: Self.cutsOnlyVoices) && hasOtherTracks ? project.spokenTracks : nil
        change { $0.cut(words, pauses: pauses, of: only, levels: levels) }
    }

    func askSpeech() {
        guard !speechIsBusy else { return NSSound.beep() }
        let song = project
        Task {
            guard let voices = await levels(of: song.spokenTracks, in: song), let all = await levels(of: nil, in: song), project == song else { return }
            askingSpeech = SpeechQuestion(flaws: song.speechFlaws, voices: voices, all: all)
        }
    }

    /// How loud these tracks are over the song, or all of them. A file is read
    /// once.
    private func levels(of only: Set<UUID>?, in song: Project) async -> VoiceLevels? {
        let heard = Set(song.heardTracks.map(\.id))
        let clips = song.tracks.filter { only?.contains($0.id) ?? heard.contains($0.id) }.flatMap(\.clips).filter { !$0.mute }
        let files = clips.reduce(into: [UUID: URL]()) { files, clip in clip.file.flatMap(song.file).map { files[$0.id] = $0.url } }
        let new = Set(files.values).filter { fileLevels[$0] == nil }
        // Until it is all done, so that nothing else begins in between.
        tuning = (L("Konuşma dinleniyor…"), 0)
        defer { tuning = nil }
        if !new.isEmpty {
            for (index, url) in new.enumerated() {
                guard let levels = try? await Task.detached(priority: .userInitiated, operation: { try SoundFile.levels(of: url) }).value else {
                    errorMessage = L("“%@” okunamadı.", url.lastPathComponent)
                    return nil
                }
                fileLevels[url] = levels
                if job.isStopped { return nil }
                tuning?.progress = Double(index + 1) / Double(new.count)
            }
        }
        let known = fileLevels
        return await Task.detached {
            var levels = VoiceLevels(length: song.length)
            for clip in clips {
                if let url = clip.file.flatMap({ files[$0] }), let file = known[url] { levels.add(file, of: clip) } else if clip.hasNotes { levels.add(clip.start..<clip.end) }
            }
            return levels
        }.value
    }
}
