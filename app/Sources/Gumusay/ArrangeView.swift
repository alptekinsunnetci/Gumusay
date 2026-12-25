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
    static let loop = Color(red: 0.95, green: 0.77, blue: 0.36)
    static func clip(_ color: TrackColor, selected: Bool = false) -> Color {
        if color == .blue { return selected ? selectedClip : clip }
        let (hue, saturation) = switch color {
        case .blue: (0.63, 0.58)
        case .teal: (0.5, 0.6)
        case .green: (0.38, 0.5)
        case .yellow: (0.14, 0.65)
        case .orange: (0.075, 0.68)
        case .red: (0.0, 0.55)
        case .pink: (0.9, 0.5)
        case .purple: (0.76, 0.48)
        case .gray: (0.62, 0.12)
        }
        return Color(hue: hue, saturation: saturation - (selected ? 0.06 : 0), brightness: selected ? 0.64 : 0.45)
    }

    static let headerWidth = 250.0
    static let rulerHeight = 40.0
    static let loopHeight = 14.0
    static let sectionHeight = 18.0
    static let chordHeight = 18.0
    /// Of the sections of a song; those with the same name have the same one.
    static let sections = [(0.58, 0.45), (0.09, 0.6), (0.78, 0.4), (0.42, 0.4), (0.97, 0.45), (0.5, 0.15)].map { Color(hue: $0, saturation: $1, brightness: 0.62) }
}

/// How high all tracks are.
enum TrackHeight: String, CaseIterable, Identifiable {
    case low, normal, high

    var id: String { rawValue }
    var points: Double { switch self { case .low: 52; case .normal: 96; case .high: 180 } }
    var name: String { switch self { case .low: L("Alçak"); case .normal: L("Normal"); case .high: L("Yüksek") } }

    /// The next one up or down, if there is one.
    func next(higher: Bool) -> Self? {
        let all = Self.allCases, place = all.firstIndex(of: self)! + (higher ? 1 : -1)
        return all.indices.contains(place) ? all[place] : nil
    }
}

