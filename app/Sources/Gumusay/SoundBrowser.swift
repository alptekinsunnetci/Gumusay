// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import GumusayCore
import SwiftUI

/// The sounds in the folders that somebody chose, and the one that is heard
/// before it is taken. It plays beside the song, not through its mixer.
@MainActor
final class SoundDesk: ObservableObject {
    static let shared = SoundDesk()
    /// Where macOS puts the loops of GarageBand and Logic.
    static let appleLoops = URL(filePath: "/Library/Audio/Apple Loops")

    @Published private(set) var folders: [URL] = (UserDefaults.standard.stringArray(forKey: "soundFolders") ?? []).map { URL(filePath: $0) }
    @Published private(set) var library = SoundLibrary.empty
    @Published private(set) var isLooking = false
    /// What is known of the chosen one.
    @Published private(set) var chosen: Chosen?
    @Published private(set) var isPlaying = false
    @Published var fitsTempo = UserDefaults.standard.object(forKey: "soundsFitTempo") as? Bool ?? true {
        didSet { UserDefaults.standard.set(fitsTempo, forKey: "soundsFitTempo") }
    }
    @Published var fitsKey = UserDefaults.standard.object(forKey: "soundsFitKey") as? Bool ?? true {
        didSet { UserDefaults.standard.set(fitsKey, forKey: "soundsFitKey") }
    }

    struct Chosen {
        let item: SoundLibrary.Item
        var length: Double?
        var says: SoundName
        var waveform: Waveform?
    }

    private var player: AVAudioPlayer?
    private var ending: Task<Void, Never>?
    private var looking: Task<Void, Never>?

    // MARK: Folders

    func addFolder() {
        let panel = NSOpenPanel()
        (panel.canChooseDirectories, panel.canChooseFiles, panel.allowsMultipleSelection) = (true, false, true)
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func add(_ new: [URL]) { set(folders + new.filter { !folders.contains($0) }) }
    func remove(_ folder: URL) { set(folders.filter { $0 != folder }) }

    private func set(_ new: [URL]) {
        folders = new
        UserDefaults.standard.set(new.map(\.path), forKey: "soundFolders")
        look()
    }

    /// For pictures: a folder for this time only, with its first sound chosen.
    private(set) var choosesFirst = false
    func show(_ folder: URL) {
        (folders, choosesFirst) = ([folder], true)
        look()
    }

    func look() {
        looking?.cancel()
        isLooking = true
        looking = Task { [folders] in
            let work = Task.detached(priority: .userInitiated) { SoundLibrary(folders: folders) { !Task.isCancelled } }
            let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            (library, isLooking) = (found, false)
        }
    }

    // MARK: Hearing one

    func choose(_ item: SoundLibrary.Item?, in session: Session) {
        guard item?.id != chosen?.item.id else { return }
        stop()
        guard let item else { return chosen = nil }
        chosen = Chosen(item: item, says: SoundName(item.name))
        guard !item.isMidi else { return }
        if let player = try? AVAudioPlayer(contentsOf: item.url) {
            self.player = player
            chosen?.length = player.duration
            chosen?.says = SoundName(item.name, length: player.duration)
            play(in: session)
        }
        Task {
            let waveform = await Task.detached(priority: .userInitiated) { try? Waveform(file: item.url) }.value
            if chosen?.item.id == item.id { chosen?.waveform = waveform }
        }
    }

    func toggle(in session: Session) { if isPlaying { stop() } else { play(in: session) } }

    func stop() {
        ending?.cancel()
        player?.stop()
        isPlaying = false
    }

    /// As fast as the song, if it is to fit. While the song plays, a loop waits
    /// for the next bar.
    private func play(in session: Session) {
        guard let player, !session.isRecording else { return }
        let map = session.project.tempoMap, here = session.playback.position, speed = session.practiceSpeed
        var rate = 1.0
        if fitsTempo, let own = chosen?.says.bpm { rate = min(max(0.5, map.tempo(at: here).bpm * speed / own), 2) }
        player.enableRate = true
        player.rate = Float(rate)
        player.currentTime = 0
        let isLoop = chosen?.says.bpm != nil
        player.numberOfLoops = isLoop ? -1 : 0
        player.prepareToPlay()
        if isLoop, session.playback.isPlaying {
            player.play(atTime: player.deviceCurrentTime + max(0, map.barEnd(at: here + 0.05) - here) / speed)
        } else {
            player.play()
        }
        isPlaying = true
        guard !isLoop else { return }
        ending?.cancel()
        ending = Task {
            try? await Task.sleep(for: .seconds(player.duration / rate + 0.1))
            if !Task.isCancelled { isPlaying = false }
        }
    }

    // MARK: Taking one

    /// How a file is to suit the song. Those from elsewhere stay as they are.
    func fit(_ file: URL, length: Double, key: Key?) -> SoundFit {
        guard knows(file) else { return SoundFit() }
        return SoundFit(SoundName(file.deletingPathExtension().lastPathComponent, length: length), tempo: fitsTempo, key: fitsKey ? key : nil)
    }
}

extension SoundDesk {
    func knows(_ file: URL) -> Bool {
        let path = file.standardizedFileURL.path
        return folders.contains { path.hasPrefix($0.standardizedFileURL.path + "/") }
    }
}

@MainActor
enum SoundWindow {
    private static let panel = SidePanel()

