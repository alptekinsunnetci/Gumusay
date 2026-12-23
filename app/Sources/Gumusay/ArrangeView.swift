// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The colours of the logo: silver on a night sky.
enum Theme {
    static let background = Color(red: 0.03, green: 0.04, blue: 0.09)
    static let panel = Color(red: 0.07, green: 0.085, blue: 0.16)
    static let line = Color.white.opacity(0.08)
    static let silver = Color(red: 0.78, green: 0.82, blue: 0.94)
    static let clip = Color(red: 0.2, green: 0.26, blue: 0.48)
    static let selectedClip = Color(red: 0.31, green: 0.39, blue: 0.68)
    static let headerWidth = 250.0
    static let trackHeight = 96.0
    static let rulerHeight = 26.0
}

/// The main window: track controls on the left, the timeline on the right.
struct ArrangeView: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var splitter = StemSplitter.shared
    @StateObject private var drag = ClipDrag()
    @State private var dropping = false
    @State private var newName = ""

    var body: some View {
        VStack(spacing: 0) {
            TransportBar(playback: session.playback)
            Divider()
            if session.project.tracks.isEmpty {
                EmptyProjectView()
            } else {
                GeometryReader { area in
                    timeline(width: area.size.width - Theme.headerWidth)
                }
            }
            StemProgressBar()
        }
        .background(Theme.background)
        .overlay { if dropping { Rectangle().strokeBorder(Theme.silver, lineWidth: 3) } }
        .dropDestination(for: URL.self) { files, _ in
            session.open(files)
            return true
        } isTargeted: { dropping = $0 }
        .sheet(item: $splitter.asking) { StemDialog(song: $0) }
        .alert(session.errorMessage ?? "", isPresented: Binding(
            get: { session.errorMessage != nil }, set: { if !$0 { session.errorMessage = nil } }
        )) {}
        .alert(L("Kanalın adı"), isPresented: Binding(
            get: { session.renaming != nil }, set: { if !$0 { session.renaming = nil } }
        )) {
            TextField(L("Kanalın adı"), text: $newName)
            Button(L("Tamam")) { [id = session.renaming] in if let id { session.rename(track: id, to: newName) } }
            Button(L("İptal"), role: .cancel) {}
        }
        .onChange(of: session.renaming) { _, id in
            if let track = session.project.tracks.first(where: { $0.id == id }) { newName = track.name }
        }
        .navigationTitle(session.name)
        .navigationSubtitle(session.isEdited ? L("Kaydedilmedi") : "")
    }

    private func timeline(width: Double) -> some View {
        let end = session.project.length + (session.isRecording ? 600 : 5) // room for what comes
        let content = max(width, end * session.pointsPerSecond)
        return ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        Button { session.addTrack() } label: { Image(systemName: "plus") }
                            .buttonStyle(.borderless).help(L("Yeni kanal"))
                    }
                    .padding(.trailing, 10)
                    .frame(height: Theme.rulerHeight)
                    ForEach(session.project.tracks) { TrackHeader(track: $0, playback: session.playback) }
                }
                .frame(width: Theme.headerWidth)
                .background(Theme.panel)
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 0) {
                            Ruler(width: content)
                            ForEach(session.project.tracks) { track in
                                TrackLane(track: track, width: content, drag: drag)
                                    // A clip on its way to another track is in front of it.
                                    .zIndex(track.clips.contains { drag.ids.contains($0.id) } ? 1 : 0)
                            }
                        }
                        Playhead(playback: session.playback, pointsPerSecond: session.pointsPerSecond)
                    }
                    .frame(width: content, alignment: .leading)
                }
            }
        }
    }
}