/// The main window: track controls on the left, the timeline on the right.
struct ArrangeView: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var splitter = StemSplitter.shared
    @ObservedObject private var desk = KnobDesk.shared
    // Not observed: only the lanes are drawn anew when they change.
    @State private var drag = ClipDrag()
    @State private var shown = ShownPart()
    @State private var dropping = false
    @State private var newName = ""
    @State private var scroll = ScrollPosition(edge: .leading)
    @State private var rowScroll = ScrollPosition(edge: .top)
    @State private var viewport = Viewport()
    @State private var zoomBefore: Double?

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
            if let id = session.editedClip, let clip = session.project.clip(id), let row = session.project.trackIndex(ofClip: id) {
                Divider()
                NotesPanel(clip: clip, track: session.project.tracks[row])
            } else if session.showsMixer {
                Divider()
                MixerView()
            }
            TypingBar()
            HeardBar()
            StemProgressBar()
            if let progress = session.exportProgress ?? session.balanceProgress ?? session.tuning?.progress {
                HStack(spacing: 12) {
                    Text(session.exportProgress != nil ? L("Dışa aktarılıyor…") : session.tuning?.title ?? L("Kanallar dinleniyor…"))
                    ProgressView(value: progress)
                    Button(L("Durdur")) { session.stopWork() }
                }
                .font(.callout)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Theme.panel)
                .overlay(alignment: .top) { Theme.line.frame(height: 1) }
            }
        }
        .background(Theme.background)
        .overlay { if dropping { Rectangle().strokeBorder(Theme.silver, lineWidth: 3) } }
        .dropDestination(for: URL.self) { files, _ in
            session.place(files, on: nil, at: 0)
            return true
        } isTargeted: { dropping = $0 }
        .sheet(item: $splitter.asking) { StemDialog(song: $0) }
        .sheet(item: $splitter.askingNotes) { NoteDialog(request: $0) }
        .sheet(item: $splitter.askingPart) { PartDialog(question: $0) }
        .sheet(isPresented: $splitter.askingSong) { SongDialog() }
        .sheet(isPresented: $session.showsSongSheet) { SongSheetDialog() }
        .sheet(isPresented: $session.showsScore) { ScoreDialog() }
        .sheet(isPresented: $session.showsVideo) { LyricVideoDialog() }
        .sheet(isPresented: $session.exportsFilm) { FilmDialog() }
        .sheet(item: $splitter.askingLyrics) { LyricsDialog(question: $0) }
        .sheet(item: $splitter.askingAssistant, onDismiss: session.goOnAfterAssistant) { AssistantDialog(question: $0) }
        .sheet(item: $session.askingHeard) { HeardDialog(heard: $0) }
        .sheet(item: $session.askingStretch) { StretchDialog(question: $0) }
        .sheet(item: $session.askingBalance) { BalanceDialog(question: $0) }
        .sheet(item: $session.askingTuning) { TuningDialog(question: $0) }
        .sheet(item: $session.askingTiming) { TimingDialog(question: $0) }
        .sheet(item: $session.askingHarmony) { HarmonyDialog(question: $0) }
        .sheet(item: $session.askingNoise) { NoiseDialog(question: $0) }
        .sheet(item: $session.askingSilence) { SilenceDialog(question: $0) }
        .sheet(item: $session.askingRide) { RideDialog(question: $0) }
        .sheet(item: $session.askingBeat) { BeatDialog(question: $0) }
        .sheet(item: $session.askingOther) { OtherProjectDialog(question: $0) }
        .sheet(item: $session.askingPlan) { SongPlanDialog(question: $0) }
        .sheet(item: $session.askingSpeech) { SpeechDialog(question: $0) }
        .sheet(item: $session.askingTone) { ToneDialog(question: $0) }
        .sheet(item: $desk.question) { KnobsDialog(question: $0) }
        .sheet(isPresented: $session.exporting) { ExportDialog() }
        .sheet(item: $session.askingBand) { BandDialog(question: $0) }
        .sheet(isPresented: $session.showsMakam) { MakamDialog() }
        .sheet(isPresented: $session.askingTrainer) { TrainerDialog() }
        .sheet(isPresented: $session.showsTranspose) { TransposeDialog(session: session) }
        .sheet(isPresented: $session.showsVersions) { if let package = session.package { VersionsDialog(package: package) } }
        .sheet(item: $session.exported) { ExportedView(exported: $0) }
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
            if let track = session.project.strips.first(where: { $0.id == id }) { newName = track.name }
        }
        .modifier(SectionNaming())
        .modifier(FolderNaming())
        .modifier(ChordNaming())
        .navigationTitle(session.name)
        .navigationSubtitle(session.isEdited ? L("Kaydedilmedi") : "")
    }

    private func timeline(width: Double) -> some View {
        let end = session.project.end + (session.isRecording ? 600 : 5) // room for what comes
        let content = max(width, end * session.pointsPerSecond)
        return ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        Menu {
                            Button(L("Ses kanalı")) { session.addTrack() }
                            Menu(L("Enstrüman kanalı")) { InstrumentList(instruments: session.instruments, choose: session.addInstrumentTrack) }
                            Menu(L("Davul ritmi")) { RhythmList(fits: session.fits, choose: session.addRhythm) }.disabled(session.isRecording)
                            Button(L("Eşlik eden orkestra…")) { session.askBand() }.disabled(session.isRecording)
                            Divider()
                            Button(L("Asistana söyle…")) { splitter.askingAssistant = AssistantQuestion() }.disabled(splitter.work != nil || session.isRecording)
                            Button(L("Yapay zekâ çalsın…")) { splitter.askingPart = session.partQuestion }
                                .disabled(splitter.work != nil || session.partQuestion == nil || session.isRecording)
                            Button(L("Yapay zekâ şarkı yazsın…")) { splitter.askingSong = true }.disabled(splitter.work != nil || session.isRecording)
                        } label: { Image(systemName: "plus") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().named(L("Yeni kanal"))
                    }
                    .padding(.trailing, 10)
                    .frame(height: session.rulerHeight)
                    TrackHeaders(playback: session.playback, shown: shown)
                }
                .frame(width: Theme.headerWidth)
                .background(Theme.panel)
                ScrollView(.horizontal) {
                    ZStack(alignment: .topLeading) {
                        GridLines(width: content).padding(.top, session.rulerHeight)
                        VStack(alignment: .leading, spacing: 0) {
                            Ruler(width: content)
                            TrackLanes(width: content, drag: drag, shown: shown)
                        }
                        Playhead(playback: session.playback, pointsPerSecond: session.pointsPerSecond)
                    }
                    .frame(width: content, alignment: .leading)
                }
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: ClosedRange<Double>.self) {
                    $0.visibleRect.minX...max($0.visibleRect.minX, $0.visibleRect.maxX)
                } action: {
                    viewport.visible = $1
                    shown.scrolled(to: $1)
                }
                .background {
                    PlayheadFollower(playback: session.playback, pointsPerSecond: session.pointsPerSecond, content: content, viewport: viewport, scroll: $scroll)
                }
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let before = zoomBefore ?? session.pointsPerSecond
                            zoomBefore = before
                            session.zoom(to: before * value.magnification)
                        }
                        .onEnded { _ in zoomBefore = nil }
                )
            }
        }
        .scrollPosition($rowScroll)
        .onScrollGeometryChange(for: ClosedRange<Double>.self) {
            $0.visibleRect.minY...max($0.visibleRect.minY, $0.visibleRect.maxY)
        } action: {
            viewport.visibleRows = $1
            shown.scrolledRows(to: $1, from: session.rulerHeight)
        }
        .onChange(of: session.clipToShow) { _, id in
            if let id { show(clip: id) }
            session.clipToShow = nil
        }
    }

    /// Scrolls as far as needed to see it.
    private func show(clip id: UUID) {
        guard let clip = session.project.clip(id), let track = session.project.trackIndex(ofClip: id) else { return }
        let start = clip.start * session.pointsPerSecond, end = clip.end * session.pointsPerSecond
        if let x = Viewport.scroll(toSee: start...max(start, end), in: viewport.visible, margin: 40) { scroll.scrollTo(x: x) }
        let top = session.rulerHeight + session.rows.top(ofTrack: track)
        if let y = Viewport.scroll(toSee: top...(top + session.trackHeight.points), in: viewport.visibleRows, margin: 8) { rowScroll.scrollTo(y: y) }
    }
}

