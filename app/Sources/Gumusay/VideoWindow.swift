// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AVFoundation
import GumusayCore
import SwiftUI
import UniformTypeIdentifiers

/// The window with the pictures of the film whose sound is worked on. They
/// follow the playhead.
@MainActor
enum VideoWindow {
    private static let panel = SidePanel()

    static func toggle(session: Session) {
        panel.toggle(L("Video"), at: { NSPoint(x: $0.maxX - $1.width - 24, y: $0.maxY - 130) }, resizes: true) {
            VideoPanel(session: session, playback: session.playback)
        }
    }

    static func show(session: Session) { if !panel.isOpen { toggle(session: session) } }
}

/// Keeps a player at the place where the song is.
@MainActor
private final class FilmPlayer: ObservableObject {
    let player = AVPlayer()
    @Published var size = CGSize(width: 16, height: 9)
    @Published var isMissing = false
    private var isSeeking = false
    /// Where to go when it has arrived where it goes now.
    private var next: (time: Double, speed: Float)?

    init() {
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = false
        player.actionAtItemEnd = .pause
    }

    func show(_ video: Project.Video?, of url: URL?) async {
        guard let video, let url, let film = try? await VideoFile.cut(video, of: url) else {
            player.replaceCurrentItem(with: nil)
            isMissing = video != nil
            return
        }
        guard !Task.isCancelled else { return }
        isMissing = false
        if let track = film.tracks(withMediaType: .video).first {
            let shown = CGRect(origin: .zero, size: track.naturalSize).applying(track.preferredTransform)
            if shown.width != 0, shown.height != 0 { size = CGSize(width: abs(shown.width), height: abs(shown.height)) }
        }
        player.replaceCurrentItem(with: AVPlayerItem(asset: film))
    }

    /// `speed`: 0 while the song stands still.
    func follow(_ time: Double, speed: Float) {
        guard player.currentItem != nil else { return }
        if isSeeking { return next = (time, speed) }
        let far = abs(player.currentTime().seconds - time)
        if speed == 0 {
            if player.rate != 0 { player.pause() }
            if far > 0.01 { go(to: time, speed: 0) }
        } else if far > 0.1 {
            go(to: time, speed: speed)
        } else if player.rate != speed {
            player.rate = speed
        }
    }

    private func go(to time: Double, speed: Float) {
        isSeeking = true
        player.seek(to: CMTime(seconds: time, preferredTimescale: 48000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSeeking = false
                if speed != 0 { self.player.rate = speed }
                guard let next = self.next else { return }
                self.next = nil
                self.follow(next.time, speed: next.speed)
            }
        }
    }
}

private struct VideoPanel: View {
    @ObservedObject var session: Session
    @ObservedObject var playback: Session.Playback
    @StateObject private var film = FilmPlayer()

    private struct Place: Equatable { let time: Double, speed: Float }
    private var place: Place { Place(time: playback.position, speed: playback.isPlaying ? Float(session.practiceSpeed) : 0) }

    var body: some View {
        ZStack {
            Color.black
            if session.project.video == nil {
                VStack(spacing: 12) {
                    Image(systemName: "film").font(.largeTitle).foregroundStyle(.secondary)
                    Text(L("Bir videonun sesini burada düzenleyebilirsiniz: sesi bir kanala gelir, görüntüsü bu pencerede çalar.")).multilineTextAlignment(.center)
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(L("Video ekle…")) { session.chooseVideo() }
                }
                .padding(24)
            } else if film.isMissing {
                Text(L("Videonun dosyası bulunamadı.")).foregroundStyle(.secondary)
            } else {
                PlayerLayerView(player: film.player).aspectRatio(film.size, contentMode: .fit)
            }
        }
        .frame(minWidth: 240, idealWidth: 480, maxWidth: .infinity, minHeight: 135, idealHeight: 270, maxHeight: .infinity)
        .task(id: session.project.video) {
            let video = session.project.video
            await film.show(video, of: video.flatMap { session.project.file($0.file)?.url })
            film.follow(place.time, speed: place.speed)
        }
        .onChange(of: place) { _, place in film.follow(place.time, speed: place.speed) }
        .onDisappear { film.player.replaceCurrentItem(with: nil) }
    }
}

private struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView(), layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { (view.layer as? AVPlayerLayer)?.player = player }
}

/// The parts of the film over the ruler. Dragging moves the whole of it, and a
/// double click opens the window.
struct FilmStrip: View {
    @EnvironmentObject private var session: Session
    let width: Double
    @State private var moved: Double?

