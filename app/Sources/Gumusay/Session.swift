// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import GumusayEngine
import UniformTypeIdentifiers

/// The open project: every change goes through `change`, which keeps the
/// engine, undo and the recovery copy in step with it.
@MainActor
final class Session: ObservableObject {
    static let shared = Session()

    /// What changes many times a second, apart from the rest so that the
    /// tracks are not drawn again each time.
    @MainActor
    final class Playback: ObservableObject {
        @Published fileprivate(set) var isPlaying = false
        @Published fileprivate(set) var position = 0.0
        @Published fileprivate(set) var levels: [UUID: Double] = [:]
    }

    @Published private(set) var project = Project()
    @Published private(set) var package: ProjectPackage?
    @Published private(set) var recentProjects: [URL] = NSDocumentController.shared.recentDocumentURLs
    @Published private(set) var waveforms: [UUID: Waveform] = [:]
    /// The selected clips.
    @Published var selection: Set<UUID> = []
    /// The track whose name is being edited.
    @Published var renaming: UUID?
    @Published var pointsPerSecond = 40.0
    @Published var errorMessage: String?
    let playback = Playback()
    let engine: AudioEngine

    private var history = History()
    /// The project as it is on disk.
    private var saved = Project()
    private let recovery: RecoveryStore
    private var recoveryTask: Task<Void, Never>?
    private var timer: Timer?