    static func toggle(session: Session) {
        let desk = SoundDesk.shared
        panel.toggle(L("Sesler"), at: { NSPoint(x: $0.maxX - $1.width - 24, y: $0.maxY - 130) }, resizes: true, closed: { desk.stop() }) {
            SoundPanel(session: session, desk: desk)
        }
        if panel.isOpen { desk.look() }
    }
}

private struct SoundPanel: View {
    @ObservedObject var session: Session
    @ObservedObject var desk: SoundDesk
    @State private var wanted = ""
    @State private var found: [SoundLibrary.Item] = []
    @State private var selected: URL?
    /// More would only make the list slow; nobody reads them.
    private static let most = 1000

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Ara"), text: $wanted).textFieldStyle(.plain)
                if desk.isLooking { ProgressView().controlSize(.small) }
                Menu {
                    ForEach(desk.folders, id: \.self) { folder in Button(L("“%@” klasörünü çıkar", folder.lastPathComponent)) { desk.remove(folder) } }
                    if !desk.folders.isEmpty { Divider() }
                    folderButtons
                    Button(L("Yeniden tara")) { desk.look() }.disabled(desk.folders.isEmpty)
                } label: { Image(systemName: "folder") }
                    .menuStyle(.borderlessButton).fixedSize().named(L("Klasörler"))
            }
            .padding(10)
            Divider()
            if desk.folders.isEmpty {
                empty
            } else {
                list
                Divider()
                ChosenSound(session: session, desk: desk) { take(selected) }
            }
        }
        .frame(minWidth: 320, idealWidth: 380, maxWidth: .infinity, minHeight: 320, idealHeight: 560, maxHeight: .infinity)
        .background(Theme.panel)
        .onAppear { search() }
        .onChange(of: wanted) { search() }
        .onChange(of: desk.library) {
            search()
            if desk.choosesFirst { selected = found.first?.url }
        }
        .onChange(of: selected) { _, url in desk.choose(found.first { $0.url == url }, in: session) }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text(L("Seslerinizin olduğu klasörleri seçin: döngüler, davul sesleri, efektler, MIDI dosyaları.")).multilineTextAlignment(.center).foregroundStyle(.secondary)
            folderButtons
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var folderButtons: some View {
        Button(L("Klasör ekle…")) { desk.addFolder() }
        if FileManager.default.fileExists(atPath: SoundDesk.appleLoops.path), !desk.folders.contains(SoundDesk.appleLoops) {
            Button(L("Bu Mac'teki Apple Loops")) { desk.add([SoundDesk.appleLoops]) }
        }
    }

    private var list: some View {
        List(selection: $selected) {
            ForEach(found.prefix(Self.most)) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.isMidi ? "pianokeys" : "waveform").foregroundStyle(.secondary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Text(item.folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .draggable(item.url)
                .tag(item.url)
            }
            if found.count > Self.most || desk.library.isCut {
                Text(L("Daha fazlası var; aramayı daraltın.")).font(.callout).foregroundStyle(.secondary)
            } else if found.isEmpty, !desk.isLooking {
                Text(L("Böyle bir ses yok.")).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: URL.self) { files in
            Button(L("Çalma çizgisine ekle")) { take(files.first) }.disabled(files.isEmpty)
            Button(L("Finder'da göster")) { NSWorkspace.shared.activateFileViewerSelecting(Array(files)) }.disabled(files.isEmpty)
        } primaryAction: { take($0.first) }
    }

    private func search() { found = desk.library.search(wanted) }

    private func take(_ file: URL?) {
        guard let file else { return }
        desk.stop()
        let time = session.project.clips.isEmpty ? 0 : session.snapped(session.playback.position)
        session.place([file], on: session.trackInHand, at: time)
    }
}