private struct EmptyProjectView: View {
    @EnvironmentObject private var session: Session
    private static let logo = Bundle.main.url(forResource: "Logo", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        VStack(spacing: 18) {
            if let logo = Self.logo {
                Image(nsImage: logo).resizable().scaledToFit().frame(maxWidth: 560)
                    .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 0, endRadius: 300))
            }
            Text(L("Ses dosyalarını buraya bırakın")).font(.title2)
            HStack {
                Button(L("Ses dosyası ekle…")) { session.chooseFiles() }
                Button(L("Kayda başla")) { session.toggleRecording() }
            }
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TransportBar: View {
    @EnvironmentObject private var session: Session
    @ObservedObject var playback: Session.Playback

    var body: some View {
        HStack(spacing: 14) {
            Button { session.seek(0) } label: { Image(systemName: "backward.end.fill") }
                .help(L("Başa dön"))
            Button { session.togglePlay() } label: {
                Image(systemName: playback.isPlaying ? "stop.fill" : "play.fill").font(.title2).frame(width: 24)
            }
            .help(playback.isPlaying ? L("Durdur") : L("Çal"))
            Button { session.toggleRecording() } label: {
                Image(systemName: session.isRecording ? "record.circle.fill" : "record.circle").font(.title2)
                    .foregroundStyle(.red)
            }
            .help(session.isRecording ? L("Kaydı bitir") : L("Kayda başla"))
            Text(Timecode.text(playback.position))
                .font(.system(size: 20, weight: .medium, design: .monospaced))
                .foregroundStyle(session.isRecording ? .red : Theme.silver)
            Spacer()
            Label(session.engine.device(.output) ?? L("Ses çıkışı yok"), systemImage: "hifispeaker")
                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Slider(value: $session.pointsPerSecond, in: 4...300) { Image(systemName: "plus.magnifyingglass") }
                .frame(width: 140)
                .help(L("Yakınlaştır"))
            Button(L("Ses dosyası ekle…")) { session.chooseFiles() }
            Button(L("Dışa aktar…")) { session.export() }.disabled(session.project.tracks.isEmpty)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Theme.panel)
    }
}

// MARK: - Track controls

private struct TrackHeader: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track
    let playback: Session.Playback
    @ObservedObject private var splitter = StemSplitter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(track.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    .help(L("Adını değiştirmek için çift tıklayın"))
                    .onTapGesture(count: 2) { session.renaming = track.id }
                Spacer(minLength: 4)
                toggle("R", on: session.armed.contains(track.id), color: .red, help: L("Kayda hazırla")) { session.toggleArmed(track.id) }
                toggle("M", on: track.mute, color: .orange, help: L("Sustur")) { session.toggleMute(track.id) }
                toggle("S", on: track.solo, color: .yellow, help: L("Yalnızca bunu çal")) { session.toggleSolo(track.id) }
            }
            HStack(spacing: 8) {
                Slider(value: Binding(get: { track.volume }, set: { session.setVolume($0, of: track.id) }), in: -60...6,
                       onEditingChanged: endGesture)
                    .help(L("Ses düzeyi"))
                Text(String(format: "%+.1f", track.volume)).monospacedDigit().frame(width: 38, alignment: .trailing)
                Slider(value: Binding(get: { track.pan }, set: { session.setPan($0, of: track.id) }), in: -1...1,
                       onEditingChanged: endGesture)
                    .frame(width: 56)
                    .help(L("Sol / sağ"))
            }
            .controlSize(.mini)
            .font(.caption)
            HStack(spacing: 4) {
                effects
                Spacer(minLength: 4)
                if session.armed.contains(track.id) {
                    input
                } else {
                    Button(L("Stem'lere ayır…")) { splitter.asking = session.stemRequest(for: track) }
                        .controlSize(.mini)
                        .fixedSize()
                        .disabled(splitter.work != nil || track.clips.isEmpty)
                }
            }
            LevelMeter(playback: playback, id: track.id)
        }
        .padding(8)
        .frame(height: Theme.trackHeight)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .contextMenu {
            Button(L("Adını değiştir…")) { session.renaming = track.id }
            Button(L("Yukarı taşı")) { session.move(track: track.id, by: -1) }
                .disabled(track.id == session.project.tracks.first?.id)
            Button(L("Aşağı taşı")) { session.move(track: track.id, by: 1) }
                .disabled(track.id == session.project.tracks.last?.id)
            Divider()
            Button(L("Stem'lere ayır…")) { splitter.asking = session.stemRequest(for: track) }
                .disabled(splitter.work != nil || track.clips.isEmpty)
            Divider()
            Button(L("Kanalı sil"), role: .destructive) { session.remove(track: track.id) }
        }
    }

    private func endGesture(editing: Bool) {
        if !editing { session.endGesture() }
    }

    private func toggle(_ text: String, on: Bool, color: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.caption.bold()).frame(width: 20, height: 18)
                .foregroundStyle(on ? .black : .secondary)
                .background(on ? color : Color.white.opacity(0.08), in: .rect(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// What the track records, and whether that is heard.
    private var input: some View {
        HStack(spacing: 4) {
            Menu(Self.name(of: session.usedInput(of: track))) {
                ForEach(Project.Input.all(channels: session.inputChannels), id: \.self) { input in
                    Button(Self.name(of: input)) { session.setInput(input, of: track.id) }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            let heard = session.monitored.contains(track.id)
            Button { session.toggleMonitored(track.id) } label: {
                Image(systemName: "headphones").foregroundStyle(heard ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .help(L("Girişi dinle (kulaklıkla)"))
            .accessibilityAddTraits(heard ? .isSelected : [])
        }
        .controlSize(.mini)
        .disabled(session.isRecording)
    }

    private static func name(of input: Project.Input) -> String {
        input.channels == 1 ? L("Giriş %ld", input.channel + 1) : L("Giriş %ld + %ld", input.channel + 1, input.channel + 2)
    }

    private var effects: some View {
        HStack(spacing: 4) {
            ForEach(track.effects) { effect in
                Button(effect.name) { session.showEffect(effect.id) }
                    .contextMenu { Button(L("Efekti kaldır")) { session.removeEffect(effect.id, of: track.id) } }
                    .lineLimit(1)
            }
            Menu(L("Efekt")) {
                ForEach(session.engine.plugins, id: \.self) { plugin in
                    Button(plugin.name) { session.addEffect(plugin, to: track.id) }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .controlSize(.mini)
    }
}

private struct LevelMeter: View {
    @ObservedObject var playback: Session.Playback
    let id: UUID

    var body: some View {
        let level = playback.levels[id] ?? -100
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.08))
                Capsule().fill(level > 0 ? Color.red : Theme.silver)
                    .frame(width: area.size.width * min(1, max(0, (level + 60) / 66)))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

// MARK: - Timeline

private struct Ruler: View {
    @EnvironmentObject private var session: Session
    let width: Double

    var body: some View {
        let scale = session.pointsPerSecond
        let step = Timecode.rulerStep(pointsPerSecond: scale)
        // One view per mark: a single drawing as wide as a long project
        // would be larger than the graphics hardware allows.
        LazyHStack(alignment: .top, spacing: 0) {
            ForEach(0..<max(1, Int((width / (step * scale)).rounded(.up))), id: \.self) { index in
                Text(Timecode.rulerText(Double(index) * step, step: step))
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .frame(width: step * scale, height: Theme.rulerHeight, alignment: .leading)
                    .overlay(alignment: .leading) { Theme.line.frame(width: 1) }
            }
        }
        .frame(width: width, height: Theme.rulerHeight, alignment: .leading)
        .background(Theme.panel)
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { session.seek($0.location.x / scale) })
    }
}

/// The clips that are being dragged or trimmed. The project changes when the
/// mouse is released; until then only the picture does.
@MainActor
final class ClipDrag: ObservableObject {
    enum Kind: Equatable {
        case move(seconds: Double, tracks: Int)
        case trim(TimelineMath.TrimEdge, to: Double)
    }

    @Published private(set) var ids: Set<UUID> = []
    @Published private(set) var kind: Kind?

    func update(_ ids: Set<UUID>, _ kind: Kind) {
        if self.ids != ids { self.ids = ids }
        if self.kind != kind { self.kind = kind }
    }

    func end() {
        ids = []
        kind = nil
    }
}

private struct TrackLane: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track
    let width: Double
    let drag: ClipDrag

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded {
                    session.selection = []
                    session.seek($0.location.x / session.pointsPerSecond)
                })
            ForEach(track.clips) { ClipView(clip: $0, track: track, drag: drag) }
            if session.isRecording, session.armed.contains(track.id) {
                LiveTakeView(playback: session.playback, id: track.id, pointsPerSecond: session.pointsPerSecond)
            }
        }
        .frame(width: width, height: Theme.trackHeight, alignment: .leading)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }
}

private struct ClipView: View {
    @EnvironmentObject private var session: Session
    let clip: Project.Clip
    let track: Project.Track
    @ObservedObject var drag: ClipDrag
    private static let tile = 800.0
    private static let handle = 7.0

    /// The clip as it looks while it is dragged, and how many tracks lower.
    private var shown: (clip: Project.Clip, tracks: Int) {
        guard drag.ids.contains(clip.id), let kind = drag.kind else { return (clip, 0) }
        var clip = clip
        switch kind {
        case .move(let seconds, let tracks):
            clip.start += seconds
            return (clip, tracks)
        case .trim(let edge, let time):
            (clip.start, clip.offset, clip.length) = session.project.trimmed(clip, edge, to: time)
            return (clip, 0)
        }
    }

    var body: some View {
        let (clip, tracks) = shown
        let selected = session.selection.contains(clip.id)
        let width = max(2, clip.length * session.pointsPerSecond)
        LazyHStack(spacing: 0) {
            ForEach(0..<Int((width / Self.tile).rounded(.up)), id: \.self) { index in
                let from = Double(index) * Self.tile
                WaveformTile(waveform: session.waveforms[clip.file], start: clip.offset + from / session.pointsPerSecond,
                             pointsPerSecond: session.pointsPerSecond)
                    .frame(width: min(Self.tile, width - from))
            }
        }
        .frame(width: width, height: Theme.trackHeight - 12)
        .background(selected ? Theme.selectedClip : Theme.clip)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 1.5 : 1) }
        .overlay(alignment: .topLeading) {
            Text(track.name).font(.caption2).foregroundStyle(.white.opacity(0.8)).lineLimit(1).padding(5)
                .frame(width: width, alignment: .leading)
        }
        .opacity(track.mute || clip.mute ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture { select(adding: !NSEvent.modifierFlags.isDisjoint(with: [.shift, .command])) }
        .gesture(moving)
        .overlay(alignment: .leading) { handle(.leading) }
        .overlay(alignment: .trailing) { handle(.trailing) }
        .contextMenu { menu }
        .offset(x: clip.start * session.pointsPerSecond, y: 6 + Double(tracks) * Theme.trackHeight)
        .accessibilityElement()
        .accessibilityLabel("\(track.name), \(Timecode.text(clip.start))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func select(adding: Bool) {
        if !adding {
            session.selection = [clip.id]
        } else if session.selection.remove(clip.id) == nil {
            session.selection.insert(clip.id)
        }
    }

    private var moving: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { value in
                if !session.selection.contains(clip.id) { session.selection = [clip.id] }
                let seconds = TimelineMath.snapMove(
                    from: clip.start, length: clip.length, by: value.translation.width / session.pointsPerSecond,
                    to: session.snapTargets(without: session.selection), pointsPerSecond: session.pointsPerSecond)
                let move = session.project.possibleMove(
                    of: session.selection, by: seconds, tracks: Int((value.translation.height / Theme.trackHeight).rounded()))
                drag.update(session.selection, .move(seconds: move.seconds, tracks: move.tracks))
            }
            .onEnded { _ in
                if case .move(let seconds, let tracks) = drag.kind { session.moveSelection(by: seconds, tracks: tracks) }
                drag.end()
            }
    }

    private func handle(_ edge: TimelineMath.TrimEdge) -> some View {
        Color.clear
            .frame(width: Self.handle)
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: edge == .leading ? .leading : .trailing))
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let time = (edge == .leading ? clip.start : clip.end) + value.translation.width / session.pointsPerSecond
                        let snapped = TimelineMath.snap(
                            time, to: session.snapTargets(without: [clip.id]), pointsPerSecond: session.pointsPerSecond)
                        session.selection = [clip.id]
                        drag.update([clip.id], .trim(edge, to: snapped))
                    }
                    .onEnded { _ in
                        if case .trim(let edge, let time) = drag.kind { session.trim(clip.id, edge, to: time) }
                        drag.end()
                    }
            )
    }

    @ViewBuilder private var menu: some View {
        Button(L("Çalma çizgisinde böl")) { perform { session.splitAtPlayhead() } }
        Button(L("Çoğalt")) { perform { session.duplicateSelection() } }
        Button(clip.mute ? L("Klibin sesini aç") : L("Klibi sustur")) { perform { session.toggleMuteOfSelection() } }
        if let file = session.project.file(clip.file) {
            Button(L("Finder'da göster")) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
        }
        Divider()
        Button(L("Sil"), role: .destructive) { perform { session.deleteSelection() } }
    }

    /// The menu works on the selection if the clip is part of it.
    private func perform(_ action: () -> Void) {
        if !session.selection.contains(clip.id) { session.selection = [clip.id] }
        action()
    }
}

