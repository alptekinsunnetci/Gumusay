// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

struct GumusayApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Gümüşay", id: AppDelegate.mainWindow) {
            ArrangeView()
                .environmentObject(Session.shared)
                .preferredColorScheme(.dark)
                .frame(minWidth: 860, minHeight: 480)
        }
        // Not wider than the screen: a question at the start keeps macOS from
        // moving the window into view.
        .defaultSize(width: min(1180, NSScreen.main?.visibleFrame.width ?? 1180), height: 720)
        .commands { ProjectCommands(session: .shared) }
        Settings {
            SettingsView().environmentObject(Updater.shared)
        }
    }
}

private struct HeightItems: View {
    @ObservedObject var session: Session

    var body: some View {
        Picker(L("Kanal yüksekliği"), selection: $session.trackHeight) { ForEach(TrackHeight.allCases) { Text($0.name).tag($0) } }
        Button(L("Kanalları yükselt")) { change(higher: true) }.keyboardShortcut("+", modifiers: [.command, .control]).disabled(session.trackHeight == .high)
        Button(L("Kanalları alçalt")) { change(higher: false) }.keyboardShortcut("-", modifiers: [.command, .control]).disabled(session.trackHeight == .low)
    }

    private func change(higher: Bool) { if let next = session.trackHeight.next(higher: higher) { session.trackHeight = next } }
}

private struct ProjectCommands: Commands {
    @ObservedObject var session: Session
    @ObservedObject private var splitter = StemSplitter.shared