/// What is heard now, and how it is to suit the song.
private struct ChosenSound: View {
    @ObservedObject var session: Session
    @ObservedObject var desk: SoundDesk
    let take: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WaveformTile(waveform: desk.chosen?.waveform, start: 0, pointsPerSecond: 300 / max(0.1, desk.chosen?.length ?? 1))
                .frame(maxWidth: .infinity).frame(height: 44)
                .frame(width: 300, alignment: .leading).clipped()
            HStack {
                Button { desk.toggle(in: session) } label: { Image(systemName: desk.isPlaying ? "stop.fill" : "play.fill") }
                    .disabled(desk.chosen?.length == nil).named(desk.isPlaying ? L("Durdur") : L("Dinle"))
                Text(facts).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button(L("Ekle")) { take() }.disabled(desk.chosen == nil || session.isRecording).help(L("Çalma çizgisine ekle"))
            }
            HStack(spacing: 14) {
                Toggle(L("Tempoya uydur"), isOn: $desk.fitsTempo).help(L("Adında temposu yazan veya tam ölçülere denk gelen sesler şarkının temposunu izler"))
                Toggle(L("Tona uydur"), isOn: $desk.fitsKey).help(L("Adında tonu yazan sesler şarkının tonuna taşınır"))
            }
            .font(.callout)
        }
        .padding(12)
    }

    /// "0:08 · 120 bpm · Am".
    private var facts: String {
        guard let chosen = desk.chosen else { return "" }
        var parts: [String] = []
        if let length = chosen.length { parts.append(length < 10 ? L("%@ sn", length.formatted(.number.precision(.fractionLength(1)))) : String(format: "%d:%02d", Int(length) / 60, Int(length) % 60)) }
        if let bpm = chosen.says.bpm { parts.append("\(bpm.formatted()) bpm") }
        if let key = chosen.says.key { parts.append(key.symbol) }
        return parts.joined(separator: " · ")
    }
}

extension Session {
    /// Puts files where they were dropped: the first on this track if it is
    /// free there, the others below it.
    func place(_ files: [URL], on track: UUID?, at time: Double) {
        let isSong = { (file: URL) in [DAWProjectFile.fileExtension, ProjectPackage.fileExtension].contains(file.pathExtension.lowercased()) }
        guard !files.contains(where: isSong) else { return open(files) }
        // A song of its own is listened to, for its tempo.
        guard !project.tracks.isEmpty || files.contains(where: SoundDesk.shared.knows) else { return add(files) }
        // What is no single sound is added as from the menu.
        let whole = files.filter { VideoFile.fileExtensions.union(ScoreFile.fileExtensions).contains($0.pathExtension.lowercased()) }
        if !whole.isEmpty { add(whole) }
        let files = files.filter { !whole.contains($0) }
        guard !files.isEmpty else { return }
        var failed: [String] = [], new: Set<UUID> = []
        change { project in
            var track = track
            for file in files {
                let name = file.deletingPathExtension().lastPathComponent
                if ["mid", "midi"].contains(file.pathExtension.lowercased()) {
                    guard let midi = try? MidiFile(data: Data(contentsOf: file)), !midi.parts.isEmpty else {
                        failed.append(file.lastPathComponent)
                        continue
                    }
                    let known = Set(project.clips.map(\.id))
                    project.add(midi, name: name, instrument: instrument)
                    let added = Set(project.clips.map(\.id)).subtracting(known)
                    project.moveClips(added, by: project.tempoMap.barStart(at: time), tracks: 0)
                    new.formUnion(added)
                } else if let length = engine.length(of: file) {
                    let fit = SoundDesk.shared.fit(file, length: length, key: project.key)
                    // The first loop says how fast the song is.
                    if project.clips.isEmpty, project.tempo == Tempo(), let bpm = fit.bpm { project.setTempo(Tempo(bpm: bpm)) }
                    guard let clip = project.addClip(project.addFile(lasting(file).path, length: length), named: name, on: track, at: time, fit: fit) else { continue }
                    new.insert(clip)
                    track = project.trackIndex(ofClip: clip).map { project.tracks[$0].id }
                } else {
                    failed.append(file.lastPathComponent)
                }
            }
        }
        if !new.isEmpty { selection = new }
        if !failed.isEmpty { errorMessage = L("Şu dosyalar açılamadı: %@", failed.joined(separator: ", ")) }
    }
}