    private init() {
        let folder = URL.applicationSupportDirectory.appending(path: "Gumusay")
        engine = AudioEngine(settingsFolder: folder)
        recovery = RecoveryStore(folder: folder.appending(path: "Recovery"))
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common) // also while a menu is open
        self.timer = timer
    }

    /// The app quits; the user has been asked before.
    func close() {
        timer?.invalidate()
        recoveryTask?.cancel()
        recovery.clear()
        engine.close()
    }

    private func poll() {
        let playing = engine.isPlaying
        if playback.isPlaying != playing { playback.isPlaying = playing }
        let position = engine.position
        if playback.position != position { playback.position = position }
        if playing, position > project.length + 1 { stop() } // a second for echoes to fade
        var levels: [UUID: Double] = [:]
        for track in project.tracks {
            // A meter falls slowly, so that short peaks can be seen.
            levels[track.id] = max(engine.level(of: track.id), (playback.levels[track.id] ?? -100) - 2, -100)
        }
        if playback.levels != levels { playback.levels = levels }
    }

    // MARK: - Changes

    /// Changes the project so that it can be undone. The steps of one
    /// `gesture`, up to `endGesture`, are undone together.
    private func change(gesture: String? = nil, _ body: (inout Project) -> Void) {
        var new = project
        body(&new)
        guard new != project else { return }
        history.record(withStates(goingTo: new), gesture: gesture)
        show(new)
    }

    func endGesture() { history.endGesture() }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func undo() {
        guard let old = history.undo(from: engine.withEffectStates(project)) else { return }
        show(old)
    }

    func redo() {
        guard let new = history.redo(from: engine.withEffectStates(project)) else { return }
        show(new)
    }

    /// When an effect goes, its settings have to come back with it.
    private func withStates(goingTo new: Project) -> Project {
        let kept = Set(new.effects.map(\.id))
        return project.effects.allSatisfy { kept.contains($0.id) } ? project : engine.withEffectStates(project)
    }

    private func show(_ new: Project) {
        project = new
        selection.formIntersection(new.clips.map(\.id))
        let failed = engine.apply(new)
        if !failed.isEmpty { errorMessage = L("Şunlar yüklenemedi: %@", failed.joined(separator: ", ")) }
        for file in new.usedFiles where waveforms[file.id] == nil { loadWaveform(of: file) }
        scheduleRecovery()
    }

    private func loadWaveform(of file: Project.AudioFile) {
        waveforms[file.id] = Waveform(peaks: [], peaksPerSecond: 1) // it is on its way
        Task {
            let waveform = await Task.detached(priority: .userInitiated) { try? Waveform(file: file.url) }.value
            if let waveform { waveforms[file.id] = waveform }
        }
    }

    // MARK: - Tracks

    func add(_ files: [URL]) {
        var failed: [String] = []
        change { project in
            for file in files {
                if let length = engine.length(of: file) {
                    let audio = project.addFile(file.path, length: length)
                    project.addTrack(name: file.deletingPathExtension().lastPathComponent, file: audio)
                } else {
                    failed.append(file.lastPathComponent)
                }
            }
        }
        if !failed.isEmpty {
            errorMessage = L("Şu dosyalar açılamadı: %@", failed.joined(separator: ", "))
        }
    }

    /// Puts stems below the track of the song, or at the end if it is gone.
    func addStems(_ stems: [(stem: Stem, file: URL)], of request: StemRequest) {
        change { project in
            let parts = stems.compactMap { stem, url in
                engine.length(of: url).map { (name: "\(stem.name) · \(request.name)", file: project.addFile(url.path, length: $0)) }
            }
            if project.tracks.contains(where: { $0.id == request.track }) {
                project.addStems(parts, of: request.file.id, below: request.track)
            } else {
                for part in parts { project.addTrack(name: part.name, file: part.file) }
            }
        }
    }

    /// The song on a track: the file of its selected clip, or of its first.
    func stemRequest(for track: Project.Track) -> StemRequest? {
        guard let clip = track.clips.first(where: { selection.contains($0.id) }) ?? track.clips.first,
              let file = project.file(clip.file) else { return nil }
        return StemRequest(track: track.id, name: track.name, file: file)
    }

    func remove(track id: UUID) { change { $0.tracks.removeAll { $0.id == id } } }
    func move(track id: UUID, by places: Int) { change { $0.moveTrack(id, by: places) } }

    func rename(track id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { change { $0.update(track: id) { $0.name = name } } }
    }

    func setVolume(_ db: Double, of id: UUID) {
        change(gesture: "volume \(id)") { $0.update(track: id) { $0.volume = db } }
    }

    func setPan(_ pan: Double, of id: UUID) {
        let pan = abs(pan) < 0.05 ? 0 : pan // the centre is easy to hit
        change(gesture: "pan \(id)") { $0.update(track: id) { $0.pan = pan } }
    }

    func toggleMute(_ id: UUID) { change { $0.update(track: id) { $0.mute.toggle() } } }
    func toggleSolo(_ id: UUID) { change { $0.update(track: id) { $0.solo.toggle() } } }

    // MARK: - Clips

    func moveSelection(by seconds: Double, tracks: Int) { change { $0.moveClips(selection, by: seconds, tracks: tracks) } }
    func trim(_ clip: UUID, _ edge: TimelineMath.TrimEdge, to time: Double) { change { $0.trimClip(clip, edge, to: time) } }
    func splitAtPlayhead() { change { $0.splitClips(selection, at: playback.position) } }
    func deleteSelection() { change { $0.removeClips(selection) } }
    func toggleMuteOfSelection() { change { $0.toggleMute(clips: selection) } }
    func selectAll() { selection = Set(project.clips.map(\.id)) }

    func duplicateSelection() {
        var copies: Set<UUID> = []
        change { copies = $0.duplicateClips(selection) }
        selection = copies
    }

    /// Where a dragged edge snaps to: the edges of the other clips, the
    /// playhead and the beginning.
    func snapTargets(without ids: Set<UUID>) -> [Double] {
        [0, playback.position] + project.clips.filter { !ids.contains($0.id) }.flatMap { [$0.start, $0.end] }
    }

    // MARK: - Effects

    func addEffect(_ plugin: AudioEngine.Plugin, to id: UUID) {
        let effect = Project.Effect(plugin: plugin.identifier, name: plugin.name)
        var new = project
        new.update(track: id) { $0.effects.append(effect) }
        guard engine.apply(new).isEmpty else {
            engine.apply(project) // without it again
            errorMessage = L("%@ eklentisi açılamadı.", plugin.name)
            return
        }
        change { $0 = new }
        engine.showEffect(effect.id)
    }

    func removeEffect(_ effect: UUID, of id: UUID) {
        change { $0.update(track: id) { $0.effects.removeAll { $0.id == effect } } }
    }

    func showEffect(_ effect: UUID) { engine.showEffect(effect) }

    // MARK: - Playback

    func togglePlay() {
        if engine.isPlaying {
            stop()
        } else if engine.deviceName == nil {
            errorMessage = L("Ses çıkışı bulunamadı.")
        } else if project.length > 0 {
            if engine.position >= project.length { engine.position = 0 }
            engine.play()
        }
    }

    func stop() { engine.stop() }

    func seek(_ position: Double) { engine.position = max(0, position) }

    // MARK: - Projects

    static let projectType = UTType(exportedAs: "net.sunnetci.gumusay.project", conformingTo: .package)

    var name: String { package?.name ?? L("Adsız") }
    var isEdited: Bool { project.tracks != saved.tracks }

    /// Shows a project in place of the open one.
    private func replace(with new: Project, saved: Project, package: ProjectPackage?) {
        StemSplitter.shared.cancel()
        stop()
        seek(0)
        history = History()
        selection = []
        waveforms = [:]
        self.package = package
        self.saved = saved
        show(new)
        if new == saved { // plug-ins may write the same settings in another way
            project = engine.withEffectStates(project)
            self.saved = project
        }
    }

    func newProject() {
        if confirmClosing() { replace(with: Project(), saved: Project(), package: nil) }
    }

    func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.projectType]
        if panel.runModal() == .OK, let url = panel.url { open([url]) }
    }

    /// Opens a project, or adds audio files to the open one.
    func open(_ urls: [URL]) {
        guard let url = urls.first(where: { $0.pathExtension == ProjectPackage.fileExtension }) else { return add(urls) }
        do {
            let package = ProjectPackage(url: url)
            let project = try package.read()
            guard confirmClosing() else { return }
            replace(with: project, saved: project, package: package)
            noteRecent(url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func save() -> Bool {
        if let package { return save(to: package) }
        return saveAs()
    }

    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.projectType]
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return save(to: ProjectPackage(url: url))
    }

    @discardableResult
    func save(to new: ProjectPackage) -> Bool {
        do {
            project = engine.withEffectStates(project)
            try new.write(project, current: package)
            package = new
            saved = project
            recoveryTask?.cancel()
            recovery.clear()
            noteRecent(new.url)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func noteRecent(_ url: URL) {
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        recentProjects = NSDocumentController.shared.recentDocumentURLs
    }

    /// Asks what to do with changes. False if the project is to stay open.
    func confirmClosing() -> Bool {
        project = engine.withEffectStates(project)
        guard isEdited else { return true }
        let alert = NSAlert()
        alert.messageText = L("“%@” projesindeki değişiklikler kaydedilsin mi?", name)
        alert.informativeText = L("Kaydetmezseniz değişiklikler kaybolur.")
        alert.addButton(withTitle: L("Kaydet"))
        alert.addButton(withTitle: L("İptal"))
        alert.addButton(withTitle: L("Kaydetme")).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    // MARK: - Recovery

    /// Writes the copy for after a crash, soon but not at every step.
    private func scheduleRecovery() {
        recoveryTask?.cancel()
        guard isEdited else { return recovery.clear() }
        recoveryTask = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { try? recovery.write(engine.withEffectStates(project), package: package?.url) }
        }
    }

    /// Offers what was open when the app ended unexpectedly.
    func offerRecovery() {
        guard let (project, url) = recovery.read() else { return }
        let alert = NSAlert()
        alert.messageText = L("Kaydedilmemiş proje kurtarılsın mı?")
        alert.informativeText = L("Gümüşay beklenmedik biçimde kapanmış. Son değişiklikleriniz duruyor.")
        alert.addButton(withTitle: L("Kurtar"))
        alert.addButton(withTitle: L("Sil")).hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return recovery.clear() }
        let package = url.map(ProjectPackage.init(url:))
        replace(with: project, saved: (try? package?.read()) ?? Project(), package: package)
    }

    // MARK: - Audio files

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = (package?.name ?? L("Miks")) + ".wav"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try engine.exportWAV(to: file)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            errorMessage = L("%@ dışa aktarılamadı.", file.lastPathComponent)
        }
    }
}