    /// While something is typed, these commands belong to the text.
    @MainActor private func edit(_ action: Selector, _ otherwise: () -> Void) {
        let place = NSApp.keyWindow?.firstResponder
        if place is NSText || (action == #selector(NSResponder.selectAll(_:)) && place is PianoRollView) {
            NSApp.sendAction(action, to: place, from: nil)
        } else {
            otherwise()
        }
    }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L("Gümüşay Hakkında")) { AboutWindow.show() }
            Button(L("Güncellemeleri denetle…")) { Updater.shared.checkNow() }
        }
        CommandGroup(replacing: .newItem) {
            Button(L("Yeni proje")) { session.newProject() }.keyboardShortcut("n")
            TemplateMenu(session: session)
            Button(L("Aç…")) { session.openProject() }.keyboardShortcut("o")
            Menu(L("Son projeler")) {
                ForEach(session.recentProjects, id: \.self) { url in
                    Button(ProjectPackage(url: url).name) { session.open([url]) }
                }
            }
            .disabled(session.recentProjects.isEmpty)
            Divider()
            Button(L("Ses, MIDI veya nota ekle…")) { session.chooseFiles() }.keyboardShortcut("i")
            Button(L("Video ekle…")) { session.chooseVideo() }.keyboardShortcut("i", modifiers: [.command, .shift]).disabled(session.isRecording || session.tuning != nil)
            Button(L("Başka projeden kanal ekle…")) { session.chooseOtherProject() }.keyboardShortcut("i", modifiers: [.command, .control]).disabled(session.isRecording)
            Button(L("Dışa aktar…")) { session.exporting = true }.keyboardShortcut("e").disabled(session.project.tracks.isEmpty)
            Button(L("Videoyu dışa aktar…")) { session.exportsFilm = true }.keyboardShortcut("e", modifiers: [.command, .control]).disabled(session.project.video == nil)
            Button(L("Söz videosu…")) { session.showsVideo = true }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(session.project.lyrics.isEmpty)
            Button(L("MIDI olarak dışa aktar…")) { session.exportMidi() }.disabled(session.project.midiFile.parts.isEmpty)
            Button(L("DAWproject olarak dışa aktar…")) { session.exportExchanged() }.disabled(session.project.clips.isEmpty)
        }
        CommandGroup(before: .saveItem) {
            Button(L("Kaydet")) { session.save() }.keyboardShortcut("s")
            Button(L("Farklı kaydet…")) { session.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift])
            Button(L("Eski hâlleri…")) { session.showsVersions = true }.keyboardShortcut("s", modifiers: [.command, .option]).disabled(session.package == nil)
        }
        CommandGroup(replacing: .printItem) {
            Button(L("Şarkı kâğıdı…")) { session.showsSongSheet = true }.keyboardShortcut("p").disabled(!session.hasSongSheet)
            Button(L("Nota kâğıdı…")) { session.showsScore = true }.keyboardShortcut("p", modifiers: [.command, .shift]).disabled(!session.hasScore)
        }
        CommandGroup(before: .toolbar) {
            Button(L("Yakınlaştır")) { session.zoom(to: session.pointsPerSecond * 1.5) }.keyboardShortcut("+")
            Button(L("Uzaklaştır")) { session.zoom(to: session.pointsPerSecond / 1.5) }.keyboardShortcut("-")
            HeightItems(session: session)
            Toggle(L("Cetvelde ölçüleri göster"), isOn: $session.showsBars)
            GridPicker(session: session)
            Toggle(L("Otomasyon"), isOn: $session.showsAutomation).keyboardShortcut("a", modifiers: []).disabled(session.isNaming)
            Toggle(L("Oynatırken otomasyon yaz"), isOn: $session.writesAutomation).keyboardShortcut("w", modifiers: []).disabled(session.isNaming)
            Toggle(L("Mikser"), isOn: $session.showsMixer).keyboardShortcut("x", modifiers: []).disabled(session.isNaming)
            Button(L("Sesler")) { SoundWindow.toggle(session: session) }.keyboardShortcut("l")
            Button(L("Ses ölçeri")) { MeterWindow.toggle(session: session) }.keyboardShortcut("l", modifiers: [.command, .shift])
            Button(L("Sözler")) { LyricsWindow.toggle(session: session) }.keyboardShortcut("y", modifiers: [.command, .shift])
            Button(L("Notlar")) { RemarksWindow.toggle(session: session) }.keyboardShortcut("n", modifiers: [.command, .control])
            Button(L("Video")) { VideoWindow.toggle(session: session) }.keyboardShortcut("v", modifiers: [.command, .control])
            Divider()
        }
        // While a name is typed, these keys belong to the text.
        CommandGroup(replacing: .undoRedo) {
            Button(L("Geri al")) { session.undo() }.keyboardShortcut("z")
                .disabled(!session.canUndo || session.isNaming)
            Button(L("Yinele")) { session.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!session.canRedo || session.isNaming)
        }
        CommandGroup(replacing: .pasteboard) {
            Button(L("Kes")) { edit(#selector(NSText.cut(_:))) { session.cutSelection() } }.keyboardShortcut("x")
            Button(L("Kopyala")) { edit(#selector(NSText.copy(_:))) { session.copySelection() } }.keyboardShortcut("c")
            Button(L("Yapıştır")) { edit(#selector(NSText.paste(_:))) { session.paste() } }.keyboardShortcut("v")
            Button(L("Tümünü seç")) { edit(#selector(NSResponder.selectAll(_:))) { session.selectAll() } }.keyboardShortcut("a")
        }
        menus
    }

    /// Apart from the others, because SwiftUI takes ten at most.
    @CommandsBuilder private var menus: some Commands {
        CommandMenu(L("Kanal")) {
            Button(L("Yeni ses kanalı")) { session.addTrack() }.keyboardShortcut("n", modifiers: [.command, .option])
            Menu(L("Yeni enstrüman kanalı")) { InstrumentList(instruments: session.instruments, choose: session.addInstrumentTrack) }
            Menu(L("Yeni davul ritmi")) { RhythmList(fits: session.fits, choose: session.addRhythm) }.disabled(session.isRecording)
            Button(L("Yeni bus")) { session.addBus() }.keyboardShortcut("b", modifiers: [.command, .option])
            Button(L("Kanalları dengele…")) { Task { await session.balanceTracks() } }.keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(session.project.heardTracks.isEmpty || session.isRecording || session.balanceProgress != nil || session.exportProgress != nil)
            Button(L("Referans şarkıyla karşılaştır…")) { ComparisonWindow.toggle(session: session) }.disabled(session.project.tracks.isEmpty)
            Button(L("Miks / referans")) { session.toggleComparison() }.keyboardShortcut("b", modifiers: []).disabled(session.comparison == nil || session.isNaming || session.isRecording)
            Button(L("Tınıyı bir şarkıya yaklaştır…")) { session.chooseTone() }
                .disabled(session.project.heardTracks.isEmpty || session.tuning != nil || session.isRecording)
            Button(L("Kanalı çoğalt")) { if let track = session.trackInHand { session.duplicate(track: track) } }.keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(session.trackInHand == nil || session.isRecording)
            Button(L("Adını değiştir…")) { session.renaming = session.trackInHand }.disabled(session.trackInHand == nil)
            Button(L("Kanalı sil")) { if let track = session.trackInHand { session.remove(track: track) } }
                .disabled(session.trackInHand == nil || session.isRecording || session.isNaming)
            Group {
                Button(L("Kanalı sustur / aç")) { session.toggleMuteOfTracks() }.keyboardShortcut("m", modifiers: [])
                Button(L("Yalnız bu kanalı çal")) { session.toggleSoloOfTracks() }.keyboardShortcut("s", modifiers: [])
            }
            .disabled(session.tracksForFolder.isEmpty || session.isNaming)
            Button(L("Klasöre koy…")) { session.addFolder(of: session.tracksForFolder) }.keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(session.tracksForFolder.isEmpty || session.isRecording)
            Button(session.trackInHand.flatMap { id in session.project.tracks.first { $0.id == id } }?.frozen == nil ? L("Kanalı dondur") : L("Kanalı çöz")) {
                if let track = session.trackInHand { session.toggleFrozen(track) }
            }
            .keyboardShortcut("f", modifiers: [.command, .shift]).disabled(session.trackInHand == nil || session.tuning != nil || session.isRecording)
            Button(L("Efektleriyle sese çevir")) { if let track = session.trackInHand { session.bounce(track) } }.keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(session.trackInHand == nil || session.tuning != nil || session.isRecording)
            Divider()
            Button(L("Asistana söyle…")) { splitter.askingAssistant = AssistantQuestion() }.keyboardShortcut("j")
                .disabled(splitter.work != nil || session.isRecording)
            Button(L("Kanalı notalara çevir…")) { splitter.askingNotes = session.trackInHand.flatMap { id in session.project.tracks.first { $0.id == id } }.flatMap(session.noteRequest) }
                .disabled(splitter.work != nil || session.isRecording || session.trackInHand.flatMap { id in session.project.tracks.first { $0.id == id } }?.instrument != nil || session.trackInHand == nil)
            Button(L("Sözleri dinle ve yaz…")) { splitter.askingLyrics = session.lyricsQuestion }
                .disabled(splitter.work != nil || session.lyricsQuestion == nil || session.isRecording)
            Button(L("Konuşmayı temizle…")) { session.askSpeech() }.disabled(session.speechIsBusy)
            Button(L("Yapay zekâ çalsın…")) { splitter.askingPart = session.partQuestion }.keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(splitter.work != nil || session.partQuestion == nil || session.isRecording)
            Button(L("Yapay zekâ şarkı yazsın…")) { splitter.askingSong = true }.keyboardShortcut("y", modifiers: [.command, .option])
                .disabled(splitter.work != nil || session.isRecording)
        }
        CommandMenu(L("Klip")) {
            Button(L("Çalma çizgisinde böl")) { session.splitAtPlayhead() }.keyboardShortcut("t")
                .disabled(session.project.tracks.isEmpty)
            Group {
                Button(L("Çoğalt")) { session.duplicateSelection() }.keyboardShortcut("d")
                Button(L("Sustur / Aç")) { session.toggleMuteOfSelection() }.keyboardShortcut("m", modifiers: [.command, .option])
                Divider()
                Button(L("Sesini artır (+1 dB)")) { session.changeGainOfSelection(by: 1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button(L("Sesini azalt (−1 dB)")) { session.changeGainOfSelection(by: -1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Button(L("En yüksek sesi −1 dB yap")) { session.normalizeSelection() }
                Button(L("Sesini sıfırla")) { session.resetGainOfSelection() }
                Button(L("Çalma çizgisine kadar yumuşak girsin")) { session.fadeAtPlayhead(.leading) }.disabled(session.selectedAudioClip == nil)
                Button(L("Çalma çizgisinden sonra yumuşak bitsin")) { session.fadeAtPlayhead(.trailing) }.disabled(session.selectedAudioClip == nil)
            }
            .disabled(session.selection.isEmpty && session.selectedNotes.isEmpty || session.isNaming || session.showsTempo)
            Divider()
            Button(L("Sil")) { session.deleteSelection() }.keyboardShortcut(.delete, modifiers: [])
                .disabled(session.selection.isEmpty && session.selectedNotes.isEmpty && session.chosenWords == nil || session.isNaming || session.showsTempo)
            Divider()
            Group {
                Button(L("Önceki kayıt")) { session.stepTake(-1) }.keyboardShortcut(.upArrow, modifiers: .option)
                Button(L("Sonraki kayıt")) { session.stepTake(1) }.keyboardShortcut(.downArrow, modifiers: .option)
                Button(L("Yalnızca seçili kayıt kalsın")) { session.keepTakesOfSelection() }
            }
            .disabled(!session.selectionHasTakes || session.isRecording || session.isNaming || session.showsTempo)
            Divider()
            Button(L("Notaları düzenle")) { session.edit(session.selectedNotesClip) }.disabled(session.selectedNotesClip == nil)
            Button(L("Hız ve perde…")) { session.askingStretch = session.stretchQuestion() }.keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(session.selectedAudioClip == nil || session.isRecording)
            Button(L("Ters çevir")) { if let clip = session.selectedAudioClip { session.reverse(clip) } }.keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Sessizlikleri çıkar…")) { if let clip = session.selectedAudioClip { session.askSilence(for: clip) } }.keyboardShortcut("x", modifiers: [.command, .shift])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Ses yüksekliğini eşitle…")) { if let clip = session.selectedAudioClip { session.askRide(for: clip) } }.keyboardShortcut("y", modifiers: [.command, .option, .shift])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Gürültüyü azalt…")) { if let clip = session.selectedAudioClip { session.askNoise(for: clip) } }.keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Perdeyi düzelt…")) { if let clip = session.selectedAudioClip { session.askTuning(for: clip) } }.keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Ezgiye akor bul…")) { if let clip = session.selectedMelody { session.askMelody(for: clip) } }.keyboardShortcut("c", modifiers: [.command, .option, .shift])
                .disabled(session.selectedMelody == nil || session.tuning != nil || session.isRecording)
            Button(L("İkinci ses ekle…")) { if let clip = session.selectedAudioClip { session.askHarmony(for: clip) } }.keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Zamanlamayı düzelt…")) { if let clip = session.selectedAudioClip { session.askTiming(for: clip) } }.keyboardShortcut("u", modifiers: [.command, .option, .shift])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Bu sesten enstrüman yap")) { if let clip = session.selectedAudioClip { session.makeInstrument(from: clip) } }.keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(session.selectedAudioClip == nil || session.isRecording)
            Button(L("Vuruşlarını tuşlara dağıt")) { if let clip = session.selectedAudioClip { session.makePads(from: clip) } }.keyboardShortcut("i", modifiers: [.command, .option, .shift])
                .disabled(session.selectedAudioClip == nil || session.isRecording)
            Button(L("Ağızla ritmi davula çevir…")) { if let clip = session.selectedAudioClip { session.askBeat(for: clip) } }.keyboardShortcut("d", modifiers: [.command, .option, .shift])
                .disabled(session.selectedAudioClip == nil || session.tuning != nil || session.isRecording)
            Button(L("Yapay zekâ yeniden çalsın…")) { splitter.askingPart = session.rewriteQuestion(for: session.selectedAudioClip) }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(splitter.work != nil || session.selectedAudioClip == nil || session.isRecording)
            Divider()
            Button(L("Tüm klipleri seç")) { session.selectAll() }.keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(session.project.tracks.isEmpty)
            Menu(L("Klipten klibe git")) { StepItems(session: session) }
        }
        CommandMenu(L("Bölüm")) {
            Button(L("Çalma çizgisinden yeni bölüm")) { session.addSection() }.keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(session.project.tracks.isEmpty)
            Button(L("Önceki bölüme git")) { session.goToSection(later: false) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(session.project.sections.isEmpty)
            Button(L("Sonraki bölüme git")) { session.goToSection(later: true) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(session.project.sections.isEmpty)
            Button(L("Döngüden şarkı kur…")) { session.askPlan() }.keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(session.project.clips.isEmpty || session.isRecording)
            Divider()
            // The one at the playhead.
            SectionItems(session: session, hasKeys: true) { session.sectionAtPlayhead }
                .disabled(session.project.sections.isEmpty)
        }
        CommandMenu(L("Akor")) {
            Button(L("Akorları bul")) { session.findChords() }.keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(session.project.clips.isEmpty || session.listening != nil || session.isRecording)
            Button(L("Çalma çizgisine akor yaz…")) { session.askChord() }.keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(session.project.tracks.isEmpty || session.isRecording)
            Button(L("Eşlik eden orkestra…")) { session.askBand() }.keyboardShortcut("b", modifiers: [.command, .option, .shift])
                .disabled(session.askingBand != nil || session.isRecording)
            Divider()
            Group {
                // The one at the playhead.
                ChordItems(session: session) { session.chordAtPlayhead }
                Divider()
                Menu(L("Akorları çalan kanal ekle")) { InstrumentList(instruments: session.instruments, choose: session.addChordTrack) }
                Button(L("Bütün akorları kaldır")) { session.removeChords() }
            }
            .disabled(session.project.chords.isEmpty || session.isRecording)
        }
        CommandMenu(L("Nota")) {
            Group {
                Button(L("Izgaraya oturt")) { session.quantizeNotes() }.keyboardShortcut("q", modifiers: [])
                Button(L("Bir oktav yukarı")) { session.transposeNotes(by: 12) }
                Button(L("Bir oktav aşağı")) { session.transposeNotes(by: -12) }
                Menu(L("Akorları arpeje çevir")) {
                    ForEach(Arpeggio.allCases, id: \.self) { arpeggio in Button(arpeggio.name) { session.arpeggiate(arpeggio) } }
                }
            }
            .disabled(session.selectedNotes.isEmpty || session.isNaming)
            Menu(L("Davul geçişi")) {
                if let drums = session.drumsInHand { FillList(session: session, clip: drums.clip, instrument: drums.instrument) }
            }
            .disabled(session.drumsInHand == nil)
            Divider()
            Toggle(L("Bilgisayarın klavyesiyle çal"), isOn: $session.isTyping).keyboardShortcut("k")
            Menu(L("Kolay çalma")) { EasyKeysItems(session: session) }
        }
        CommandMenu(L("Çalma")) {
            Group {
                Button(L("Çal / Durdur")) { session.togglePlay() }.keyboardShortcut(.space, modifiers: [])
                Button(session.isRecording ? L("Kaydı bitir") : L("Kayda başla")) { session.toggleRecording() }
                    .keyboardShortcut("r", modifiers: [])
                Button(L("Az önce çaldığımı yakala")) { session.capture() }.keyboardShortcut("r").disabled(session.isRecording)
                Button(L("Başa dön")) { session.seek(0) }.keyboardShortcut(.return, modifiers: []).disabled(session.showsTempo)
                Divider()
                Toggle(L("Döngü"), isOn: Binding(get: { session.project.loop?.on ?? false }, set: { _ in session.toggleLoop() }))
                    .keyboardShortcut("c", modifiers: [])
                Button(L("Seçimi döngüye al")) { session.loopSelection() }.keyboardShortcut("c", modifiers: .shift).disabled(session.selection.isEmpty || session.isRecording)
                Toggle(L("Metronom"), isOn: $session.metronome).keyboardShortcut("k", modifiers: [])
            }
            .disabled(session.isNaming)
            Group {
                Toggle(L("Yalnızca döngünün içini kaydet"), isOn: Binding(get: { session.recordsInside }, set: { _ in session.toggleRecordingInside() }))
                    .keyboardShortcut("r", modifiers: .shift).disabled(session.isNaming || session.isRecording)
                LeadInPicker(session: session)
                Toggle(L("Kayıttan önce bir ölçü say"), isOn: $session.countsIn)
                Button(L("Akort aleti")) { TunerWindow.toggle(session: session) }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button(L("MIDI denetleyici…")) { KnobDesk.shared.ask() }
            }
            Button(L("Tempoyu ve tonu şarkıdan bul…")) { if let clip = session.clipToHear { session.listen(to: clip) } }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(session.clipToHear == nil || session.listening != nil || session.isRecording)
            PracticeSpeedPicker(session: session).pickerStyle(.menu)
            Button(L("Daha yavaş çal")) { session.setPracticeSpeed(PracticeSpeed.next(to: session.practiceSpeed, faster: false)) }
                .keyboardShortcut("-", modifiers: [.command, .option]).disabled(session.isRecording)
            Button(L("Daha hızlı çal")) { session.setPracticeSpeed(PracticeSpeed.next(to: session.practiceSpeed, faster: true)) }
                .keyboardShortcut("+", modifiers: [.command, .option]).disabled(session.isRecording)
            TrainerItems(session: session)
            Divider()
            Button(L("Tempo ve ölçü…")) { session.showsTempo = true }.keyboardShortcut("t", modifiers: [.command, .option])
            Button(L("Buradan sonra başka tempo…")) {
                session.addTempoChange()
                session.showsTempo = true
            }
            .keyboardShortcut("t", modifiers: [.command, .option, .shift])
            .disabled(session.isRecording)
            Button(L("Tonu değiştir…")) { session.showsTranspose = true }.keyboardShortcut("k", modifiers: [.command, .option, .shift])
                .disabled(session.project.clips.isEmpty || session.isRecording)
            Button(L("Makam ve perdeler…")) { session.showsMakam = true }.keyboardShortcut("m", modifiers: [.command, .option, .shift]).disabled(session.isRecording)
        }
        CommandGroup(replacing: .help) {
            Button(L("Gümüşay Yardım")) { HelpWindow.toggle() }.keyboardShortcut("?")
            Button(L("Klavye kısayolları")) { ShortcutsWindow.toggle() }.keyboardShortcut("/")
            Button(L("Örnek şarkıyı aç")) { session.openExample() }.disabled(session.isRecording)
            Button(L("Yenilikler")) { AboutWindow.show(.news) }
            Button(L("Sorun bildir…")) { ProblemWindow.toggle() }
            Link(L("Kaynak kodu"), destination: AppInfo.sourceURL)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The project that an update may close as it is.
    static var answered: Project?
    static let mainWindow = "main"
    /// Set when the question about the open project was already asked.
    /// Projects from the Finder can arrive before the launch is finished.
    private var toOpen: [URL] = []
    private var launched = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        NSApp.registerUserInterfaceItemSearchHandler(HelpSearch.shared)
        KeyGuard.start()
        let arguments = CommandLine.arguments
        toOpen += CommandLineTool.filesToOpen(arguments)
        let session = Session.shared
        // After this, so that the window is there first.
        DispatchQueue.main.async { [self] in
            // First: another project would take the place of the lost one.
            session.offerRecovery()
            if !toOpen.isEmpty { session.open(toOpen) }
            if let song = session.project.clips.first(where: { !$0.hasNotes }) {
                if arguments.contains("--stretch") { session.askingStretch = session.stretchQuestion(for: song.id) }
                if let words = CommandLineTool.value(of: "--stretch", arguments)?.split(separator: ","), let speed = words.first.flatMap({ Double($0) }) {
                    session.stretch([song.id], speed: speed, pitch: words.count > 1 ? Double(words[1]) ?? 0 : 0, following: nil)
                }
            }
            if let option = arguments.first(where: { $0.hasPrefix("--tune") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askTuning(for: song.id, asking: option != "--tune=now")
            }
            if let option = arguments.first(where: { $0.hasPrefix("--timing") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askTiming(for: song.id, asking: option != "--timing=now")
            }
            if let option = arguments.first(where: { $0.hasPrefix("--harmony") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askHarmony(for: song.id, asking: option != "--harmony=now")
            }
            if let option = arguments.first(where: { $0.hasPrefix("--noise") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askNoise(for: song.id, asking: option != "--noise=now")
            }
            if let option = arguments.first(where: { $0.hasPrefix("--silence") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askSilence(for: song.id, asking: option != "--silence=now")
            }
            if arguments.contains("--melody"), let clip = session.project.clips.first { session.askMelody(for: clip.id) }
            if let option = arguments.first(where: { $0.hasPrefix("--even") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askRide(for: song.id, asking: option != "--even=now")
            }
            if let option = arguments.first(where: { $0.hasPrefix("--beatbox") }), let song = session.project.clips.first(where: { !$0.hasNotes }) {
                session.askBeat(for: song.id, asking: option != "--beatbox=now")
            }
            if let file = CommandLineTool.value(of: "--tracks-from", arguments) { session.askTracks(from: URL(filePath: file)) }
            if let file = CommandLineTool.value(of: "--tracks-from-now", arguments) { session.askTracks(from: URL(filePath: file), asking: false) }
            if arguments.contains("--reverse"), let song = session.project.clips.first(where: { !$0.hasNotes }) { session.reverse(song.id) }
            if let file = CommandLineTool.value(of: "--tone", arguments) { session.askTone(like: URL(filePath: file)) }
            if let file = CommandLineTool.value(of: "--tone-now", arguments) { session.askTone(like: URL(filePath: file), asking: false) }
            if let id = CommandLineTool.value(of: "--rhythm", arguments), let rhythm = Rhythm.all.first(where: { $0.id == id }) { session.addRhythm(rhythm) }
            if arguments.contains("--bounce"), let track = session.project.tracks.first { session.bounce(track.id) }
            if let file = CommandLineTool.value(of: "--sound", arguments).map({ URL(filePath: $0) }) {
                SoundDesk.shared.show(file.deletingLastPathComponent())
                session.place([file], on: nil, at: 0)
            }
            if let name = CommandLineTool.value(of: "--chain", arguments), let track = session.project.tracks.first,
               let chain = EffectChain.Kind.allCases.flatMap(\.chains).first(where: { $0.name == name }) {
                session.setChain(chain, of: track.id)
            }
            if let name = CommandLineTool.value(of: "--folder", arguments) { session.addFolder(named: name, isClosed: arguments.contains("--closed")) }
            if let url = CommandLineTool.projectToSave(arguments) {
                if session.tuning == nil { session.save(to: ProjectPackage(url: url)) } else { Task {
                    while session.tuning != nil { try? await Task.sleep(for: .seconds(0.1)) }
                    session.save(to: ProjectPackage(url: url))
                } }
            }
            if let id = CommandLineTool.value(of: "--template", arguments), let template = ProjectTemplate.all.first(where: { $0.id == id }) { session.newProject(from: template) }
            if arguments.contains("--versions") { session.showsVersions = session.package != nil }
            if let speed = CommandLineTool.value(of: "--practice", arguments).flatMap(Double.init) { session.setPracticeSpeed(speed) }
            if let id = CommandLineTool.value(of: "--makam", arguments), let makam = Makam.all.first(where: { $0.id == id }) {
                session.setIntonation(Intonation(makam, tonic: makam.written))
                session.showsMakam = arguments.contains("--shows-makam")
            }
            if let style = CommandLineTool.value(of: "--band", arguments) { session.askBand(style: style) }
            if arguments.contains("--example") { session.openExample() }
            if let style = CommandLineTool.value(of: "--band-now", arguments) { session.addBandExample(style: style) }
            if let form = CommandLineTool.value(of: "--build", arguments) { session.askPlan(form: form) }
            if let form = CommandLineTool.value(of: "--build-now", arguments) { session.askPlan(form: form, asking: false) }
            if let file = CommandLineTool.value(of: "--built", arguments) { session.save(to: ProjectPackage(url: URL(filePath: file))) }
            if arguments.contains("--typing") { session.isTyping = true }
            if let chords = CommandLineTool.value(of: "--easy", arguments).flatMap(EasyKeys.Chords.init) {
                session.easyKeys = EasyKeys(notes: .white, chords: chords, bass: true)
                if let track = session.project.tracks.last(where: { $0.instrument?.isDrums == false }) { session.armOnly(track.id) }
            }
            if arguments.contains("--freeze"), let track = session.project.tracks.first { session.toggleFrozen(track.id) }
            if arguments.contains("--trainer") { session.askingTrainer = true }
            if arguments.contains("--train") { session.train(LoopTrainer(first: 0.5, goal: 1, step: 0.25, rounds: 1)) }
            if arguments.contains("--tempo") { session.showsTempo = true }
            if arguments.contains("--transpose") { session.showsTranspose = true }
            for remark in arguments where remark.hasPrefix("--remark=") {
                let parts = remark.dropFirst(9).split(separator: ":", maxSplits: 1).map(String.init)
                if parts.count == 2 { session.addRemark(parts[1], at: Double(parts[0])) }
            }
            if let list = CommandLineTool.value(of: "--details", arguments) {
                session.setDetails(list, cover: CommandLineTool.value(of: "--cover", arguments).map { URL(filePath: $0) })
            }
            if arguments.contains("--remarks") { RemarksWindow.show(session: session) }
            if arguments.contains("--lyrics") { StemSplitter.shared.askingLyrics = session.lyricsQuestion }
            if let file = CommandLineTool.value(of: "--lyrics", arguments), let words = try? Data(contentsOf: URL(filePath: file)),
               let heard = try? JSONDecoder().decode(HeardLyrics.self, from: words) {
                session.setLyrics(heard)
            }
            if let folder = CommandLineTool.value(of: "--sounds", arguments) {
                SoundWindow.toggle(session: session)
                SoundDesk.shared.show(URL(filePath: folder))
            }
            if let words = CommandLineTool.value(of: "--words", arguments)?.split(separator: "-").map({ $0.split(separator: ".").compactMap { Int($0) } }),
               words.count == 2, words.allSatisfy({ $0.count == 2 }) {
                session.cutsWords = true
                session.chosenWords = WordPlace(words[0][0], words[0][1])...WordPlace(words[1][0], words[1][1])
                if arguments.contains("--cut") {
                    Task {
                        while session.tuning != nil { try? await Task.sleep(for: .seconds(0.1)) }
                        session.cutChosenWords()
                    }
                }
            }
            if let file = CommandLineTool.value(of: "--film", arguments) {
                Task {
                    while session.tuning != nil || arguments.contains("--cut") && session.chosenWords != nil { try? await Task.sleep(for: .seconds(0.1)) }
                    let look = CommandLineTool.value(of: "--film-look", arguments)?.split(separator: ",").map(String.init) ?? []
                    session.writeFilm(to: URL(filePath: file), look: FilmLook(shape: look.first.flatMap(FilmLook.Shape.init) ?? .same, subtitles: look.last.flatMap(FilmLook.Subtitles.init) ?? .none),
                                      showing: false)
                }
            }
            if arguments.contains("--film") {
                Task {
                    while session.tuning != nil { try? await Task.sleep(for: .seconds(0.1)) }
                    session.exportsFilm = true
                }
            }
            if arguments.contains("--speech") { session.askSpeech() }
            if let page = CommandLineTool.value(of: "--about", arguments).flatMap(AboutWindow.Page.init) { AboutWindow.show(page) }
            if arguments.contains("--problem") { ProblemWindow.toggle() }
            if arguments.contains("--shortcuts") { ShortcutsWindow.toggle() }
            if let words = CommandLineTool.value(of: "--help-about", arguments) { HelpWindow.toggle(about: words) }
            if let file = CommandLineTool.value(of: "--shortcuts", arguments) {
                let all = Shortcut.all()
                let text = all.map { "\($0.menu)\t\($0.title)\t\($0.keys)" } + Shortcut.doubles(all).map { "TWICE \($0)" }
                try? text.joined(separator: "\n").write(to: URL(filePath: file), atomically: true, encoding: .utf8)
            }
            if arguments.contains("--sheet") { session.showsSongSheet = true }
            if arguments.contains("--score") { session.showsScore = true }
            if arguments.contains("--video") { session.showsVideo = true }
            if let file = CommandLineTool.value(of: "--video", arguments) {
                session.writeVideo(to: URL(filePath: file), shape: .wide, look: LyricLook(theme: .sunset, title: "Gümüşay", artist: "Demo"), withChords: true, withoutVoice: false, isLoud: true, showing: false)
            }
            if let file = CommandLineTool.value(of: "--score", arguments).map({ URL(filePath: $0) }) {
                let music = Score(session.project, tracks: Score.tracks(of: session.project), title: "Gümüşay", for: session.project.intonation?.makam == nil ? .concert : .makam).musicXML
                Task {
                    do {
                        try Data(music.utf8).write(to: file.deletingPathExtension().appendingPathExtension("musicxml"))
                        try await ScoreEngraver.shared.pdf(of: music, paper: CGSize(width: 595, height: 842), scale: 0.9).write(to: file, options: .atomic)
                    } catch { NSLog("Sheet music: \(error)") }
                }
            }
            if let knobs = CommandLineTool.value(of: "--knobs", arguments) { KnobDesk.shared.show(knobs, in: session) }
            if let file = CommandLineTool.value(of: "--compare", arguments) { session.compare(with: URL(filePath: file)) }
            if arguments.contains("--meter") { MeterWindow.toggle(session: session) }
            if let tone = CommandLineTool.value(of: "--tuner", arguments).flatMap(Double.init) { TunerWindow.toggle(session: session, example: tone) }
            if let file = CommandLineTool.value(of: "--measure", arguments) { Task { await Measure.run(session, file: URL(filePath: file)) } }
            if arguments.contains("--play") { session.togglePlay() }
            if arguments.contains("--capture") {
                Task {
                    await session.captureExample()
                    if let file = CommandLineTool.value(of: "--captured", arguments) { session.save(to: ProjectPackage(url: URL(filePath: file))) }
                }
            }
            if arguments.contains("--feel") { session.feelExample() }
            if arguments.contains("--write") { Task { await session.writeExample() } }
            if arguments.contains("--export") { session.exporting = true }
            if let file = CommandLineTool.value(of: "--exchange", arguments) { session.exportExchanged(to: URL(filePath: file)) }
            if let folder = CommandLineTool.value(of: "--export-tracks", arguments) {
                Task {
                    while session.tuning != nil { try? await Task.sleep(for: .seconds(0.1)) }
                    await session.exportTracks(to: URL(filePath: folder), as: .wav, showing: false)
                }
            }
            if let file = CommandLineTool.value(of: "--export", arguments).map({ URL(filePath: $0) }) {
                let target = CommandLineTool.value(of: "--target", arguments).flatMap(Mastering.Target.init)
                Task {
                    while session.tuning != nil || arguments.contains("--cut") && session.chosenWords != nil { try? await Task.sleep(for: .seconds(0.1)) }
                    let format = CommandLineTool.value(of: "--format", arguments).flatMap(SoundFile.Format.init(rawValue:)) ?? .init(fileExtension: file.pathExtension)
                    await session.export(to: file, as: format ?? .wav, target: target, part: arguments.contains("--loop-only") ? session.loopToExport : nil,
                                         slowed: arguments.contains("--slowed"))
                }
            }
            if let track = session.project.tracks.first, let song = session.stemRequest(for: track),
               let model = CommandLineTool.split(arguments) {
                if let model { StemSplitter.shared.split(song, with: model, download: false) } else { StemSplitter.shared.asking = song }
            }
            if arguments.contains("--listen"), let clip = session.clipToHear { session.listen(to: clip) }
            if arguments.contains("--follow"), let id = session.clipToHear, let clip = session.project.clip(id) {
                Task {
                    guard let song = await session.hear(clip), let tempo = song.tempo else { return }
                    session.use(.init(name: "", clip: id, song: song), bpm: tempo.bpm, key: song.key, aligning: true, following: tempo.bars(at: tempo.bpm), withChords: true)
                }
            }
            if arguments.contains("--chords") { session.findChords() }
            if arguments.contains("--notes"), let track = session.project.tracks.first, let request = session.noteRequest(for: track) {
                if StemSplitter.shared.store.hasNoteModel {
                    StemSplitter.shared.findNotes(request, sensitivity: 0.5, download: false)
                } else {
                    StemSplitter.shared.askingNotes = request
                }
            }
            if arguments.contains("--ask") { StemSplitter.shared.askingAssistant = AssistantQuestion() }
            if let request = CommandLineTool.value(of: "--ask", arguments) {
                StemSplitter.shared.askingAssistant = AssistantQuestion(request: request)
                if StemSplitter.shared.store.hasAssistantModel { StemSplitter.shared.ask(request, download: false) }
            }
            if arguments.contains("--song") { StemSplitter.shared.askingSong = true }
            if let words = CommandLineTool.value(of: "--song", arguments) {
                StemSplitter.shared.writeSong(SongWish(description: words, length: 12, tempo: session.project.tempo, seed: 7), count: 1, download: false)
            }
            if let instrument = CommandLineTool.part(arguments), let question = session.partQuestion {
                if let instrument, StemSplitter.shared.store.hasPartModel {
                    let request = PartRequest(instrument: instrument, start: 0, length: question.song.upperBound, tempo: session.project.tempo, seed: 7)
                    StemSplitter.shared.writeParts(request, count: 1, download: false)
                } else {
                    StemSplitter.shared.askingPart = question
                }
            }
            if let instrument = CommandLineTool.part(arguments, option: "--again"),
               let question = session.rewriteQuestion(for: session.project.clips.first?.id), let track = question.rewriting, let passage = question.loop {
                if let instrument, StemSplitter.shared.store.hasPartModel {
                    let request = PartRequest.rewriting(passage, songLength: question.song.upperBound, instrument: instrument, tempo: session.project.tempo, seed: 7)
                    StemSplitter.shared.rewrite(request, on: track.track, name: track.name, download: false)
                } else {
                    StemSplitter.shared.askingPart = question
                }
            }
        }
        session.scanPlugins()
        Updater.shared.start()
    }

    /// Often from the installer of a plug-in.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard launched else { return }
        Session.shared.scanPlugins()
        // The project may have been moved in the Finder.
        Session.shared.followPackage()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard launched else { return toOpen += urls }
        // Not into a mix that is being written.
        Task {
            while Session.shared.isMixing { try? await Task.sleep(for: .seconds(0.2)) }
            Session.shared.open(urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Session.shared.confirmClosing(answered: Self.answered) { return .terminateNow }
        // The question also comes after the window was closed.
        sender.windows.first { $0.identifier?.rawValue == Self.mainWindow }?.makeKeyAndOrderFront(nil)
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        StemSplitter.shared.cancel()
        Session.shared.close()
    }
}
