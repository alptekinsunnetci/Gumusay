// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Chooses chords and the band that plays them. The song has the band already
/// while the window is open, so that it can be heard; giving up takes it away.
struct BandDialog: View {
    let question: Session.BandQuestion
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var usesOwn: Bool
    @State private var key: Key
    @State private var progression: String?
    @State private var text: String
    @State private var repeats = 2
    @State private var style: String
    @State private var silent: Set<BandRole> = []

    init(question: Session.BandQuestion) {
        self.question = question
        let key = question.base.key ?? Key(note: 0, minor: false), styles = question.styles
        let first = ChordProgression.all.first { $0.minor == key.minor }
        _usesOwn = State(initialValue: question.base.chordSpans.isEmpty)
        _key = State(initialValue: key)
        _progression = State(initialValue: first?.id)
        _text = State(initialValue: first?.line(in: key).text(in: key) ?? "")
        _style = State(initialValue: question.style ?? styles.first?.id ?? "")
        if let chords = question.chords {
            _usesOwn = State(initialValue: true)
            _progression = State(initialValue: nil)
            _text = State(initialValue: chords)
        }
        if let melody = question.melody {
            (_usesOwn, _progression, _repeats) = (State(initialValue: true), State(initialValue: nil), State(initialValue: 1))
            (_key, _text) = (State(initialValue: melody.key), State(initialValue: melody.line(.simple).text(in: melody.key)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question.melody == nil ? L("Eşlik eden orkestra") : L("Ezginize uyan akorlar")).font(.headline)
            if question.styles.isEmpty {
                Text(L("Bu ölçü (%@) için bir tarz yok.", signature)).foregroundStyle(.secondary)
            } else {
                chords
                Divider()
                band
                Text(L("Her çalan, notalarını sonradan değiştirebileceğiniz bir kanal olur. Kanallar şarkıya şimdiden eklendi: çalarken seçimlerinizi değiştirip dinleyebilirsiniz."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                ListenButton(playback: session.playback) { session.playBand(from: question) }
                    .disabled(wish == nil)
                Spacer()
                Button(L("İptal")) { close(keeping: false) }.keyboardShortcut(.cancelAction)
                Button(L("Ekle")) { close(keeping: true) }.keyboardShortcut(.defaultAction).disabled(wish == nil)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { session.tryBand(wish, for: question) }
        .onChange(of: wish) { _, wish in session.tryBand(wish, for: question) }
        .interactiveDismissDisabled()
    }

    private var signature: String {
        let tempo = session.project.tempo(at: question.start)
        return "\(tempo.beats)/\(tempo.unit)"
    }

    // MARK: Chords

    private var hasChords: Bool { !question.base.chordSpans.isEmpty }

    @ViewBuilder private var chords: some View {
        if hasChords {
            Picker(L("Akorlar"), selection: $usesOwn) {
                Text(L("Şarkının akorları")).tag(false)
                Text(L("Yeni akorlar")).tag(true)
            }
            .pickerStyle(.segmented).fixedSize()
        }
        if usesOwn {
            HStack(spacing: 12) {
                Picker(L("Ton"), selection: Binding(get: { key }, set: { change(to: $0) })) {
                    ForEach(Key.all.filter { !$0.minor }, id: \.self) { Text($0.name).tag($0) }
                    Divider()
                    ForEach(Key.all.filter(\.minor), id: \.self) { Text($0.name).tag($0) }
                }
                .fixedSize()
                if let melody = question.melody {
                    suggestions(melody.with(key))
                } else {
                    Picker(L("Yürüyüş"), selection: Binding(get: { progression }, set: { choose($0) })) {
                        if progression == nil { Text(L("Kendi akorlarım")).tag(String?.none) }
                        ForEach(ChordProgression.all.filter { $0.minor == key.minor }) { Text($0.title ?? $0.steps).tag(String?.some($0.id)) }
                    }
                }
            }
            TextField(L("Akorlar"), text: Binding(get: { text }, set: { new in
                guard new != text else { return }
                (text, progression) = (new, nil)
            }), axis: .vertical)
                .lineLimit(1...3).textFieldStyle(.roundedBorder).labelsHidden()
            HStack {
                note.font(.callout)
                Spacer()
                if question.melody == nil { Stepper(value: $repeats, in: 1...16) { Text(L("%d kez", repeats)).monospacedDigit() }.fixedSize() }
            }
        }
    }

    /// Which chords would go with the melody.
    private func suggestions(_ melody: MelodyChords) -> some View {
        let all = melody.suggestions.map { (taste: $0.taste, text: $0.line.text(in: key)) }
        return Picker(L("Ezgiye uyan akorlar"), selection: Binding(get: { all.contains { $0.text == text } ? text : "" }, set: { if !$0.isEmpty { text = $0 } })) {
            if !all.contains(where: { $0.text == text }) { Text(L("Kendi akorlarım")).tag("") }
            ForEach(all, id: \.text) { Text($0.taste.name).tag($0.text) }
        }
    }

    @ViewBuilder private var note: some View {
        if let line = ChordLine(text) {
            let bar = session.project.tempoMap.rulerText(question.start)
            Text(L("%d ölçü, %@. ölçüden başlar", line.bars.count * repeats, bar)).foregroundStyle(.secondary)
        } else if let word = ChordLine.unknown(in: text) {
            Text(L("“%@” bilinen bir akor değil.", word)).foregroundStyle(.orange)
        } else {
            Text(L("Her ölçüye bir akor yazın: Am F C G. Bir ölçüde ikisi için: Am | F G | C")).foregroundStyle(.secondary)
        }
    }

    private func change(to new: Key) {
        let old = key
        key = new
        if let melody = question.melody {
            // The same taste, if one was chosen.
            let taste = melody.with(old).suggestions.first { $0.line.text(in: old) == text }?.taste ?? .simple
            text = melody.with(new).line(taste).text(in: new)
            return
        }
        if let id = progression, let same = ChordProgression.all.first(where: { $0.id == id }), same.minor == new.minor {
            choose(id)
        } else if progression != nil {
            choose(ChordProgression.all.first { $0.minor == new.minor }?.id)
        } else if let line = ChordLine(text), old.minor == new.minor {
            text = line.transposed(by: new.note - old.note).text(in: new)
        }
    }

    private func choose(_ id: String?) {
        guard let found = ChordProgression.all.first(where: { $0.id == id }) else { return }
        (progression, text) = (id, found.line(in: key).text(in: key))
    }

    // MARK: Band

    private var chosen: BandStyle? { question.styles.first { $0.id == style } }

    private var band: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(L("Tarz"), selection: $style) {
                ForEach(question.styles) { style in
                    let signature = style.rhythm.signature
                    Text(signature == "4/4" || style.name.contains(signature) ? style.name : "\(style.name) · \(signature)").tag(style.id)
                }
            }
            .fixedSize()
            if let chosen {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(chosen.roles) { role in
                        GridRow {
                            Toggle(role.name, isOn: Binding(get: { !silent.contains(role) }, set: { on in
                                if on { silent.remove(role) } else { silent.insert(role) }
                            }))
                            Text(session.instrument(for: role, chosen.plugins(for: role)).name).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    /// nil if there is nothing to play.
    private var wish: Project.BandWish? {
        guard let chosen else { return nil }
        let line = usesOwn ? ChordLine(text) : nil, roles = Set(chosen.roles).subtracting(silent)
        guard !roles.isEmpty, line != nil || !usesOwn else { return nil }
        return Project.BandWish(style: chosen, roles: roles, line: line, repeats: repeats, start: question.start, key: usesOwn ? key : nil)
    }

    private func close(keeping: Bool) {
        session.finishBand(question, keeping: keeping)
        dismiss()
    }
}

private struct ListenButton: View {
    @ObservedObject var playback: Session.Playback
    let play: () -> Void

    var body: some View {
        Button { play() } label: { Label(playback.isPlaying ? L("Durdur") : L("Dinle"), systemImage: playback.isPlaying ? "stop.fill" : "play.fill") }
    }
}

extension Session {
    struct BandQuestion: Identifiable {
        let id = UUID()
        /// The project without the band.
        var base: Project
        let start: Double
        let styles: [BandStyle]
        var style, chords: String?
        /// If the chords are to go with one.
        var melody: MelodyChords?
    }

    /// Finds chords for the melody of a clip, and lets a band play them to it.
    func askMelody(for id: UUID) {
        guard !isRecording, !isWorking, let clip = project.clip(id), let row = project.trackIndex(ofClip: id), project.tracks[row].instrument?.isDrums != true else { return NSSound.beep() }
        let name = project.tracks[row].name
        func ask(_ found: (start: Double, chords: MelodyChords)?) {
            guard let found else {
                errorMessage = L("“%@” içinde tek sesli bir ezgi duyulmadı. Bir ezgi söyleyin, ıslıkla çalın veya notalarını yazın.", name)
                return
            }
            players = [:]
            askingBand = BandQuestion(base: project, start: found.start, styles: project.bandStyles(at: found.start), melody: found.chords)
        }
        if clip.hasNotes { return ask(project.melody(of: clip)) }
        guard let file = clip.file.flatMap(project.file) else { return NSSound.beep() }
        let part = clip.heardPart
        guard part.upperBound - part.lowerBound <= LoadedSound.longest else {
            errorMessage = L("Bu en çok 10 dakikalık kayıtta yapılabilir. Klipleri önce bölün veya daha azını seçin.")
            return
        }
        tuning = (L("“%@” dinleniyor…", name), 0)
        Task { [opened = opened] in
            let report = tuningReport
            let heard = try? await Task.detached(priority: .userInitiated) {
                PitchCorrection(try LoadedSound(file.url, from: part.lowerBound, length: part.upperBound - part.lowerBound).pitch { try report($0) }, scale: nil)
            }.value
            defer { tuning = nil }
            // What is recorded meanwhile goes first: trying a band stops it.
            guard (try? await recordingEnds(in: opened, job: job)) != nil else { return }
            // It may be gone or changed in the meantime.
            guard project.clip(id) == clip else { return }
            ask(heard.flatMap { project.melody(of: clip, heard: ($0, part.lowerBound)) })
        }
    }

    func askBand(style: String? = nil, chords: String? = nil) {
        guard !isRecording else { return NSSound.beep() }
        // Where the playhead is, and at the beginning of an empty song.
        let start = project.clips.isEmpty ? 0 : project.tempoMap.barStart(at: playback.position)
        players = [:]
        askingBand = BandQuestion(base: project, start: start, styles: project.bandStyles(at: start), style: style, chords: chords)
    }

    /// The song with this band instead of the last one that was tried.
    func tryBand(_ wish: Project.BandWish?, for question: BandQuestion) {
        guard let asked = askingBand, asked.id == question.id else { return } // of another project
        // Its own copy: the project can be moved in the Finder meanwhile.
        var new = asked.base, band: [BandRole: Project.Track] = [:]
        if let wish { band = new.addBand(wish, keeping: players, instrument: instrument) }
        // One that is silent for now keeps its track for when it plays again.
        players.merge(band) { $1 }
        new.loop = project.loop
        change(gesture: "band") { $0 = new }
        guard let wish else { return }
        for (role, volume) in levels(of: band, style: wish.style.id, tried: true) { players[role]?.volume = volume }
    }

    func finishBand(_ question: BandQuestion, keeping: Bool) {
        guard askingBand?.id == question.id else { return }
        if !keeping {
            if engine.isPlaying { stop() }
            cancel(gesture: "band")
        }
        endGesture()
        players = [:]
    }

    /// For pictures and checks: the first chords of a key in a style.
    func addBandExample(style id: String) {
        guard let style = project.bandStyles(at: 0).first(where: { $0.id == id }) else { return }
        let key = project.key ?? Key(note: 9, minor: true), line = ChordProgression.all.first { $0.minor == key.minor }?.line(in: key)
        var band: [BandRole: Project.Track] = [:]
        change(gesture: "band") { band = $0.addBand(.init(style: style, line: line, key: key), instrument: instrument) }
        _ = levels(of: band, style: id, tried: false)
        endGesture()
    }

    /// A whole song to listen to and to take apart. As long as nothing is
    /// changed, there is nothing to save.
    func openExample() {
        guard confirmClosing() else { return }
        let song = ExampleSong(instrument: instrument)
        replace(with: song.project, saved: song.project, package: nil)
        _ = levels(of: song.band, style: "pop", tried: false)
        // The melody is a little louder than the guitar would be in its place.
        if let track = project.tracks.first(where: { $0.id == song.melody }), let level = levels(of: [.arpeggio: track], style: "example", tried: false)[.arpeggio] {
            change(gesture: "band") { $0.update(track: track.id) { $0.volume = min(level + 3, Project.loudest) } }
        }
        let ready = project
        replace(with: ready, saved: ready, package: nil)
        RemarksWindow.show(session: self)
    }

    /// Hears each player for a moment and sets the faders so that all of them
    /// are heard, whatever instruments they have. Those that were `tried`
    /// before keep theirs.
    private func levels(of band: [BandRole: Project.Track], style: String, tried: Bool) -> [BandRole: Double] {
        let new = band.filter { !tried || !leveled.contains($0.value.id) }
        guard !new.isEmpty else { return [:] }
        let isPlaying = engine.isPlaying, position = playback.position
        if isPlaying { stop() }
        let file = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        var volumes: [BandRole: Double] = [:]
        for (role, track) in new {
            let instrument = "\(style)/\(role)/\(track.instrument?.plugin ?? "")"
            if bandSounds[instrument] == nil, (try? mix(project.tasting(track.id), to: file)) != nil { bandSounds[instrument] = try? SoundFile.listen(to: file) }
            guard let sound = bandSounds[instrument] else { continue }
            volumes[role] = role.volume(for: sound)
            leveled.insert(track.id)
        }
        change(gesture: "band") { project in
            for (role, volume) in volumes { if let track = new[role] { project.update(track: track.id) { $0.volume = volume } } }
        }
        if isPlaying { seek(position); togglePlay() }
        return volumes
    }

    func playBand(from question: BandQuestion) {
        if !engine.isPlaying { seek(project.tempoMap.start(ofBar: question.base.tempoMap.bar(at: question.start))) }
        togglePlay()
    }

    /// The first of these that there is; the last ones are our own.
    func instrument(for role: BandRole, _ wanted: [String]) -> Project.Effect {
        let plugin = wanted.lazy.compactMap { id in self.instruments.first { $0.identifier == id } }.first
        return Project.Effect(plugin: plugin?.identifier ?? wanted.last ?? "", name: plugin?.name ?? role.name)
    }
}