// MARK: - Track controls

/// The controls of all tracks. A drag on a name puts the track elsewhere.
private struct TrackHeaders: View {
    @EnvironmentObject private var session: Session
    let playback: Session.Playback
    @ObservedObject var shown: ShownPart
    /// How far it is from its place.
    @State private var dragged: (id: UUID, distance: Double)?

    var body: some View {
        let rows = session.rows, all = ShownRow.all(rows, in: session.project)
        VStack(spacing: 0) {
            ForEach(all) { row in
                let distance = distance(of: row), height = rows.height(of: row.index)
                if distance != 0 || dragged?.id == row.id || shown.shows(rows.tops[row.index], height) {
                    header(of: row)
                        .background(Theme.panel)
                        .opacity(distance == 0 ? 1 : 0.85)
                        .offset(y: distance)
                        .zIndex(distance == 0 ? 0 : 1)
                } else {
                    Color.clear.frame(height: height)
                }
            }
        }
        .overlay(alignment: .top) {
            // Where it will be.
            if let dragged, let row = all.first(where: { $0.id == dragged.id })?.index, case let gap = rows.gap(for: row, by: dragged.distance), gap != row, gap != row + 1 {
                Theme.loop.frame(height: 2).offset(y: rows.tops[gap] - 1)
            }
        }
    }

    @ViewBuilder private func header(of row: ShownRow) -> some View {
        switch row.content {
        case .track(let index):
            TrackHeader(track: session.project.tracks[index], playback: playback) { drag(row.id, $0) }
        case .folder(let id, let tracks):
            if let folder = session.project.folder(id) { FolderHeader(folder: folder, tracks: tracks) { drag(id, $0) } }
        }
    }

    /// The tracks of a folder go with it.
    private func distance(of row: ShownRow) -> Double {
        guard let dragged else { return 0 }
        if case .track(let index) = row.content, session.project.tracks[index].folder == dragged.id { return dragged.distance }
        return dragged.id == row.id ? dragged.distance : 0
    }

    /// Nil when it is let go.
    private func drag(_ id: UUID, _ change: Double?) {
        if let change { return dragged = (id, change) }
        let rows = session.rows
        if let dragged, let row = ShownRow.all(rows, in: session.project).first(where: { $0.id == id })?.index {
            session.moveRow(row, to: rows.gap(for: row, by: dragged.distance))
        }
        dragged = nil
    }
}