    var body: some View {
        let scale = session.pointsPerSecond, video = shown
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.15)
            ForEach(Array((video?.pieces ?? []).enumerated()), id: \.offset) { index, piece in
                HStack(spacing: 4) {
                    Image(systemName: "film")
                    if index == 0 { Text(verbatim: name).lineLimit(1) }
                }
                .font(.caption2).foregroundStyle(Theme.silver)
                .padding(.horizontal, 4)
                .frame(width: max(2, piece.length * scale - 1), height: Theme.chordHeight - 2, alignment: .leading)
                .background(Color.purple.opacity(0.35), in: .rect(cornerRadius: 3))
                .clipped()
                .contentShape(Rectangle())
                .gesture(drag)
                .contextMenu {
                    Button(L("Videoyu göster")) { VideoWindow.show(session: session) }
                    Button(L("Çalma çizgisinde başlasın")) { session.change { $0.moveVideo(to: session.playback.position) } }
                    Button(L("Videoyu çıkar")) { session.change { $0.removeVideo() } }
                }
                .help(name)
                .offset(x: piece.start * scale, y: 1)
            }
        }
        .frame(width: width, height: Theme.chordHeight, alignment: .topLeading)
        .clipped()
    }

    private var name: String { session.project.video.flatMap { session.project.file($0.file)?.url.deletingPathExtension().lastPathComponent } ?? "" }

    /// While it is dragged, as it will be.
    private var shown: Project.Video? {
        var video = session.project.video
        if let moved { video?.move(to: moved) }
        return video
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                guard moved != nil || abs(value.translation.width) >= 3, let start = session.project.video?.start else { return }
                moved = max(0, start + value.translation.width / session.pointsPerSecond)
            }
            .onEnded { _ in
                if let moved {
                    session.change { $0.moveVideo(to: moved) }
                } else if NSApp.currentEvent?.clickCount == 2 {
                    VideoWindow.show(session: session)
                }
                moved = nil
            }
    }
}

extension Session {
    func chooseVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = VideoFile.fileExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url { addVideo(url) }
    }

    /// Adds a film: its sound on a track of its own, and its pictures in a
    /// window. It takes the place of another one.
    func addVideo(_ url: URL) {
        guard tuning == nil, !isRecording else { return NSSound.beep() }
        let name = url.deletingPathExtension().lastPathComponent
        let file = StemSplitter.shared.store.corrected.appending(path: "\(name) \(UUID().uuidString.prefix(8)).wav")
        tuning = (L("“%@” açılıyor…", name), 0)
        filmTask = Task {
            defer { (tuning, filmTask) = (nil, nil) }
            do {
                let length = try await VideoFile.length(of: url)
                let hasSound = try await VideoFile.writeSound(of: url, to: file) { done in
                    Task { @MainActor in if Session.shared.tuning != nil { Session.shared.tuning?.progress = done } }
                }
                guard length != nil || hasSound else { throw VideoFile.Failed() }
                // A recording that was begun meanwhile goes first.
                while isRecording { try await Task.sleep(for: .seconds(0.2)) }
                try Task.checkCancellation() // another project was opened
                let sound = hasSound ? engine.length(of: file) : nil
                change { project in
                    if let length { project.setVideo(path: url.path, length: length) }
                    if let sound { project.addTrack(name: name, file: project.addFile(file.path, length: sound)) }
                }
                if length != nil { VideoWindow.show(session: self) }
            } catch {
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: file)
                    return
                }
                NSLog("Video: \(error)")
                errorMessage = L("%@ açılamadı.", url.lastPathComponent)
            }
        }
    }

    /// Asks where to, and writes the film with the sound of the project.
    func exportFilm() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = name
        panel.message = L("Görüntü, projenin sesiyle birlikte kaydedilir. Ses yayın platformlarının istediği yüksekliğe getirilir.")
        if panel.runModal() == .OK, let file = panel.url { writeFilm(to: file) }
    }

    func writeFilm(to file: URL, showing: Bool = true) {
        guard !isRecording, exportProgress == nil, balanceProgress == nil, let video = project.video, let film = project.file(video.file)?.url else { return NSSound.beep() }
        guard project.length > 0 else { return errorMessage = L("Şarkı henüz boş.") }
        exportProgress = 0
        videoTask = Task {
            let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
            defer {
                try? FileManager.default.removeItem(at: folder)
                (exportProgress, videoTask) = (nil, nil)
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let song = folder.appending(path: "mix.wav"), sound = folder.appending(path: "sound.wav")
                try await finishStretching()
                try self.mix(project, to: song)
                try await Task.detached { _ = try SoundFile.export(song, to: sound, as: .wav, target: .streaming) }.value
                try await VideoFile.write(video, of: film, sound: sound, to: file) { done in
                    Task { @MainActor in if Session.shared.exportProgress != nil { Session.shared.exportProgress = done } }
                }
                if showing { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            } catch is CancellationError {
            } catch {
                NSLog("Video: \(error)")
                errorMessage = L("%@ dışa aktarılamadı.", file.lastPathComponent)
            }
        }
    }
}