/// A take that grows while it is recorded.
private struct LiveTakeView: View {
    @ObservedObject var playback: Session.Playback
    let id: UUID
    let pointsPerSecond: Double
    private static let tile = 800.0

    var body: some View {
        if let take = playback.takes[id] {
            let waveform = Waveform(peaks: take.peaks, peaksPerSecond: Session.LiveTake.peaksPerSecond)
            let width = max(2, (playback.position - take.start) * pointsPerSecond)
            LazyHStack(spacing: 0) {
                ForEach(0..<Int((width / Self.tile).rounded(.up)), id: \.self) { index in
                    let from = Double(index) * Self.tile
                    WaveformTile(waveform: waveform, start: from / pointsPerSecond, pointsPerSecond: pointsPerSecond)
                        .frame(width: min(Self.tile, width - from))
                }
            }
            .frame(width: width, height: Theme.trackHeight - 12)
            .background(Color.red.opacity(0.45))
            .clipShape(.rect(cornerRadius: 6))
            .offset(x: take.start * pointsPerSecond, y: 6)
            .allowsHitTesting(false)
        }
    }
}

private struct WaveformTile: View {
    let waveform: Waveform?
    let start: Double
    let pointsPerSecond: Double

    var body: some View {
        Canvas { context, size in
            guard let waveform, !waveform.peaks.isEmpty else { return }
            var path = Path()
            for x in stride(from: 0.0, to: size.width, by: 1) {
                let time = start + x / pointsPerSecond
                let peak = Double(waveform.peak(from: time, to: time + 1 / pointsPerSecond))
                let height = max(1, peak * (size.height - 8))
                path.addRect(CGRect(x: x, y: (size.height - height) / 2, width: 1, height: height))
            }
            context.fill(path, with: .color(Theme.silver))
        }
        .allowsHitTesting(false)
    }
}

private struct Playhead: View {
    @ObservedObject var playback: Session.Playback
    let pointsPerSecond: Double

    var body: some View {
        Rectangle().fill(.white).frame(width: 1.5)
            .offset(x: playback.position * pointsPerSecond)
            .allowsHitTesting(false)
    }
}