private struct TrackHeader: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track
    let playback: Session.Playback
    /// It is dragged this far from its place; nil at the end.
    let drag: (Double?) -> Void
    @ObservedObject private var splitter = StemSplitter.shared
    private var isLow: Bool { session.trackHeight == .low }

    var body: some View {
        VStack(alignment: .leading, spacing: isLow ? 2 : 5) {
            HStack(spacing: 5) {
                Text(track.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .help(L("Seçmek için tıklayın, adını değiştirmek için çift tıklayın, yerini değiştirmek için sürükleyin"))
                    .onTapGesture(count: 2) { session.renaming = track.id }
                    .onTapGesture { session.choose(track: track.id) }
                    .accessibilityAddTraits(session.trackInHand == track.id ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { session.choose(track: track.id) }
                    .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .global).onChanged { drag($0.translation.height) }.onEnded { _ in drag(nil) })
                if track.frozen != nil {
                    Button { session.toggleFrozen(track.id) } label: { Image(systemName: "snowflake").foregroundStyle(.cyan) }
                        .buttonStyle(.plain)
                        .help(L("Donmuş: enstrümanı ve efektleri çalışmıyor. Çözmek için tıklayın."))
                        .accessibilityLabel(L("Kanalı çöz"))
                }
                StripSwitches(strip: track)
            }
            if isLow, session.showsAutomation { AutomationMenu(track: track) } else { faders }
            // In a low one there is no room for it; the mixer has it too.
            if !isLow {
                if session.showsAutomation { AutomationMenu(track: track) } else { chain }
            }
            LevelMeter(playback: playback, id: track.id)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, isLow ? 4 : 8)
        .padding(.leading, track.folder == nil ? 0 : 7)
        .frame(height: session.trackHeight.points, alignment: session.trackHeight == .high ? .top : .center)
        .overlay(alignment: .leading) {
            HStack(spacing: 0) {
                if track.folder != nil { Theme.loop.opacity(0.2).frame(width: 7) }
                Theme.clip(track.shownColor, selected: true).frame(width: 3)
            }
        }
        .background(session.trackInHand == track.id ? .white.opacity(0.06) : .clear)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(track.name)
        .contextMenu {
            Button(L("Adını değiştir…")) { session.renaming = track.id }
            ColorMenu(track: track)
            Button(L("Kanalı çoğalt")) { session.duplicate(track: track.id) }
            Button(L("Klipsiz çoğalt")) { session.duplicate(track: track.id, withClips: false) }
            Button(L("Yukarı taşı")) { session.move(track: track.id, by: -1) }
                .disabled(track.id == session.project.tracks.first?.id && track.folder == nil)
            Button(L("Aşağı taşı")) { session.move(track: track.id, by: 1) }
                .disabled(track.id == session.project.tracks.last?.id && track.folder == nil)
            FolderItems(track: track)
            Divider()
            if track.instrument == nil {
                Button(L("Stem'lere ayır…")) { splitter.asking = session.stemRequest(for: track) }
                    .disabled(splitter.work != nil || track.clips.isEmpty)
                Button(L("Notalara çevir…")) { splitter.askingNotes = session.noteRequest(for: track) }
                    .disabled(splitter.work != nil || track.clips.isEmpty)
                Divider()
            }
            Button(track.frozen == nil ? L("Kanalı dondur") : L("Kanalı çöz")) { session.toggleFrozen(track.id) }
                .disabled(track.clips.isEmpty || session.tuning != nil || session.isRecording)
            Button(L("Efektleriyle sese çevir")) { session.bounce(track.id) }
                .disabled(track.clips.isEmpty || session.tuning != nil || session.isRecording)
            Button(L("MIDI düğmesine bağla…")) { KnobDesk.shared.ask(strip: track.id) }
            Divider()
            Button(L("Kanalı sil"), role: .destructive) { session.remove(track: track.id) }
        }
    }

    private var faders: some View {
        HStack(spacing: 8) {
            Automated(automation: track.automation(of: .volume), playback: playback) { value in
                let level = value.map(Automation.level) ?? track.volume
                HStack(spacing: 8) {
                    Slider(value: Binding(
                        get: { FaderScale.position(of: level) }, set: { session.setVolume(FaderScale.level(at: $0), of: track.id) }),
                           onEditingChanged: endGesture)
                        .named(L("Ses düzeyi"))
                        .accessibilityValue("\(FaderScale.text(level)) dB")
                    Text(FaderScale.text(level)).monospacedDigit().frame(width: 38, alignment: .trailing)
                }
            }
            Automated(automation: track.automation(of: .pan), playback: playback) { value in
                Slider(value: Binding(get: { value.map(Automation.pan) ?? track.pan }, set: { session.setPan($0, of: track.id) }), in: -1...1,
                       onEditingChanged: endGesture)
                    .named(L("Sol / sağ"))
                    .accessibilityValue(PanText.text(value.map(Automation.pan) ?? track.pan))
            }
            .frame(width: 56)
        }
        .controlSize(.mini)
        .font(.caption)
    }

    private var chain: some View {
        HStack(spacing: 4) {
            effects
            Spacer(minLength: 4)
            if track.instrument != nil {
                InstrumentMenu(track: track).controlSize(.mini)
            } else if session.armed.contains(track.id) {
                input
            } else {
                Button(L("Stem'lere ayır…")) { splitter.asking = session.stemRequest(for: track) }
                    .controlSize(.mini)
                    .fixedSize()
                    .disabled(splitter.work != nil || track.clips.isEmpty)
            }
        }
    }

    private func endGesture(editing: Bool) {
        if !editing { session.endGesture() }
    }

    /// What the track records, and whether that is heard.
    private var input: some View {
        HStack(spacing: 4) {
            Menu(Self.name(of: session.usedInput(of: track))) {
                ForEach(Project.Input.all(channels: session.inputChannels), id: \.self) { input in
                    Button(Self.name(of: input)) { session.setInput(input, of: track.id) }
                }
                Divider()
                Button(L("Akort aleti")) { TunerWindow.toggle(session: session) }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            let heard = session.monitored.contains(track.id)
            Button { session.toggleMonitored(track.id) } label: {
                Image(systemName: "headphones").foregroundStyle(heard ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .named(L("Girişi dinle (kulaklıkla)"))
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
            ForEach(track.effects) { EffectButton(effect: $0, strip: track) }
            EffectMenu(strip: track)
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

/// The colours to choose from.
struct ColorMenu: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track

    var body: some View {
        Picker(L("Renk"), selection: Binding(get: { track.color }, set: { session.setColor($0, of: track.id) })) {
            Text(L("Kendiliğinden")).tag(TrackColor?.none)
            Divider()
            ForEach(TrackColor.allCases, id: \.self) { color in
                Label { Text(color.name) } icon: { Image(systemName: "circle.fill").symbolRenderingMode(.palette).foregroundStyle(Theme.clip(color, selected: true)) }
                    .tag(TrackColor?.some(color))
            }
        }
        .pickerStyle(.menu)
    }
}

extension TrackColor {
    var name: String {
        switch self {
        case .blue: L("Mavi")
        case .teal: L("Turkuaz")
        case .green: L("Yeşil")
        case .yellow: L("Sarı")
        case .orange: L("Turuncu")
        case .red: L("Kırmızı")
        case .pink: L("Pembe")
        case .purple: L("Mor")
        case .gray: L("Gri")
        }
    }
}

// MARK: - Timeline

/// The clips that are being dragged or trimmed. The project changes when the
/// mouse is released; until then only the picture does.
@MainActor
final class ClipDrag: ObservableObject {
    enum Kind: Equatable {
        case move(seconds: Double, tracks: Int)
        case trim(TimelineMath.TrimEdge, to: Double)
        case fade(TimelineMath.TrimEdge, to: Double)
        /// The end of the clip goes there without cutting anything.
        case stretch(to: Double)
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

/// Which part of the timeline there has to be something to see in: what the
/// window shows and some more. A clip that nobody sees costs nothing.
@MainActor
final class ShownPart: ObservableObject {
    /// In points from the beginning of the song.
    @Published private(set) var span = 0.0...6000.0
    /// In points below the ruler.
    @Published private(set) var heights = -200.0...4000.0
    private static let step = 600.0

    func scrolled(to visible: ClosedRange<Double>) {
        let new = ((visible.lowerBound / Self.step).rounded(.down) - 1) * Self.step...((visible.upperBound / Self.step).rounded(.up) + 1) * Self.step
        if new != span { span = new }
    }

    func scrolledRows(to visible: ClosedRange<Double>, from top: Double) {
        let step = TrackHeight.normal.points
        let first = (((visible.lowerBound - top) / step).rounded(.down) - 2) * step, last = (((visible.upperBound - top) / step).rounded(.up) + 2) * step
        if first...last != heights { heights = first...last }
    }

    func shows(_ top: Double, _ height: Double) -> Bool { top <= heights.upperBound && top + height >= heights.lowerBound }
}

private struct TrackLanes: View {
    @EnvironmentObject private var session: Session
    let width: Double
    @ObservedObject var drag: ClipDrag
    @ObservedObject var shown: ShownPart

    var body: some View {
        let rows = session.rows
        ForEach(ShownRow.all(rows, in: session.project)) { row in
            switch row.content {
            case .track(let index): lane(session.project.tracks[index], index, rows, at: rows.tops[row.index])
            case .folder(let id, let tracks):
                if let folder = session.project.folder(id) { FolderLane(folder: folder, tracks: tracks, width: width, span: shown.span) }
            }
        }
    }

    @ViewBuilder private func lane(_ track: Project.Track, _ index: Int, _ rows: TrackRows, at top: Double) -> some View {
        // One that is dragged stays, or the drag would end.
        let isDragged = !drag.ids.isEmpty && track.clips.contains { drag.ids.contains($0.id) }
        if isDragged || shown.shows(top, session.trackHeight.points) {
            TrackLane(track: track, width: width, drag: drag, span: shown.span, down: isDragged ? down(index, rows) : 0)
                // A clip on its way to another track is in front of it.
                .zIndex(isDragged ? 1 : 0)
        } else {
            Color.clear.frame(width: width, height: session.trackHeight.points)
        }
    }

    /// How far below its place a track shows the clips that are dragged.
    private func down(_ index: Int, _ rows: TrackRows) -> Double {
        guard case .move(_, let tracks) = drag.kind else { return 0 }
        return rows.top(ofTrack: index + tracks) - rows.top(ofTrack: index)
    }
}

private struct TrackLane: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var splitter = StemSplitter.shared
    let track: Project.Track
    let width: Double
    @ObservedObject var drag: ClipDrag
    /// Clips outside of it are not drawn.
    let span: ClosedRange<Double>
    let down: Double
    /// Files are over it.
    @State private var isTargeted = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded {
                    session.selection = []
                    session.seekSnapping(to: $0.location.x / session.pointsPerSecond)
                })
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded {
                    if track.instrument != nil { session.addNotesClip(on: track.id, at: $0.location.x / session.pointsPerSecond) }
                })
                .help(track.instrument != nil && track.clips.isEmpty ? L("Nota yazmak için çift tıklayın") : "")
            let looks = looks
            ForEach(looks, id: \.clip.id) { ClipView(look: $0, session: session, drag: drag).equatable() }
            if session.isRecording, session.armed.contains(track.id) {
                LiveTakeView(playback: session.playback, id: track.id, pointsPerSecond: session.pointsPerSecond, height: session.trackHeight.points - 12)
            }
            if session.showsAutomation { AutomationLane(track: track, width: width) }
        }
        .frame(width: width, height: session.trackHeight.points, alignment: .leading)
        .background(Theme.silver.opacity(isTargeted ? 0.1 : 0))
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .dropDestination(for: URL.self) { files, place in
            session.place(files, on: track.id, at: session.snapped(max(0, place.x / session.pointsPerSecond)))
            return true
        } isTargeted: { isTargeted = $0 }
    }

    /// Of the clips that are seen.
    private var looks: [ClipLook] {
        let scale = session.pointsPerSecond, color = track.shownColor, isRecording = session.isRecording
        let tempo = track.instrument == nil ? nil : session.project.tempoMap
        let isBusy = isRecording || session.tuning != nil || session.listening != nil || splitter.work != nil
        let times = span.lowerBound / scale...span.upperBound / scale
        var looks: [ClipLook] = []
        for clip in track.clips {
            let isDragged = drag.ids.contains(clip.id)
            guard isDragged || (clip.end >= times.lowerBound && clip.start <= times.upperBound) else { continue }
            looks.append(ClipLook(
                clip: clip, track: track.name, color: color, isMuted: track.mute || clip.mute, waveform: clip.file.flatMap { session.waveforms[$0] },
                tempo: tempo, pointsPerSecond: scale, height: session.trackHeight.points - 12, isSelected: session.selection.contains(clip.id), isEdited: session.editedClip == clip.id,
                isStretching: clip.stretched.map { session.stretching.contains($0) } ?? false, isRecording: isRecording, isBusy: isBusy,
                drag: isDragged ? drag.kind : nil, down: isDragged ? down : 0))
        }
        return looks
    }
}

/// All that a clip shows. As long as it stays the same, the clip is not drawn
/// anew: with thousands of them every click would take a moment.
private struct ClipLook: Equatable {
    let clip: Project.Clip
    let track: String
    let color: TrackColor
    let isMuted: Bool
    let waveform: Waveform?
    let tempo: TempoMap?
    let pointsPerSecond, height: Double
    let isSelected, isEdited, isStretching, isRecording, isBusy: Bool
    let drag: ClipDrag.Kind?
    let down: Double
}

private struct ClipView: View, Equatable {
    let look: ClipLook
    // Not observed, see above.
    let session: Session
    let drag: ClipDrag
    @State private var hovering = false
    private static let tile = 800.0
    private static let handle = 7.0
    private var clip: Project.Clip { look.clip }

    nonisolated static func == (one: Self, other: Self) -> Bool { one.look == other.look }

    /// The clip as it looks while it is dragged.
    private var shown: Project.Clip {
        guard let kind = look.drag else { return clip }
        var clip = clip
        switch kind {
        case .move(let seconds, _):
            clip.start += seconds
            return clip
        case .trim(let edge, let time):
            (clip.start, clip.offset, clip.length) = session.project.trimmed(clip, edge, to: time)
            return clip
        case .fade(let edge, let time):
            return clip.faded(edge, to: time)
        case .stretch(let time):
            return session.project.stretched(clip, toEnd: time)
        }
    }

    var body: some View {
        let clip = shown
        let selected = look.isSelected, scale = look.pointsPerSecond
        let width = max(2, clip.length * scale)
        LazyHStack(spacing: 0) {
            ForEach(0..<Int((width / Self.tile).rounded(.up)), id: \.self) { index in
                let from = Double(index) * Self.tile
                Group {
                    if !clip.hasNotes {
                        // The picture is that of the file, which goes by faster or slower.
                        WaveformTile(waveform: look.waveform, start: (clip.offset + from / scale) * clip.speed,
                                     pointsPerSecond: scale / clip.speed, gain: pow(10, clip.gain / 20))
                    } else {
                        NotesTile(clip: clip, tempo: look.tempo ?? TempoMap(Tempo()), start: from / scale, pointsPerSecond: scale)
                    }
                }
                .frame(width: min(Self.tile, width - from))
            }
        }
        .frame(width: width, height: look.height)
        .overlay(alignment: .leading) { FadeShape(rising: true).fill(.black.opacity(0.5)).frame(width: clip.fadeIn * scale) }
        .overlay(alignment: .trailing) { FadeShape(rising: false).fill(.black.opacity(0.5)).frame(width: clip.fadeOut * scale) }
        .background(Theme.clip(look.color, selected: selected))
        .clipShape(.rect(cornerRadius: 6))
        .overlay {
            // The one in the piano roll has a border of another colour.
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(look.isEdited && !selected ? Theme.loop : .white.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 1.5 : 1)
        }
        .overlay(alignment: .topLeading) {
            Text(label(of: clip)).font(.caption2).foregroundStyle(.white.opacity(0.8)).lineLimit(1).padding(5)
                .frame(width: width, alignment: .leading)
        }
        .overlay {
            if look.isStretching, width > 40 {
                ProgressView().controlSize(.small).help(L("Hızı ve perdesi hazırlanıyor"))
            }
        }
        .opacity(look.isMuted ? 0.4 : 1)
        .contentShape(Rectangle())
        .onTapGesture { select(adding: NSApp.currentEvent.map { !$0.modifierFlags.isDisjoint(with: [.shift, .command]) } ?? false) }
        .simultaneousGesture(TapGesture(count: 2).onEnded { if clip.hasNotes { session.edit(clip.id) } })
        .gesture(moving)
        .overlay(alignment: .leading) { handle(.leading) }
        .overlay(alignment: .trailing) { handle(.trailing) }
        .overlay(alignment: .bottomLeading) { takeMenu(clip, width: width) }
        .overlay(alignment: .topLeading) { fadeHandle(.leading, clip, width: width) }
        .overlay(alignment: .topTrailing) { fadeHandle(.trailing, clip, width: width) }
        .onHover { hovering = $0 }
        .contextMenu { menu }
        .offset(x: clip.start * scale, y: 6 + look.down)
        .accessibilityElement()
        .accessibilityLabel("\(look.track), \(Timecode.text(clip.start))")
        .accessibilityValue(spoken(clip))
        .accessibilityAction { select(adding: false) }
        .accessibilityAction(named: L("Seçime ekle veya çıkar")) { select(adding: true) }
        .accessibilityAction(named: L("Notaları düzenle")) { if clip.hasNotes { session.edit(clip.id) } else { NSSound.beep() } }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// For those who hear the window.
    private func spoken(_ clip: Project.Clip) -> String {
        var parts = [L("%@ sn", clip.length.formatted(.number.precision(.fractionLength(0...1))))]
        if look.isMuted { parts.append(L("Sessiz")) }
        if clip.gain != 0 { parts.append(String(format: "%+.1f dB", clip.gain)) }
        return parts.joined(separator: ", ")
    }

    private func label(of clip: Project.Clip) -> String {
        var parts = [look.track]
        if clip.gain != 0 { parts.append(String(format: "%+.1f dB", clip.gain)) }
        if !clip.stretch.text.isEmpty { parts.append(clip.stretch.text) }
        return parts.joined(separator: "  ")
    }

    private func select(adding: Bool) {
        // The piano roll goes on with the clip that is clicked.
        if session.editedClip != nil, clip.hasNotes, !adding { session.edit(clip.id) }
        if !adding {
            session.selection = [clip.id]
        } else if session.selection.remove(clip.id) == nil {
            session.selection.insert(clip.id)
        }
    }

    /// Which of the takes is heard, and the others to choose from.
    @ViewBuilder private func takeMenu(_ clip: Project.Clip, width: Double) -> some View {
        if !clip.takes.isEmpty, width > 60 {
            Menu { takeItems } label: { Text(verbatim: "\(clip.take + 1)/\(clip.takes.count)").font(.caption2.monospacedDigit()) }
                .menuStyle(.button).buttonStyle(.plain).fixedSize()
                .padding(.horizontal, 5).padding(.vertical, 1)
                .background(.black.opacity(0.45), in: .capsule)
                .foregroundStyle(Theme.silver)
                .padding(.leading, Self.handle + 1).padding(.bottom, 4)
                .disabled(look.isRecording)
                .help(L("Hangi kaydın duyulacağını seçin. Bölünmüş bir klibin her parçasında başka bir kayıt duyulabilir."))
                .accessibilityLabel(L("Kayıtlar"))
        }
    }

    @ViewBuilder private var takeItems: some View {
        ForEach(clip.takes.indices, id: \.self) { index in
            Toggle(L("%ld. kayıt", index + 1), isOn: Binding(get: { clip.take == index }, set: { _ in perform { session.chooseTake(index) } }))
                .disabled(!session.project.sounds(take: index, in: clip))
        }
        Divider()
        Button(L("Yalnızca seçili kayıt kalsın")) { perform { session.keepTakesOfSelection() } }
    }

    private var moving: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { value in
                if !session.selection.contains(clip.id) { session.selection = [clip.id] }
                let seconds = TimelineMath.snapMove(
                    from: clip.start, length: clip.length, by: value.translation.width / session.pointsPerSecond,
                    to: session.snapTargets(without: session.selection), line: session.gridLine, pointsPerSecond: session.pointsPerSecond)
                let row = session.project.trackIndex(ofClip: clip.id) ?? 0
                let move = session.project.possibleMove(
                    of: session.selection, by: seconds, tracks: session.rows.tracks(from: row, by: value.translation.height))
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
                            time, to: session.snapTargets(without: [clip.id]), line: session.gridLine, pointsPerSecond: session.pointsPerSecond)
                        session.selection = [clip.id]
                        // With ⌥ nothing is cut: the sound takes as long.
                        let stretches = edge == .trailing && !clip.hasNotes && (NSApp.currentEvent?.modifierFlags.contains(.option) ?? false)
                        drag.update([clip.id], stretches ? .stretch(to: snapped) : .trim(edge, to: snapped))
                    }
                    .onEnded { _ in
                        switch drag.kind {
                        case .trim(let edge, let time): session.trim(clip.id, edge, to: time)
                        case .stretch(let time): session.stretch(clip.id, toEnd: time)
                        default: break
                        }
                        drag.end()
                    }
            )
    }

    /// A dot at the end of the fade, or in the corner where there is none.
    @ViewBuilder private func fadeHandle(_ edge: TimelineMath.TrimEdge, _ shown: Project.Clip, width: Double) -> some View {
        let fade = (edge == .leading ? shown.fadeIn : shown.fadeOut) * session.pointsPerSecond
        if width > 50, !clip.hasNotes, hovering || look.isSelected {
            Circle().fill(Theme.silver).stroke(.black.opacity(0.6))
                .frame(width: 9, height: 9)
                .padding(3)
                .contentShape(Rectangle())
                .offset(x: (edge == .leading ? 1 : -1) * max(Self.handle, fade - 7.5))
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let from = edge == .leading ? clip.start + clip.fadeIn : clip.end - clip.fadeOut
                            session.selection = [clip.id]
                            drag.update([clip.id], .fade(edge, to: from + value.translation.width / session.pointsPerSecond))
                        }
                        .onEnded { _ in
                            if case .fade(let edge, let time) = drag.kind { session.fade(clip.id, edge, to: time) }
                            drag.end()
                        }
                )
                .help(edge == .leading ? L("Yumuşak giriş") : L("Yumuşak bitiş"))
        }
    }

    @ViewBuilder private var menu: some View {
        Button(L("Çalma çizgisinde böl")) { perform { session.splitAtPlayhead() } }
        Button(L("Çoğalt")) { perform { session.duplicateSelection() } }
        if !clip.takes.isEmpty { Menu(L("Kayıtlar")) { takeItems }.disabled(look.isRecording) }
        Button(clip.mute ? L("Klibin sesini aç") : L("Klibi sustur")) { perform { session.toggleMuteOfSelection() } }
        if clip.hasNotes {
            Button(L("Notaları düzenle")) { session.edit(clip.id) }
            if let track = session.project.tracks.first(where: { $0.clips.contains { $0.id == clip.id } }), track.instrument?.isDrums == false {
                Button(L("Ezgiye akor bul…")) { session.askMelody(for: clip.id) }.disabled(look.isBusy)
            }
        } else if let track = session.project.tracks.first(where: { $0.clips.contains { $0.id == clip.id } }) {
            Button(L("Hız ve perde…")) { session.askingStretch = session.stretchQuestion(for: clip.id) }.disabled(look.isRecording)
            Button(L("Ters çevir")) { session.reverse(clip.id) }.disabled(look.isBusy)
            Button(L("Sessizlikleri çıkar…")) { session.askSilence(for: clip.id) }.disabled(look.isBusy)
            Button(L("Ses yüksekliğini eşitle…")) { session.askRide(for: clip.id) }.disabled(look.isBusy)
            Button(L("Gürültüyü azalt…")) { session.askNoise(for: clip.id) }.disabled(look.isBusy)
            Button(L("Perdeyi düzelt…")) { session.askTuning(for: clip.id) }.disabled(look.isBusy)
            Button(L("Ezgiye akor bul…")) { session.askMelody(for: clip.id) }.disabled(look.isBusy)
            Button(L("İkinci ses ekle…")) { session.askHarmony(for: clip.id) }.disabled(look.isBusy)
            Button(L("Zamanlamayı düzelt…")) { session.askTiming(for: clip.id) }.disabled(look.isBusy)
            Button(L("Bu sesten enstrüman yap")) { session.makeInstrument(from: clip.id) }.disabled(look.isRecording)
            Button(L("Vuruşlarını tuşlara dağıt")) { session.makePads(from: clip.id) }.disabled(look.isRecording)
            Button(L("Ağızla ritmi davula çevir…")) { session.askBeat(for: clip.id) }.disabled(look.isBusy)
            Button(L("Tempoyu ve tonu bul…")) { session.listen(to: clip.id) }
                .disabled(look.isBusy)
            Button(L("Kanalı notalara çevir…")) { StemSplitter.shared.askingNotes = session.noteRequest(for: track) }
                .disabled(look.isBusy)
            Button(L("Yapay zekâ yeniden çalsın…")) { StemSplitter.shared.askingPart = session.rewriteQuestion(for: clip.id) }
                .disabled(look.isBusy)
        }
        if let file = clip.file.flatMap(session.project.file) {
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

/// What a fade takes away: above the line from silence to the full level.
private struct FadeShape: Shape {
    let rising: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rising ? rect.minX : rect.maxX, y: rect.maxY),
        ])
        return path
    }
}

