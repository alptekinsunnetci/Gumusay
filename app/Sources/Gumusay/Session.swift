// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import GumusayEngine
import UniformTypeIdentifiers

/// The open project: what the window shows, kept in step with the engine.
@MainActor
final class Session: ObservableObject {
    static let shared = Session()

    /// A track; its place in `tracks` is its index in the engine.
    struct Track: Identifiable {
        let id = UUID()
        let name: String
        let file: URL
        let length: Double
        var start: Double
        var volume = 0.0
        var pan = 0.0
        var mute = false
        var solo = false
        var effects: [String] = []
        var waveform: Waveform?
    }

    /// What changes many times a second, apart from the rest so that the
    /// tracks are not drawn again each time.
    @MainActor
    final class Playback: ObservableObject {
        @Published fileprivate(set) var isPlaying = false
        @Published fileprivate(set) var position = 0.0
        @Published fileprivate(set) var levels: [UUID: Double] = [:]
    }

    @Published private(set) var tracks: [Track] = []
    @Published private(set) var length = 0.0
    @Published var pointsPerSecond = 40.0
    @Published var errorMessage: String?
    let playback = Playback()
    let engine: AudioEngine
    private var timer: Timer?

    private init() {
        let folder = URL.applicationSupportDirectory.appending(path: "Gumusay")
        engine = AudioEngine(settingsFolder: folder)
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common) // also while a menu is open
        self.timer = timer
    }

    func close() {
        timer?.invalidate()
        engine.close()
    }

    private func poll() {
        let playing = engine.isPlaying
        if playback.isPlaying != playing { playback.isPlaying = playing }
        let position = engine.position
        if playback.position != position { playback.position = position }
        if playing, position > length + 1 { stop() } // a second for echoes to fade
        var levels: [UUID: Double] = [:]
        for (index, track) in tracks.enumerated() {
            let level = engine.level(of: index)
            // A meter falls slowly, so that short peaks can be seen.
            levels[track.id] = max(level, (playback.levels[track.id] ?? -100) - 2, -100)
        }
        if playback.levels != levels { playback.levels = levels }
    }

    // MARK: - Tracks

    func add(_ files: [URL]) {
        var failed: [String] = []
        for file in files {
            do {
                try add(file, start: 0)
            } catch {
                failed.append(file.lastPathComponent)
            }
        }
        if !failed.isEmpty {
            errorMessage = L("Şu dosyalar açılamadı: %@", failed.joined(separator: ", "))
        }
    }

    private func add(_ file: URL, name: String? = nil, start: Double, below: Int? = nil) throws {
        let index = try engine.addTrack(file: file, start: start, below: below)
        if let name { engine.setName(name, of: index) }
        let track = Track(name: engine.name(of: index), file: file, length: engine.length(of: index), start: start)
        tracks.insert(track, at: index)
        length = engine.length
        loadWaveform(of: file, for: track.id)
    }

    /// Puts the stems of a track below it and mutes it, so that the song
    /// sounds as before. If the track is gone, they go to the end.
    func addStems(_ stems: [(stem: Stem, file: URL)], of song: Track) throws {
        var above = tracks.firstIndex { $0.id == song.id }
        let start = above.map { tracks[$0].start } ?? song.start
        for (stem, file) in stems {
            try add(file, name: "\(stem.name) · \(song.name)", start: start, below: above)
            above = above.map { $0 + 1 }
        }
        update(song.id) { $0.mute = true; engine.setMute(true, of: $1) }
    }

    private func loadWaveform(of file: URL, for id: UUID) {
        Task {
            let waveform = await Task.detached(priority: .userInitiated) { try? Waveform(file: file) }.value
            if let index = tracks.firstIndex(where: { $0.id == id }) { tracks[index].waveform = waveform }
        }
    }

    /// Changes a track here and in the engine.
    private func update(_ id: UUID, _ change: (inout Track, Int) -> Void) {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        change(&tracks[index], index)
    }

    func remove(_ id: UUID) {
        guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
        engine.removeTrack(index)
        tracks.remove(at: index)
        length = engine.length
    }

    func setVolume(_ db: Double, of id: UUID) {
        update(id) { $0.volume = db; engine.setVolume(db, of: $1) }
    }

    func setPan(_ pan: Double, of id: UUID) {
        let pan = abs(pan) < 0.05 ? 0 : pan // the centre is easy to hit
        update(id) { $0.pan = pan; engine.setPan(pan, of: $1) }
    }

    func toggleMute(_ id: UUID) {
        update(id) { $0.mute.toggle(); engine.setMute($0.mute, of: $1) }
    }

    func toggleSolo(_ id: UUID) {
        update(id) { $0.solo.toggle(); engine.setSolo($0.solo, of: $1) }
    }

    func setStart(_ start: Double, of id: UUID) {
        update(id) { $0.start = max(0, start); engine.setStart($0.start, of: $1) }
        length = engine.length
    }

    // MARK: - Effects

    func addEffect(_ effect: Int, to id: UUID) {
        update(id) { track, index in
            do {
                try engine.addEffect(effect, to: index)
                track.effects = engine.effects(of: index)
                engine.showEffect(track.effects.count - 1, of: index)
            } catch {
                errorMessage = L("%@ eklentisi açılamadı.", engine.effects[effect])
            }
        }
    }

    func removeEffect(_ effect: Int, of id: UUID) {
        update(id) { track, index in
            engine.removeEffect(effect, of: index)
            track.effects = engine.effects(of: index)
        }
    }

    func showEffect(_ effect: Int, of id: UUID) {
        update(id) { engine.showEffect(effect, of: $1) }
    }

    // MARK: - Playback

    func togglePlay() {
        if engine.isPlaying {
            stop()
        } else if engine.deviceName == nil {
            errorMessage = L("Ses çıkışı bulunamadı.")
        } else if !tracks.isEmpty {
            if engine.position >= length { engine.position = 0 }
            engine.play()
        }
    }

    func stop() { engine.stop() }

    func seek(_ position: Double) { engine.position = max(0, position) }

    // MARK: - Files

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = L("Miks") + ".wav"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try engine.exportWAV(to: file)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            errorMessage = L("%@ dışa aktarılamadı.", file.lastPathComponent)
        }
    }

    /// Whether the app may quit. This version cannot save projects yet.
    func confirmClosing() -> Bool {
        if tracks.isEmpty { return true }
        let alert = NSAlert()
        alert.messageText = L("Proje kaydedilmeden kapatılsın mı?")
        alert.informativeText = L("Bu ön sürüm proje kaydedemiyor. Sonucu saklamak için önce WAV olarak dışa aktarın.")
        alert.addButton(withTitle: L("Vazgeç"))
        alert.addButton(withTitle: L("Kapat")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
}