/// A take that grows while it is recorded.
private struct LiveTakeView: View {
    @ObservedObject var playback: Session.Playback
    let id: UUID
    let pointsPerSecond, height: Double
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
            .frame(width: width, height: height)
            .background(Color.red.opacity(0.45))
            .overlay(alignment: .bottomLeading) {
                if take.rounds > 0 { Text(L("%ld. kayıt", take.rounds + 1)).font(.caption2).fixedSize().padding(5) }
            }
            .clipShape(.rect(cornerRadius: 6))
            .offset(x: take.start * pointsPerSecond, y: 6)
            .allowsHitTesting(false)
        }
    }
}

struct WaveformTile: View {
    let waveform: Waveform?
    let start: Double
    let pointsPerSecond: Double
    var gain = 1.0

    var body: some View {
        Canvas { context, size in
            guard let waveform, !waveform.peaks.isEmpty else { return }
            var path = Path()
            for x in stride(from: 0.0, to: size.width, by: 1) {
                let time = start + x / pointsPerSecond
                let peak = min(1, gain * Double(waveform.peak(from: time, to: time + 1 / pointsPerSecond)))
                let height = max(1, peak * (size.height - 8))
                path.addRect(CGRect(x: x, y: (size.height - height) / 2, width: 1, height: height))
            }
            context.fill(path, with: .color(Theme.silver))
        }
        .allowsHitTesting(false)
    }
}

/// A part of a clip with notes, from `start` seconds behind its beginning on.
private struct NotesTile: View {
    let clip: Project.Clip
    let tempo: TempoMap
    let start: Double
    let pointsPerSecond: Double

    var body: some View {
        Canvas { context, size in
            let notes = clip.heardNotes(tempo)
            guard let low = notes.map(\.pitch).min(), let high = notes.map(\.pitch).max() else { return }
            // At least an octave, below the name of the clip.
            let rows = Double(max(12, high - low + 1)), top = 18.0
            let row = (size.height - top - 6) / rows
            let highest = Double(high) + (rows - Double(high - low + 1)) / 2
            var path = Path()
            for note in notes {
                let x = (note.start - start) * pointsPerSecond, width = max(1.5, note.length * pointsPerSecond - 0.5)
                guard x < size.width, x + width > 0 else { continue }
                path.addRect(CGRect(x: x, y: top + (highest - Double(note.pitch)) * row, width: width, height: max(1.5, row - 0.5)))
            }
            context.fill(path, with: .color(Theme.silver))
        }
        .allowsHitTesting(false)
    }
}
