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
        /// What is being recorded, by track.
        @Published fileprivate(set) var takes: [UUID: LiveTake] = [:]
    }

    /// The tempo and the key of a clip.
    struct Heard: Identifiable {
        let id = UUID()
        let name: String
        let clip: UUID
        let song: HeardSong
    }

    struct LiveTake {
        static let peaksPerSecond = 20.0
        let start: Double
        var peaks: [Float] = []
        /// How often it went round the loop before.
        var rounds = 0

        /// The input had this level until now.
        mutating func add(_ db: Double, at time: Double) {
            let count = Int((time - start) * Self.peaksPerSecond)
            if count >= 0, count + Int(Self.peaksPerSecond) < peaks.count { (peaks, rounds) = ([], rounds + 1) }
            while peaks.count < count { peaks.append(Float(pow(10, db / 20))) }
        }
    }

    @Published private(set) var project = Project() { didSet { if project.barGroups != oldValue.barGroups { applyGroups() } } }
    @Published private(set) var package: ProjectPackage? { didSet { place = try? package?.url.bookmarkData() } }
    /// Finds the open project again when the Finder has moved or renamed it.
    private var place: Data?
    /// Those that somebody made here.
    @Published private(set) var templates: [ProjectPackage] = []
    private let templateStore = TemplateStore(folder: .applicationSupportDirectory.appending(path: "Gumusay/Templates"))
    @Published private(set) var recentProjects: [URL] = NSDocumentController.shared.recentDocumentURLs
    @Published private(set) var waveforms: [UUID: Waveform] = [:]
    /// The files that are being stretched. Their clips are not heard yet.
    @Published private(set) var stretching: Set<StretchedFile> = []
    /// 1 is as fast as the song is.
    @Published private(set) var practiceSpeed = 1.0
    /// The loop gets faster by itself.
    @Published private(set) var training: Training?
    @Published var askingTrainer = false

    struct Training: Equatable {
        let trainer: LoopTrainer
        /// How often the loop came to its end.
        var played = 0
    }
    /// Where the loop was the last time somebody looked.
    private var trainedAt = -1.0
    /// Goes on playing after another speed was chosen.
    private var resuming: Task<Void, Never>?
    /// The selected clips.
    @Published var selection: Set<UUID> = [] { didSet {
        if !selection.isEmpty, !selectedNotes.isEmpty { selectedNotes = [] }
        if !selection.isEmpty, chosenWords != nil { chosenWords = nil }
        if !selection.isEmpty, chosenTrack != nil { chosenTrack = nil }
    } }
    /// The words of the lyrics that ⌫ cuts out of the recording.
    @Published var chosenWords: ClosedRange<WordPlace>?
    /// How loud the files are of which words were cut.
    var fileLevels: [URL: [Float]] = [:]
    @Published var askingSpeech: SpeechQuestion?
    /// The track whose name is being edited.
    @Published var renaming: UUID?
    /// The track whose name was clicked, until a clip is selected or opened.
    @Published var chosenTrack: UUID?
    @Published var renamingSection: UUID?
    @Published var renamingFolder: UUID?
    /// The chord whose name is asked for.
    @Published var askingChord: ChordQuestion?
    @Published var askingBand: BandQuestion?
    /// Those that were tried while the question is open.
    var players: [BandRole: Project.Track] = [:]
    /// The tracks of them whose faders are set, and how instruments sounded.
    var leveled: Set<UUID> = [], bandSounds: [String: TrackSound] = [:]
    /// While a name is typed, the keys belong to it.
    var isNaming: Bool { renaming != nil || renamingSection != nil || renamingFolder != nil || askingChord != nil || isWritingLyrics || isWritingRemark }
    /// The tracks that will be recorded.
    @Published private(set) var armed: Set<UUID> = []
    /// Those whose input is heard. Never saved: it could howl.
    @Published private(set) var monitored: Set<UUID> = []
    @Published private(set) var inputChannels = 0
    @Published private(set) var isRecording = false
    @Published var pointsPerSecond = 40.0
    @Published var grid = SnapGrid(rawValue: UserDefaults.standard.string(forKey: "grid") ?? "") ?? .beat {
        didSet { UserDefaults.standard.set(grid.rawValue, forKey: "grid") }
    }
    @Published var metronome = UserDefaults.standard.bool(forKey: "metronome") {
        didSet {
            UserDefaults.standard.set(metronome, forKey: "metronome")
            applyMetronome()
        }
    }
    /// 0 to 1.
    @Published var metronomeVolume = UserDefaults.standard.object(forKey: "metronomeVolume") as? Double ?? 1 {
        didSet {
            UserDefaults.standard.set(metronomeVolume, forKey: "metronomeVolume")
            engine.setMetronomeVolume(metronomeVolume)
        }
    }
    /// Only where a group of beats begins, in bars that have groups.
    @Published var countsGroups = UserDefaults.standard.bool(forKey: "countsGroups") {
        didSet {
            UserDefaults.standard.set(countsGroups, forKey: "countsGroups")
            applyGroups()
        }
    }
    /// Counts one bar before a recording.
    @Published var countsIn = UserDefaults.standard.bool(forKey: "countIn") {
        didSet {
            UserDefaults.standard.set(countsIn, forKey: "countIn")
            applyMetronome()
        }
    }
    /// The ruler and the position show bars, or else minutes.
    @Published var showsBars = UserDefaults.standard.object(forKey: "bars") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsBars, forKey: "bars") }
    }
    @Published var showsTempo = false
    /// The automation is over the clips, for the setting chosen for a track.
    @Published var showsAutomation = false
    @Published private var automationTargets: [UUID: Automation.Target] = [:]
    /// The window scrolls to it.
    @Published var clipToShow: UUID?
    @Published var trackHeight = UserDefaults.standard.string(forKey: "trackHeight").flatMap(TrackHeight.init) ?? .normal {
        didSet { UserDefaults.standard.set(trackHeight.rawValue, forKey: "trackHeight") }
    }
    @Published var showsMixer = UserDefaults.standard.bool(forKey: "mixer") {
        didSet { UserDefaults.standard.set(showsMixer, forKey: "mixer") }
    }
    /// The clip in the piano roll, and the notes selected there. Either notes
    /// or clips are selected.
    @Published var editedClip: UUID?
    /// The sliders over the notes.
    @Published var showsShape = false
    /// The clip whose feel they begin with.
    var wantedFeel: UUID?
    @Published var isWritingLyrics = false
    @Published var isWritingRemark = false
    /// Whether the window with the lyrics shows words that can be cut.
    @Published var cutsWords = false
    @Published var showsSongSheet = false
    @Published var showsScore = false
    @Published var showsVideo = false
    var videoTask: Task<Void, Never>?
    /// Reads the sound of a film for this project.
    var filmTask: Task<Void, Never>?
    @Published var selectedNotes: Set<UUID> = [] { didSet {
        if !selectedNotes.isEmpty, !selection.isEmpty { selection = [] }
        // Or ⌫ would cut the words and not the notes.
        if !selectedNotes.isEmpty, chosenWords != nil { chosenWords = nil }
    } }
    @Published var errorMessage: String?
    /// The song that is being listened to for its tempo and key.
    @Published private(set) var listening: String?
    /// What was heard in it: first only shown, then the window asks whether to
    /// use it.
    @Published var heard: Heard?
    @Published var askingHeard: Heard?
    @Published var askingStretch: StretchQuestion?
    private var listeningTask: Task<Void, Never>?
    /// Whether the window asks how to export the song.
    @Published var exporting = false
    @Published var exportProgress: Double? { didSet { if oldValue == nil, exportProgress != nil { job = Job() } } }
    @Published var exportsFilm = false
    /// The tracks are listened to one after the other, from 0 to 1.
    @Published private(set) var balanceProgress: Double? { didSet { if oldValue == nil, balanceProgress != nil { job = Job() } } }
    @Published var askingBalance: BalanceQuestion?
    /// How far a voice has been listened to or corrected, from 0 to 1.
    @Published var tuning: (title: String, progress: Double)? { didSet { if oldValue == nil, tuning != nil { job = Job() } } }
    /// What the button beside the progress stops; the last one after its end.
    private(set) var job = Job()
    /// The engine has something else than the project now.
    private(set) var isMixing = false
    @Published var askingTuning: TuningQuestion?
    @Published var askingTiming: TimingQuestion?
    @Published var askingHarmony: HarmonyQuestion?
    @Published var showsVersions = false
    @Published var showsMakam = false
    @Published var showsTranspose = false
    @Published var askingNoise: NoiseQuestion?
    @Published var askingSilence: SilenceQuestion?
    @Published var askingRide: RideQuestion?
    @Published var askingBeat: BeatQuestion?
    @Published var askingOther: OtherQuestion?
    @Published var askingPlan: PlanQuestion?
    @Published var askingTone: ToneQuestion?
    private var afterAssistant: ProjectCommand?
    /// The song that was exported just now.
    @Published var exported: Exported?
    /// The effects of this Mac, and how many files are still to be looked into.
    @Published private(set) var plugins: [Plugin] = []
    @Published private(set) var pluginsLeft = 0
    /// The MIDI keyboards that are connected.
    @Published private(set) var keyboards: [String] = []
    /// The keys of the computer play notes.
    @Published var isTyping = false {
        didSet {
            guard isTyping != oldValue else { return }
            typing.isOn = isTyping
            if isTyping, armedInstruments.isEmpty, let track = trackToPlay { armOnly(track) }
        }
    }
    @Published var typingOctave = 3 { didSet { typing.octave = typingOctave } }
    private lazy var typing = TypingMonitor(session: self)
    /// What the keys play, those of the computer and those of MIDI keyboards.
    @Published var easyKeys = UserDefaults.standard.data(forKey: "easyKeys").flatMap { try? JSONDecoder().decode(EasyKeys.self, from: $0) } ?? EasyKeys() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(easyKeys), forKey: "easyKeys") }
    }
    @Published var keyArpeggio = UserDefaults.standard.data(forKey: "keyArpeggio").flatMap { try? JSONDecoder().decode(KeyArpeggio.self, from: $0) } ?? KeyArpeggio() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(keyArpeggio), forKey: "keyArpeggio") }
    }
    private var usedArpeggio = KeyArpeggio()
    /// What they go by at the moment.
    @Published private(set) var keySong = EasyKeys.Song()
    /// What the engine was told last; nil if every key plays its own note.
    private var usedKeys: (keys: EasyKeys, song: EasyKeys.Song)?
    let playback = Playback()
    let engine: AudioEngine
    private let stretcher = Stretcher()

    /// Faders and knobs write automation while the song plays.
    @Published var writesAutomation = false {
        didSet {
            if writesAutomation { showsAutomation = true } else { finishWriting() }
        }
    }
    /// What is being written now.
    var passes: [AutomationPlace: AutomationPass] = [:]

    private var history = History()
    /// The project as it is on disk.
    private var saved = Project()
    private let recovery: RecoveryStore
    private let recordings: URL
    /// The files recorded since the project was opened. When it is closed
    /// they are in its package or not wanted.
    private var recorded: [URL] = []
    private var takes: [Take] = []
    private var recordedTracks: Set<UUID> = []
    /// If the recording goes round and round.
    private var recordedLoop: Loop?
    /// The part that is recorded over, and on which tracks.
    private var recordedPart: (part: Loop, tracks: Set<UUID>)?
    /// The notes of the recording until now, for the recovery copy.
    private var running: RunningNotes?
    /// The files have moved while something was recorded.
    private var needsReload = false
    /// The sounds that were not there when it was saved the last time.
    private var missing: [String] = []
    /// Sounds that were missing when the project was saved, said once.
    private var toldMissing: Set<String> = []
    private var lastingCopies: [URL: (copy: URL, of: FileState)] = [:]
    /// What the recovery copy has.
    private var kept: Project?
    private var keptAt = 0.0
    /// The song that the mix is compared with.
    @Published var comparison: Comparison? {
        didSet {
            guard comparison?.file != oldValue?.file || comparison?.shift != oldValue?.shift || comparison?.gain != oldValue?.gain || comparison?.isHeard != oldValue?.isHeard else { return }
            if practiceSpeed != 1 { stretcher.prepare(played(project)) }
            if !isRecording { playStretched() }
        }
    }
    @Published var isMeasuring = false
    /// Whether only what is played inside the loop is recorded, once.
    @Published var recordsInside = false
    /// How many bars are heard before that.
    @Published var leadInBars = UserDefaults.standard.object(forKey: "leadIn") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(leadInBars, forKey: "leadIn") }
    }
    private var recoveryTask: Task<Void, Never>?
    /// What was played and not recorded.
    private var memory = PlayedMemory()
    /// The song that was made from a loop last, and that loop.
    var built: (song: Project, loop: Loop?)?
    /// What was captured last, for capturing it again after ⌘Z.
    private var captured: (memory: PlayedMemory, now: Double, clips: Set<UUID>)?
    private var timer: Timer?
    private var searches = 0

    private init() {
        let folder = URL.applicationSupportDirectory.appending(path: "Gumusay")
        engine = AudioEngine(settingsFolder: folder)
        recovery = RecoveryStore(folder: folder.appending(path: "Recovery"))
        recordings = folder.appending(path: "Recordings")
        templates = templateStore.all
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common) // also while a menu is open
        self.timer = timer
        applyMetronome()
        engine.setMetronomeVolume(metronomeVolume)
        plugins = engine.plugins
        stretcher.changed = { [weak self] failed in
            guard let self else { return }
            // Not into a recording; it follows when that ends.
            if !isRecording, !isMixing { playStretched() }
            if let failed { errorMessage = L("%@ dosyasının hızı ve perdesi değiştirilemedi.", failed) }
        }
    }

    /// Finds plug-ins that were installed, changed or removed.
    func scanPlugins(again: Bool = false) {
        guard pluginsLeft == 0, !isRecording, !isMixing else { return }
        engine.scanPlugins(again: again)
        watchPlugins()
    }

    private func watchPlugins() {
        let left = engine.pluginsLeft
        if left != pluginsLeft { pluginsLeft = left }
        guard left == 0 else { return }
        let now = engine.plugins
        guard now != plugins else { return }
        plugins = now
        let failed = engine.loadMissingEffects()
        if !failed.isEmpty { errorMessage = L("Şunlar yüklenemedi: %@", failed.joined(separator: ", ")) }
    }

    /// The app quits; the user has been asked before.
    func close() {
        timer?.invalidate()
        recoveryTask?.cancel()
        recovery.clear()
        engine.close()
        removeRecordings()
    }

    private func poll() {
        // The engine is busy with what is in the window of the mix.
        guard !isMixing else { return }
        let playing = engine.isPlaying
        if playback.isPlaying != playing { playback.isPlaying = playing }
        let position = engine.position
        if playback.position != position { playback.position = position }
        if !playing { finishWriting() }
        if training != nil { train(at: position, playing: playing) }
        if isRecording {
            if engine.isRecording {
                watchTakes()
            } else {
                finishRecording() // by itself, for example because the disk is full
            }
            // What comes a little late is still on its way through the device.
            if let recordedPart, position > recordedPart.part.end + 0.3 { stop() }
        } else if playing, !loops, project.end > 0, position > project.end + 1 { // a second for echoes to fade
            stop()
        }
        let inputs = armed.isEmpty ? [] : (0..<inputChannels).map(engine.inputLevel)
        searches += 1
        if searches % 90 == 0, !playing { findKeyboards() } // every 3 seconds
        if searches % 900 == 0, !playing { keepForeignSettings() }
        followSong(at: position)
        remember(at: position, playing: playing)
        for (knob, value) in engine.movedKnobs() where askingBand == nil { KnobDesk.shared.move(knob, to: value, in: self) }
        var levels: [UUID: Double] = [:]
        for track in project.strips {
            var level = engine.level(of: track.id)
            if isRecording, track.instrument != nil {
                playback.takes[track.id]?.add(level, at: position)
            } else if armed.contains(track.id) {
                let input = usedInput(of: track)
                let heard = inputs.dropFirst(input.channel).prefix(input.channels).max() ?? -100
                if isRecording { playback.takes[track.id]?.add(heard, at: position) }
                level = max(level, heard)
            }
            // A meter falls slowly, so that short peaks can be seen.
            levels[track.id] = max(level, (playback.levels[track.id] ?? -100) - 2, -100)
        }
        if playback.levels != levels { playback.levels = levels }
        if pluginsLeft > 0 { watchPlugins() }
    }

    // MARK: - Changes

    /// Counts the projects that were opened: what takes long can end when
    /// another one is there.
    private(set) var opened = 0

    /// What took long goes into the project when nothing is recorded, or it
    /// would be lost. Throws if the project is not open anymore, or if the user
    /// has stopped the `job`.
    func recordingEnds(in number: Int, job: Job? = nil) async throws {
        while isRecording || isMixing || askingBand != nil && number == opened {
            try job?.check()
            try await Task.sleep(for: .seconds(0.2))
        }
        try job?.check()
        if number != opened { throw CancellationError() }
    }

    /// Changes the project so that it can be undone. The steps of one
    /// `gesture`, up to `endGesture`, are undone together.
    func change(gesture: String? = nil, whileRecording: Bool = false, always: Bool = false, _ body: (inout Project) -> Void) {
        guard whileRecording || !isRecording, !isMixing else { return NSSound.beep() }
        // While a band is tried, all of its steps are taken back together.
        guard askingBand == nil || gesture == "band" || always else { return NSSound.beep() }
        var new = project
        body(&new)
        new.tidyFolders()
        guard new != project else { return }
        new.thawChanged(since: project)
        history.record(withStates(goingTo: new), gesture: gesture)
        show(new)
    }

    func endGesture() {
        finishWriting()
        history.endGesture()
    }

    /// Takes back what is not finished yet as if it had never been.
    func cancel(gesture: String) {
        if let old = history.cancel(gesture: gesture) { show(old) }
    }

    var canUndo: Bool { history.canUndo && !isRecording && !isMixing && askingBand == nil }
    var canRedo: Bool { history.canRedo && !isRecording && !isMixing && askingBand == nil }

    func undo() {
        finishWriting()
        guard canUndo, var old = history.undo(from: engine.withEffectStates(project)) else { return }
        (old.loop, old.details) = (project.loop, project.details)
        // The loop goes off when a song is made from it.
        if let built, built.song.loop == project.loop, isBuilt(project) { old.loop = built.loop }
        old.close(as: project)
        show(old)
    }

    func redo() {
        guard canRedo, var new = history.redo(from: engine.withEffectStates(project)) else { return }
        (new.loop, new.details) = (project.loop, project.details)
        if let built, isBuilt(new) { new.loop = built.song.loop }
        new.close(as: project)
        show(new)
    }

    /// Not heard, and no step to undo either: ⌘Z after an export takes back
    /// what was done to the music.
    func keep(_ details: SongDetails) {
        project.setDetails(details)
        scheduleRecovery()
    }

    /// Whether this is the song that was made from a loop, whatever its title is.
    private func isBuilt(_ project: Project) -> Bool {
        guard var song = built?.song else { return false }
        song.details = project.details
        return project.isSameSong(as: song)
    }

    /// How the window looks, and no step to undo.
    func toggleFolder(_ id: UUID) { project.update(folder: id) { $0.isClosed.toggle() } }

    /// When an effect goes, its settings have to come back with it.
    private func withStates(goingTo new: Project) -> Project {
        let kept = Set(new.effects.map(\.id))
        return project.effects.allSatisfy { kept.contains($0.id) } ? project : engine.withEffectStates(project)
    }

    private func show(_ new: Project) {
        let inputs = Dictionary(uniqueKeysWithValues: project.tracks.map { ($0.id, $0.input) })
        project = new
        selection.formIntersection(new.clips.map(\.id))
        if let id = editedClip {
            if let clip = new.clip(id) { selectedNotes.formIntersection(clip.notes.map(\.id)) } else { edit(nil) }
        }
        stretcher.prepare(played(new))
        playStretched()
        // Going back can freeze a track again that was to be recorded.
        armed.formIntersection(new.tracks.filter { $0.frozen == nil }.map(\.id))
        monitored.formIntersection(armed)
        for track in new.tracks where armed.contains(track.id) && inputs[track.id] != track.input { applyInput(of: track.id) }
        for file in new.usedSounds where waveforms[file.id] == nil { loadWaveform(of: file) }
        scheduleRecovery()
    }

    /// Gives the engine the project, with the clips whose files are made.
    private func playStretched() {
        let failed = engine.apply(stretcher.baked(played(project)))
        if !failed.isEmpty { errorMessage = L("Şunlar yüklenemedi: %@", failed.joined(separator: ", ")) }
        let now = stretcher.waiting
        if stretching != now { stretching = now }
    }

    /// Before the song is mixed: waits until all of it can be heard, at its
    /// own speed unless the one for practising is wanted, and until nothing is
    /// recorded. The user can stop that if it belongs to a `job`.
    func finishStretching(slowed: Bool = false, job: Job? = nil) async throws {
        repeat {
            while isRecording || isMixing {
                try job?.check()
                try await Task.sleep(for: .seconds(0.2))
            }
            if !slowed { setPracticeSpeed(1) }
            let made = await stretcher.finish { job?.isStopped ?? false }
            try job?.check()
            if !made { throw CocoaError(.fileReadUnknown) }
        } while isRecording || isMixing || !slowed && practiceSpeed != 1
        resuming?.cancel()
        resuming = nil
    }

    // MARK: - Practising

    /// The song as the engine plays it.
    private func played(_ project: Project, comparing: Bool = true) -> Project {
        let heard = recordedPart.map { project.open($0.part.start..<$0.part.end, on: $0.tracks) } ?? project
        let light = heard.withFrozen
        let all = comparing && recordedPart == nil ? comparison.map(light.compared) ?? light : light
        return all.slowed(to: practiceSpeed)
    }

    /// Plays the song slower or faster, as high as before. Recordings, the AI
    /// and exports go back to its own speed.
    func setPracticeSpeed(_ speed: Double) {
        if training != nil { training = nil }
        play(atSpeed: speed)
    }

    /// Plays the loop, first slowly and then faster and faster.
    func train(_ trainer: LoopTrainer) {
        guard !isRecording, var loop = project.loop else { return NSSound.beep() }
        if !loop.on {
            loop.on = true
            setLoop(loop)
        }
        if engine.isPlaying { stop() }
        (training, trainedAt) = (Training(trainer: trainer), -1)
        play(atSpeed: trainer.speed(after: 0))
        seek(loop.start)
        // The others are made meanwhile, so that nobody waits between the rounds.
        stretcher.prepare(played(project), then: trainer.speeds.map(project.slowed))
        resuming?.cancel()
        resuming = Task {
            _ = await stretcher.finish()
            if Task.isCancelled { return }
            resuming = nil
            if !engine.isPlaying { togglePlay() }
        }
    }

    private func train(at position: Double, playing: Bool) {
        guard let loop = project.loop, loop.on else { return training = nil }
        guard var now = training, playing, !isRecording else { return trainedAt = -1 }
        let turned = position < trainedAt - (loop.end - loop.start) / 2
        trainedAt = position
        guard turned else { return }
        now.played += 1
        training = now
        let speed = now.trainer.speed(after: now.played)
        guard speed != practiceSpeed else { return }
        play(atSpeed: speed)
        engine.position = loop.start
        trainedAt = -1
        stretcher.prepare(played(project), then: now.trainer.speeds.filter { $0 > speed }.map(project.slowed))
    }

    private func play(atSpeed speed: Double) {
        guard speed != practiceSpeed else { return }
        guard !isRecording, !isMixing else { return NSSound.beep() }
        let position = engine.position, plays = engine.isPlaying
        if plays { engine.stop() }
        practiceSpeed = speed
        engine.speed = speed
        stretcher.prepare(played(project))
        playStretched()
        engine.position = position
        let waited = resuming != nil
        resuming?.cancel()
        resuming = nil
        guard plays || waited else { return }
        // It goes on when all of it can be heard.
        resuming = Task {
            _ = await stretcher.finish()
            if Task.isCancelled { return }
            resuming = nil
            if !engine.isPlaying { engine.play() }
        }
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
        // One film at a time, with the sound that belongs to it.
        if let film = files.first(where: { VideoFile.fileExtensions.contains($0.pathExtension.lowercased()) }) {
            addVideo(film)
            let others = files.filter { !VideoFile.fileExtensions.contains($0.pathExtension.lowercased()) }
            return others.isEmpty ? () : add(others)
        }
        var failed: [String] = []
        let isFirst = project.clips.isEmpty, files = files.map(lasting)
        change { project in
            for file in files {
                let name = file.deletingPathExtension().lastPathComponent
                if ["mid", "midi"].contains(file.pathExtension.lowercased()) {
                    if let midi = try? MidiFile(data: Data(contentsOf: file)), !midi.parts.isEmpty {
                        project.add(midi, name: name, instrument: instrument)
                    } else {
                        failed.append(file.lastPathComponent)
                    }
                } else if ScoreFile.fileExtensions.contains(file.pathExtension.lowercased()) {
                    if let score = try? ScoreFile(file: file) { project.add(score, name: name, instrument: instrument) } else { failed.append(file.lastPathComponent) }
                } else if let length = engine.length(of: file) {
                    let audio = project.addFile(file.path, length: length)
                    project.addTrack(name: name, file: audio)
                } else {
                    failed.append(file.lastPathComponent)
                }
            }
        }
        if !failed.isEmpty {
            errorMessage = L("Şu dosyalar açılamadı: %@", failed.joined(separator: ", "))
        }
        // The first song of a project says how fast it is. Loops of a few
        // seconds say too little.
        if isFirst, project.tempo == Tempo(), let clip = project.clips.first(where: { !$0.hasNotes }), clip.length >= 10 { listen(to: clip.id, asking: false) }
    }

    // MARK: - Tempo and key of a song

    /// Listens to an audio clip. Then the window asks what to do with it, or
    /// only shows it if it was not asked for.
    func listen(to id: UUID, asking: Bool = true) {
        guard let clip = project.clip(id), let row = project.trackIndex(ofClip: id) else { return }
        let name = project.tracks[row].name
        listeningTask?.cancel()
        heard = nil
        listening = name
        listeningTask = Task {
            let song = await hear(clip)
            guard !Task.isCancelled else { return }
            listening = nil
            guard let song, song.tempo != nil || song.key != nil else {
                if asking { errorMessage = L("“%@” içinde tempo ve ton duyulmadı.", name) }
                return
            }
            let new = Heard(name: name, clip: id, song: song)
            if asking { askingHeard = new } else { heard = new }
        }
    }

    /// Listens to a clip as it sounds now. `grid` as in SongListener.
    func hear(_ clip: Project.Clip, grid: HeardTempo? = nil) async -> HeardSong? {
        guard let url = clip.file.flatMap(project.file)?.url else { return nil }
        // The signature stays as it is; the beats of the music are quarters.
        let quarters = project.tempo(at: clip.start).bar / project.tempo(at: clip.start).quarter, beats = quarters == quarters.rounded() ? Int(quarters) : 1
        let part = clip.heardPart, stretch = clip.stretch
        return await Task.detached(priority: .userInitiated) {
            try? HeardSong(file: url, from: part.lowerBound, length: part.upperBound - part.lowerBound, beats: beats, grid: grid).stretched(stretch)
        }.value
    }

    /// The song follows the project instead: its tempo, its bars and, if
    /// wanted, its key.
    func fit(_ heard: Heard, bpm: Double, semitones: Int, aligning: Bool, withChords: Bool) {
        self.heard = nil
        change { project in
            let speed = project.clip(heard.clip)?.speed ?? 1
            project.fit(heard.clip, bpm: bpm, bar: aligning ? heard.song.tempo?.firstBar : nil, semitones: Double(semitones))
            if withChords { project.setChords(heard.song, ofClip: heard.clip, atSpeed: speed, semitones: Double(semitones)) }
        }
    }

    /// The project takes over the tempo and the key, and the audio moves so
    /// that its bars are on the grid. With `bars` the grid follows those of a
    /// song without a steady tempo.
    func use(_ heard: Heard, bpm: Double, key: Key?, aligning: Bool, following bars: [Double]? = nil, withChords: Bool) {
        self.heard = nil
        change { project in
            let start = project.clip(heard.clip)?.start ?? 0
            var tempo = project.tempo(at: start)
            tempo.bpm = bpm
            project.setTempo(tempo, at: start)
            project.key = key
            if let bars {
                project.follow(bars, ofClip: heard.clip, bpm: bpm)
            } else if aligning, let bar = heard.song.tempo?.firstBar, let clip = project.clip(heard.clip) {
                project.alignAudio(barAt: clip.start + bar)
            }
            if withChords { project.setChords(heard.song.chords, ofClip: heard.clip) }
        }
    }

    func setKey(_ key: Key?) { change { $0.key = key } }
    func transpose(_ tracks: Set<UUID>, by semitones: Int) { change { $0.transpose(Array(tracks), by: semitones) } }

    func setIntonation(_ intonation: Intonation?, gesture: String? = nil) { change(gesture: gesture) { $0.intonation = intonation } }
    func moveAudio(beats: Int) { change { $0.moveAudio(beats: beats) } }

    /// The clip that is meant without another word: the selected one, or the
    /// longest.
    var clipToHear: UUID? {
        selectedAudioClip ?? project.clips.filter { !$0.hasNotes }.max { $0.length < $1.length }?.id
    }

    /// What plays a part of a MIDI file: the sound of macOS that it asks for.
    func instrument(for part: MidiFile.Part) -> Project.Effect {
        let wanted = part.isDrums ? ["GM:drums", "Gumusay:drums"] : ["GM:\(part.program ?? 0)", "Gumusay:electric-piano"]
        let plugin = wanted.lazy.compactMap { id in self.plugins.first { $0.identifier == id } }.first
        return Project.Effect(plugin: plugin?.identifier ?? wanted[1], name: plugin?.name ?? "")
    }

    func exportMidi() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.midi]
        panel.nameFieldStringValue = package?.name ?? L("Miks")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try project.midiFile.data.write(to: file, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            fail(L("%@ dışa aktarılamadı.", file.lastPathComponent), error)
        }
    }

    /// Puts stems below the track of the song, or at the end if it is gone.
    func addStems(_ stems: [(stem: Stem, file: URL)], of request: StemRequest) {
        change { project in
            let parts = stems.compactMap { stem, url in
                engine.length(of: url).map { (name: "\(stem.name) · \(request.name)", file: project.addFile(url.path, length: $0)) }
            }
            if project.tracks.contains(where: { $0.id == request.track }) {
                project.addStems(parts, of: request.file.id, below: request.track, folder: request.name)
            } else {
                for part in parts { project.addTrack(name: part.name, file: part.file) }
            }
        }
    }

    /// The song on a track: the file of its selected clip, or of its first.
    func stemRequest(for track: Project.Track) -> StemRequest? {
        guard let clip = track.clips.first(where: { selection.contains($0.id) }) ?? track.clips.first,
              let file = clip.file.flatMap(project.file) else { return nil }
        return StemRequest(track: track.id, name: track.name, file: file)
    }

    func noteRequest(for track: Project.Track) -> NoteRequest? {
        let used = Set(track.clips.compactMap(\.file))
        let files = project.files.filter { used.contains($0.id) }
        return files.isEmpty ? nil : NoteRequest(track: track.id, name: track.name, files: files)
    }

    func addNotes(_ notes: [UUID: [HeardNote]], of request: NoteRequest) {
        let pitches = notes.values.flatMap { $0 }.map(\.pitch).sorted()
        // Which of the built-in sounds fits: a bass below the C in the middle
        // of the bass clef.
        let wanted = pitches.isEmpty || pitches[pitches.count / 2] >= 48 ? "Gumusay:electric-piano" : "Gumusay:bass"
        let instrument = Project.Effect(plugin: wanted, name: plugins.first { $0.identifier == wanted }?.name ?? "")
        var track: UUID?
        change { track = $0.addTrack(name: "\(L("Notalar")) · \(request.name)", instrument: instrument, below: request.track, notes: notes) }
        guard let new = project.tracks.first(where: { $0.id == track }) else {
            errorMessage = L("“%@” içinde nota duyulmadı.", request.name)
            return
        }
        edit(new.clips.first?.id)
    }

    /// What can be asked about a new part; nil if there is nothing to hear.
    var partQuestion: PartQuestion? {
        let length = project.length
        guard length > 0 else { return nil }
        let loop = project.loop.flatMap { $0.on && $0.start < length ? $0.start..<$0.end : nil }
        return PartQuestion(loop: loop, song: 0..<length)
    }

    /// The loop, or else the clip, on the track of the clip that is to play
    /// something new there; nil if it has no sound of its own.
    func rewriteQuestion(for id: UUID?) -> PartQuestion? {
        guard let clip = id.flatMap(project.clip), !clip.hasNotes, let row = project.trackIndex(ofClip: clip.id) else { return nil }
        let loop = project.loop.flatMap { $0.on ? $0.start..<$0.end : nil }
        let track = project.tracks[row]
        return PartQuestion(loop: loop ?? clip.start..<clip.end, song: 0..<project.length, rewriting: (track.id, track.name))
    }

    /// The clip that the menu works on.
    /// A clip in which a melody can be: anything but drums.
    var selectedMelody: UUID? {
        project.tracks.lazy.filter { $0.instrument?.isDrums != true }.flatMap(\.clips).first { self.selection.contains($0.id) }?.id
    }

    var selectedAudioClip: UUID? { project.clips.first { selection.contains($0.id) && !$0.hasNotes }?.id }

    func rewrite(_ request: PartRequest, on track: UUID, with url: URL) {
        guard let length = engine.length(of: url) else { return }
        var clip: UUID?
        change { project in clip = project.rewrite(request, on: track, with: project.addFile(url.path, length: length)) }
        if let clip { selection = [clip] }
    }

    /// Mixes the project as it would be with a change that is only for this.
    func mix(to file: URL) throws { try mix(played(project, comparing: false), to: file) }

    /// Throws `CancellationError` if the user stops it.
    func mix(_ other: Project, to file: URL) throws {
        guard !isMixing else { throw CancellationError() }
        isMixing = true
        defer {
            isMixing = false
            if needsReload { reload() } // the project was moved meanwhile
        }
        engine.apply(stretcher.baked(other))
        defer { engine.apply(stretcher.baked(played(project))) }
        // Not one that was stopped because another project was opened.
        let job = runningJob.flatMap { $0.isStopped ? nil : $0 } ?? Job(), panel = MixPanel()
        defer { panel.close() }
        try engine.exportWAV(to: file) { !job.isStopped && panel.goesOn($0) }
    }

    /// A copy of a file that may be gone tomorrow. It goes into the project when
    /// that is saved.
    func lasting(_ file: URL) -> URL {
        guard isFleeting(file) else { return file }
        // The next recording on an empty card can have the name of the last one.
        let state = FileState(file)
        if let known = lastingCopies[file], known.of == state, FileManager.default.fileExists(atPath: known.copy.path) { return known.copy }
        return keep(copy(file, into: recordings), of: file, state)
    }

    /// The same for a big one, without waiting for it.
    func lasting(film file: URL) async -> URL {
        guard isFleeting(file) else { return file }
        let recordings = recordings, state = FileState(file)
        return keep(await Task.detached { copy(file, into: recordings) }.value, of: file, state)
    }

    private func keep(_ copy: URL?, of file: URL, _ state: FileState) -> URL {
        guard let copy else { return file }
        recorded.append(copy.deletingLastPathComponent())
        lastingCopies[file] = (copy, state)
        return copy
    }

    func addParts(_ files: [URL], name: String, start: Double) {
        var clip: UUID?
        change { project in
            clip = project.addParts(files.compactMap { url in engine.length(of: url).map { project.addFile(url.path, length: $0) } }, name: name, start: start)
        }
        if files.count > 1, let clip { selection = [clip] } // so that the keys choose among them
    }

    /// Adds what the AI wrote from words, and listens to it if the project has
    /// no tempo of its own yet.
    func addSongs(_ files: [URL]) {
        let isFirst = project.clips.isEmpty && project.tempo == Tempo()
        addParts(files, name: L("Yeni şarkı"), start: 0)
        if isFirst, let clip = project.clips.first { listen(to: clip.id, asking: false) }
    }

    func addTrack() { change { $0.tracks.append(Project.Track(name: newTrackName)) } }

    private var newTrackName: String {
        let names = Set(project.tracks.map(\.name))
        return (1...).lazy.map { L("Kanal %ld", $0) }.first { !names.contains($0) }!
    }

    func remove(track id: UUID) {
        change {
            $0.tracks.removeAll { $0.id == id }
            $0.removeBus(id)
        }
    }
    func link(_ knob: Knob?, to target: KnobLink.Target) { change { $0.link(knob, to: target) } }

    func setColor(_ color: TrackColor?, of id: UUID) { change { $0.update(track: id) { $0.color = color } } }

    /// A copy below it, with the settings that its plug-ins have now.
    func duplicate(track id: UUID, withClips: Bool = true) {
        guard let track = engine.withEffectStates(project).tracks.first(where: { $0.id == id }) else { return NSSound.beep() }
        change { $0.duplicate(track, withClips: withClips) }
    }

    func move(track id: UUID, by places: Int) { change { $0.moveTrack(id, by: places) } }

    func rename(track id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { change { $0.update(track: id) { $0.name = name } } }
    }

    func setVolume(_ db: Double, of id: UUID) {
        let written = write(.volume, Automation.value(ofLevel: db), on: id)
        change(gesture: written ? Self.writing : "volume \(id)", whileRecording: true) { $0.update(track: id) { $0.volume = db } }
    }

    func setPan(_ pan: Double, of id: UUID) {
        let pan = abs(pan) < 0.05 ? 0 : pan // the centre is easy to hit
        let written = write(.pan, Automation.value(ofPan: pan), on: id)
        change(gesture: written ? Self.writing : "pan \(id)", whileRecording: true) { $0.update(track: id) { $0.pan = pan } }
    }

    func toggleMute(_ id: UUID) { change(whileRecording: true) { $0.update(track: id) { $0.mute.toggle() } } }
    func toggleSolo(_ id: UUID) { change(whileRecording: true) { $0.update(track: id) { $0.solo.toggle() } } }

    // MARK: - Mixer

    func addBus() {
        let names = Set(project.buses.map(\.name))
        change { $0.addBus(name: (1...).lazy.map { "Bus \($0)" }.first { !names.contains($0) }!) }
    }

    func setSend(_ level: Double, from track: UUID, to bus: UUID) {
        change(gesture: "send \(track) \(bus)", whileRecording: true) { $0.setSend(from: track, to: bus, level) }
    }

    // MARK: - Automation

    func automationTarget(of track: Project.Track) -> Automation.Target {
        guard let target = automationTargets[track.id] else { return .volume }
        if case .effect(let id, _) = target, !track.chain.contains(where: { $0.id == id }) { return .volume }
        return target
    }

    func show(_ target: Automation.Target, of track: UUID) { if automationTargets[track] != target { automationTargets[track] = target } }

    func setAutomation(_ automation: Automation, of track: UUID) {
        change(whileRecording: true) { $0.update(track: track) { $0.set(automation) } }
    }

    // MARK: - Clips

    func moveSelection(by seconds: Double, tracks: Int) { change { $0.moveClips(selection, by: seconds, tracks: tracks) } }
    func trim(_ clip: UUID, _ edge: TimelineMath.TrimEdge, to time: Double) { change { $0.trimClip(clip, edge, to: time) } }
    func splitAtPlayhead() { change { $0.splitClips(selection, at: playback.position) } }
    func deleteSelection() {
        if chosenWords != nil { return cutChosenWords() }
        if selectedNotes.isEmpty { change { $0.removeClips(selection) } } else { changeNotes { notes in notes.filter { !selectedNotes.contains($0.id) } } }
    }
    func toggleMuteOfSelection() { change { $0.toggleMute(clips: selection) } }
    func fade(_ clip: UUID, _ edge: TimelineMath.TrimEdge, to time: Double) { change { $0.fadeClip(clip, edge, to: time) } }
    func changeGainOfSelection(by db: Double) { change { $0.setGain({ $0.gain + db }, clips: selection) } }
    func resetGainOfSelection() { change { $0.setGain({ _ in 0 }, clips: selection) } }

    /// Brings the loudest moment of every selected clip to -1 dB.
    func normalizeSelection() {
        change {
            $0.setGain({ [waveforms] clip in
                guard let peak = clip.file.flatMap({ waveforms[$0] })?.peak(from: clip.heardPart.lowerBound, to: clip.heardPart.upperBound), peak > 0 else { return clip.gain }
                return -1 - 20 * log10(Double(peak))
            }, clips: selection)
        }
    }

    /// The clips that the window asks about, and what it begins with.
    struct StretchQuestion: Identifiable {
        let id = UUID()
        let clips: Set<UUID>
        let first: Project.Clip
    }

    /// The selected audio clips, or this one if it is not among them.
    func stretchQuestion(for id: UUID? = nil) -> StretchQuestion? {
        let ids = id.map { selection.contains($0) ? selection : [$0] } ?? selection
        let clips = project.clips.filter { ids.contains($0.id) && !$0.hasNotes }
        guard let first = id.flatMap({ id in clips.first { $0.id == id } }) ?? clips.first else { return nil }
        return StretchQuestion(clips: Set(clips.map(\.id)), first: first)
    }

    func stretch(_ clips: Set<UUID>, speed: Double, pitch: Double, following own: Double?) {
        change { $0.stretchClips(clips, speed: speed, pitch: pitch, following: own) }
    }

    func stretch(_ clip: UUID, toEnd time: Double) { change { $0.stretchClip(clip, toEnd: time) } }

    func selectAll() {
        selectedNotes = []
        selection = Set(project.clips.map(\.id))
    }

    func duplicateSelection() {
        if !selectedNotes.isEmpty {
            var copies: Set<UUID> = []
            changeNotes { notes in
                let (all, new) = NoteEditing.duplicated(notes, selectedNotes, step: editedClip.flatMap(project.clip).map { noteStep(in: $0, at: notes.filter { selectedNotes.contains($0.id) }.map(\.start).min() ?? 0) } ?? 1)
                copies = new
                return all
            }
            selectedNotes = copies
            return
        }
        var copies: Set<UUID> = []
        change { copies = $0.duplicateClips(selection) }
        selection = copies
    }

    /// Where a dragged edge snaps to: the edges of the other clips, the
    /// playhead, the beginning and the grid. Nowhere while ⌘ is held.
    func snapTargets(without ids: Set<UUID>) -> [Double] {
        if Self.isFree { return [] }
        return [0, playback.position] + project.clips.filter { !ids.contains($0.id) }.flatMap { [$0.start, $0.end] }
    }

    private static var isFree: Bool { NSApp.currentEvent?.modifierFlags.contains(.command) ?? false }

    /// The line of the grid that is nearest to a time; nil if a drag does not
    /// snap to it now.
    var gridLine: ((Double) -> Double)? {
        guard !Self.isFree, grid != .off else { return nil }
        let map = project.tempoMap, grid = grid, scale = pointsPerSecond
        return { map.line(near: $0) { grid.step($0, pointsPerSecond: scale) ?? $0.bar } }
    }

    // MARK: - Notes

    var instruments: [Plugin] { plugins.filter(\.isInstrument) }

    func addInstrumentTrack(_ plugin: Plugin) {
        let instrument = Project.Effect(plugin: plugin.identifier, name: plugin.name)
        let names = Set(project.tracks.map(\.name))
        let name = (1...).lazy.map { $0 == 1 ? plugin.name : "\(plugin.name) \($0)" }.first { !names.contains($0) }!
        var track: UUID?
        change { track = $0.addTrack(name: name, instrument: instrument) }
        if let track { armOnly(track) } // to play it right away
        if !plugin.isBuiltIn { engine.showEffect(instrument.id) }
    }

    /// Whether a rhythm can go on a new track: where the first bar is, or in a
    /// project without clips, which then takes its signature.
    func fits(_ rhythm: Rhythm) -> Bool { project.clips.isEmpty || rhythm.fits(project.tempo(at: rhythmStart)) }

    /// The loop, or the beginning.
    private var rhythmStart: Double { project.loop.flatMap { $0.on ? project.tempoMap.barStart(at: $0.start + 0.001) : nil } ?? 0 }

    /// A new drum track that plays a rhythm: in the loop, for the whole song,
    /// or eight bars in an empty project.
    func addRhythm(_ rhythm: Rhythm) {
        let plugin = instruments.first { $0.identifier == rhythm.kit.plugin }
        guard let plugin, !isRecording else { return }
        let names = Set(project.tracks.map(\.name))
        let name = (1...).lazy.map { $0 == 1 ? plugin.name : "\(plugin.name) \($0)" }.first { !names.contains($0) }!
        var clip: UUID?
        change { project in
            if project.clips.isEmpty, project.tempoChanges.isEmpty, !rhythm.fits(project.tempo) {
                project.setTempo(Tempo(bpm: project.tempo.bpm, beats: rhythm.beats, unit: rhythm.unit), at: 0)
            }
            let map = project.tempoMap, start = rhythmStart
            let end = project.loop.flatMap { $0.on ? map.barEnd(at: $0.end) : nil } ?? (project.clips.isEmpty ? map.start(ofBar: 8) : map.barEnd(at: project.length))
            let track = project.addTrack(name: name, instrument: Project.Effect(plugin: plugin.identifier, name: plugin.name))
            clip = project.addClip(on: track, start: start, length: end - start)
            if let clip { project.fill(clip, with: rhythm) }
        }
        edit(clip)
    }

    /// The notes of a rhythm take the place of those in a clip.
    func fill(_ clip: UUID, with rhythm: Rhythm) { change { $0.fill(clip, with: rhythm) } }

    /// The drums play a fill at the end of the bar at the playhead, or of the
    /// last one of the clip.
    func add(_ fill: DrumFill, to clip: UUID) {
        guard let bar = project.barForFill(in: clip, near: playback.position) else { return NSSound.beep() }
        var isDone = false
        change { isDone = $0.add(fill, to: clip, bar: bar) }
        if !isDone { NSSound.beep() }
    }

    /// The one clip that is selected or open, if drums play it.
    var drumsInHand: (clip: UUID, instrument: Project.Effect)? {
        guard let id = editedClip ?? (selection.count == 1 ? selection.first : nil),
              let track = project.tracks.first(where: { $0.clips.contains { $0.id == id && $0.hasNotes } }),
              let instrument = track.instrument, instrument.isDrums else { return nil }
        return (id, instrument)
    }

    /// A new track whose instrument plays the sound of a clip.
    func makeInstrument(from id: UUID) {
        guard let clip = project.clip(id), let file = clip.file.flatMap(project.file) else { return }
        let part = clip.heardPart
        let pitch = engine.pitch(of: file.url, from: part.lowerBound, length: part.upperBound - part.lowerBound)
        let name = "\(file.url.deletingPathExtension().lastPathComponent) · \(L("Örnekleyici"))"
        var track: UUID?
        change { track = $0.addSampler(from: id, name: name, instrument: L("Örnekleyici"), pitch: pitch) }
        guard let track, let instrument = project.tracks.first(where: { $0.id == track })?.instrument else { return }
        armOnly(track) // to play it right away
        showEffect(instrument.id)
    }

    /// A new track with a key for every hit in a clip, and notes that play the
    /// same as the clip.
    func makePads(from id: UUID) {
        guard let clip = project.clip(id), let file = clip.file.flatMap(project.file) else { return }
        let part = clip.heardPart
        let hits = engine.hits(in: file.url, from: part.lowerBound, length: part.upperBound - part.lowerBound)
        guard hits.count > 1 else {
            errorMessage = L("“%@” içinde birbirinden ayrı vuruşlar duyulmadı. Bütün klibi tek bir enstrüman yapabilirsiniz.", file.url.deletingPathExtension().lastPathComponent)
            return
        }
        let name = "\(file.url.deletingPathExtension().lastPathComponent) · \(L("Vuruşlar"))"
        var track: UUID?
        change { track = $0.addPads(from: id, name: name, instrument: L("Örnekleyici"), hits: hits) }
        guard let new = project.tracks.first(where: { $0.id == track }) else { return }
        armOnly(new.id)
        edit(new.clips.first?.id)
    }

    // MARK: Beatbox

    struct BeatQuestion: Identifiable {
        let clip: UUID
        let name: String
        let file: URL
        /// Where the heard part begins in the file, and how long it is.
        let start, length: Double
        let peaks: [Float]
        var beat: HeardBeat
        /// nil leaves the hits where they were made.
        var step: BeatGrid.Step?
        var id: UUID { clip }
    }

    /// Finds the hits of a beatbox and asks which drums they are.
    func askBeat(for id: UUID, asking: Bool = true) {
        guard !isWorking, !isRecording, let clip = project.clip(id), let file = clip.file.flatMap(project.file), let row = project.trackIndex(ofClip: id) else { return NSSound.beep() }
        let name = project.tracks[row].name, part = clip.heardPart, length = part.upperBound - part.lowerBound
        guard length <= LoadedSound.longest else {
            errorMessage = L("Bu en çok 10 dakikalık kayıtta yapılabilir. Klipleri önce bölün veya daha azını seçin.")
            return
        }
        tuning = (L("“%@” dinleniyor…", name), 0)
        Task { [opened = opened] in
            let report = tuningReport
            let heard = try? await Task.detached(priority: .userInitiated) {
                let sound = try LoadedSound(file.url, from: part.lowerBound, length: length)
                return (peaks: sound.peaks(520), beat: try sound.beat { try report($0) })
            }.value
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            guard let heard else {
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            guard !heard.beat.hits.isEmpty else {
                errorMessage = L("“%@” içinde vuruş duyulmadı.", name)
                return
            }
            let question = BeatQuestion(clip: id, name: name, file: file.url, start: part.lowerBound, length: length, peaks: heard.peaks,
                                        beat: heard.beat, step: project.isInTime(heard.beat, in: id) ? .sixteenth : nil)
            if asking { askingBeat = question } else { addBeat(question) }
        }
    }

    /// Puts the hits as notes on a drum track of their own and opens them.
    func addBeat(_ question: BeatQuestion) {
        let drums = Project.Effect(plugin: "Gumusay:drums", name: plugins.first { $0.identifier == "Gumusay:drums" }?.name ?? "")
        var track: UUID?
        change { track = $0.addBeat(question.beat, from: question.clip, name: "\(question.name) · \(L("Davul"))", instrument: drums, grid: question.step?.length) }
        guard let new = project.tracks.first(where: { $0.id == track }) else { return }
        armOnly(new.id)
        edit(new.clips.first?.id)
    }

    func setInstrument(_ plugin: Plugin, of id: UUID) {
        let instrument = Project.Effect(plugin: plugin.identifier, name: plugin.name)
        change { project in
            // A name that was not chosen by the user goes with the instrument.
            project.update(track: id) { if $0.name == $0.instrument?.name { $0.name = plugin.name } }
            project.setInstrument(instrument, of: id)
        }
        if !plugin.isBuiltIn { engine.showEffect(instrument.id) }
    }

    /// Makes an empty clip of up to four bars and opens it.
    func addNotesClip(on track: UUID, at time: Double) {
        let map = project.tempoMap, bar = map.bar(at: time)
        guard let place = project.freePlace(on: track, at: time, length: map.start(ofBar: bar + 4) - map.start(ofBar: bar)) else { return }
        var clip: UUID?
        change { clip = $0.addClip(on: track, start: place.start, length: place.length) }
        edit(clip)
    }

    /// Closes the sliders over the notes first, and then the notes.
    func escape() {
        if showsShape { showsShape = false } else { edit(nil) }
    }

    /// Opens a clip in the piano roll, or closes it.
    func edit(_ clip: UUID?) {
        selectedNotes = []
        editedClip = clip
        if clip != nil { chosenTrack = nil }
    }

    /// Changes the notes of the clip in the piano roll.
    func changeNotes(gesture: String? = nil, _ body: ([Note]) -> [Note]) {
        guard let id = editedClip, let clip = project.clip(id) else { return }
        let notes = body(clip.notes)
        change(gesture: gesture) {
            $0.setNotes(notes, of: id)
            $0.extend(clip: id)
        }
    }

    /// Changes the pedals and wheels of the clip in the piano roll.
    func changeControls(_ controls: [Control]) {
        guard let id = editedClip else { return }
        change { $0.setControls(controls, of: id) }
    }

    /// The grid for notes, in quarter notes; nil without one.
    func noteStep(_ tempo: Tempo) -> Double? {
        // Not coarser when the arrangement is small on the screen.
        grid.step(tempo, pointsPerSecond: 10_000).map { $0 / tempo.quarter }
    }

    /// The same at a time in a clip, where a beat stands in for no grid.
    private func noteStep(in clip: Project.Clip, at time: Double) -> Double {
        let tempo = project.tempoMap.part(atQuarter: project.origin(of: clip) + time).tempo
        return noteStep(tempo) ?? tempo.beat / tempo.quarter
    }

    func quantizeNotes() {
        guard let clip = editedClip.flatMap(project.clip) else { return }
        let map = project.tempoMap, origin = project.origin(of: clip)
        changeNotes {
            NoteEditing.quantized($0, selectedNotes) {
                map.line(nearQuarter: origin + $0, step: noteStep(map.part(atQuarter: origin + $0).tempo) ?? 0.25) - origin
            }
        }
    }

    /// The selected chords, one note after the other in the steps of the grid.
    func arpeggiate(_ arpeggio: Arpeggio) {
        guard let clip = editedClip.flatMap(project.clip) else { return }
        let step = noteStep(in: clip, at: clip.notes.filter { selectedNotes.contains($0.id) }.map(\.start).min() ?? 0)
        var new: Set<UUID> = []
        changeNotes { notes in
            let result = arpeggio.applied(to: notes, selectedNotes, step: step)
            new = result.new
            return result.notes
        }
        selectedNotes = new
    }

    func transposeNotes(by semitones: Int) {
        changeNotes { NoteEditing.moved($0, selectedNotes, by: 0, semitones: semitones, first: -.infinity) }
    }

    // MARK: - Takes

    var selectionHasTakes: Bool { project.clips.contains { selection.contains($0.id) && !$0.takes.isEmpty } }

    func chooseTake(_ index: Int) { change { $0.chooseTake(index, clips: selection) } }
    func stepTake(_ step: Int) { change { $0.stepTake(step, clips: selection) } }
    func keepTakesOfSelection() { change { $0.keepTakes(clips: selection) } }

    // MARK: - Clipboard

    private static let clipsType = NSPasteboard.PasteboardType("net.sunnetci.gumusay.clips")
    private static let notesType = NSPasteboard.PasteboardType("net.sunnetci.gumusay.notes")

    /// The selected notes, or else the selected clips.
    func copySelection() {
        followPackage()
        let data: Data?, type: NSPasteboard.PasteboardType
        if let clip = editedClip.flatMap(project.clip), !selectedNotes.isEmpty {
            (data, type) = (try? JSONEncoder().encode(clip.notes.filter { selectedNotes.contains($0.id) }), Self.notesType)
        } else if let copy = engine.withEffectStates(project).copy(of: selection)?.withFiles({ package?.stored($0)?.path ?? $0.path }) {
            (data, type) = (try? JSONEncoder().encode(copy), Self.clipsType)
        } else {
            return NSSound.beep()
        }
        guard let data else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: type)
    }

    func cutSelection() {
        guard !isRecording, !selection.isEmpty || !selectedNotes.isEmpty else { return NSSound.beep() }
        copySelection()
        deleteSelection()
    }

    private var copiedClips: ClipCopy? {
        NSPasteboard.general.data(forType: Self.clipsType).flatMap { try? JSONDecoder().decode(ClipCopy.self, from: $0) }
    }

    /// Clips go to the playhead, on the tracks of the selected clips or where
    /// they come from; notes to the playhead in the clip that is open. The
    /// playhead goes on to their end, so that the next ones follow.
    func paste() {
        let board = NSPasteboard.general
        if let data = board.data(forType: Self.notesType), let copied = try? JSONDecoder().decode([Note].self, from: data) {
            guard let clip = editedClip.flatMap(project.clip) else { return NSSound.beep() }
            let inside = playback.position >= clip.start - 0.001 && playback.position < clip.end
            let time = project.tempoMap.quarters(at: inside ? playback.position : clip.start) - project.origin(of: clip)
            var new: Set<UUID> = []
            changeNotes { notes in
                let result = NoteEditing.pasted(notes, copied, at: time)
                new = result.new
                return result.notes
            }
            selectedNotes = new
        } else if let copy = copiedClips {
            let track = project.tracks.first { $0.clips.contains { selection.contains($0.id) } }?.id
            var new: Set<UUID> = []
            change { new = $0.paste(copy, at: playback.position, onto: track) }
            guard !new.isEmpty else { return }
            selection = new
            if !playback.isPlaying, let end = project.clips.filter({ new.contains($0.id) }).map(\.end).max() { seek(end) }
        } else if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
            add(files) // copied in the Finder
        } else {
            NSSound.beep()
        }
    }

    // MARK: - Tempo and loop

    /// That at the playhead, which stays at its beat when the tempo changes in
    /// the song: otherwise it could end up in the next part of it.
    func setTempo(_ tempo: Tempo) {
        let old = project.tempoMap, place = playback.position
        change(gesture: "tempo \(old.part(at: place).bar)") { $0.setTempo(tempo, at: place) }
        if !old.isConstant, !playback.isPlaying, project.tempoMap != old { seek(project.tempoMap.seconds(at: old.quarters(at: place))) }
    }

    /// The bar that another tempo would begin at now; nil if one does already.
    var newTempoBar: Int? {
        let map = project.tempoMap, bar = map.bar(at: map.nearestBar(to: playback.position))
        return map.parts.contains { $0.bar == bar } ? nil : bar
    }

    /// The playhead goes there, where the new tempo can be set.
    func addTempoChange() {
        var start: Double?
        change { start = $0.addTempoChange(at: playback.position) }
        if let start { seek(start) }
    }

    func removeTempoChange(bar: Int) { change { $0.removeTempoChange(bar: bar) } }

    private func applyGroups() { engine.setBarGroups(project.barGroups, only: countsGroups) }
    func setGroups(_ groups: [Int]?, of tempo: Tempo) { change { $0.setGroups(groups, of: tempo) } }
    private func applyMetronome() { engine.setMetronome(metronome, countIn: countsIn ? 1 : 0) }

    private var loops: Bool { project.loop?.on ?? false }

    /// Not a step of undo, like the position of the playhead.
    func setLoop(_ loop: Loop?) {
        guard loop != project.loop else { return }
        guard !isRecording, !isMixing else { return NSSound.beep() }
        var new = project
        new.loop = loop
        show(new)
    }

    /// Without a loop there is nothing to be inside of.
    func toggleRecordingInside() {
        guard !isRecording else { return NSSound.beep() }
        recordsInside.toggle()
        if recordsInside, project.loop == nil { toggleLoop() }
    }

    /// Without a loop it makes one around the selected clips, or of the first
    /// four bars from the playhead on.
    func toggleLoop() {
        if var loop = project.loop {
            loop.on.toggle()
            return setLoop(loop)
        }
        let selected = project.clips.filter { selection.contains($0.id) }
        if let start = selected.map(\.start).min(), let end = selected.map(\.end).max(), end - start >= Loop.shortest {
            setLoop(Loop(start: start, end: end))
        } else {
            let map = project.tempoMap, bar = map.bar(at: playback.position)
            setLoop(Loop(start: map.start(ofBar: bar), end: map.start(ofBar: bar + 4)))
        }
    }

    /// Where an end of the loop goes: always to a line, if there is a grid.
    func loopLine(_ time: Double) -> Double {
        if let gridLine { return gridLine(time) }
        return max(0, TimelineMath.snap(time, to: snapTargets(without: []), pointsPerSecond: pointsPerSecond))
    }

    func snapped(_ time: Double) -> Double { TimelineMath.snap(time, to: [], line: gridLine, pointsPerSecond: pointsPerSecond) }
    func seekSnapping(to time: Double) { seek(snapped(time)) }

    // MARK: - Sections

    /// They are there only once the song has some, and so are the chords and
    /// the words.
    var rulerHeight: Double {
        Theme.rulerHeight + (project.sections.isEmpty ? 0 : Theme.sectionHeight) + (project.chords.isEmpty ? 0 : Theme.chordHeight)
            + (project.lyrics.isEmpty ? 0 : Theme.chordHeight) + (project.video == nil ? 0 : Theme.chordHeight)
    }
    var sectionAtPlayhead: UUID? { project.section(at: playback.position)?.id }

    func addSection() { change { $0.addSection(at: snapped(playback.position)) } }

    func rename(section id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { change { $0.rename(section: id, to: name) } }
    }

    func moveSection(_ id: UUID, to time: Double) { change { $0.moveSection(id, to: time) } }
    func moveSection(_ id: UUID, later: Bool) { change { $0.moveSection(id, later: later) } }
    func duplicateSection(_ id: UUID) { change { $0.duplicateSection(id) } }
    func cutSection(_ id: UUID) { change { $0.cutSection(id) } }
    func removeSection(_ id: UUID) { change { $0.removeSection(id) } }

    func loop(section id: UUID) {
        if let span = project.span(ofSection: id) { setLoop(Loop(start: span.lowerBound, end: span.upperBound)) }
    }

    /// To the beginning of the one before or after the playhead. Just after a
    /// beginning, back means to the one before that.
    func goToSection(later: Bool) {
        let starts = project.sections.map(\.start), position = playback.position
        if let start = later ? starts.first(where: { $0 > position + 0.01 }) : starts.last(where: { $0 < position - 0.5 }) { seek(start) }
    }

    // MARK: - Chords

    /// What is asked: another name for a chord, or that of a new one.
    struct ChordQuestion {
        let time: Double
        /// nil if it is new.
        var chord: Project.ChordMark?
    }

    /// Finds the chords of the selected notes, or else of the song: of its
    /// longest audio, or of all notes if it has only these.
    func findChords() {
        let notes = project.clips.filter(\.hasNotes).map(\.id), selected = selection.intersection(notes)
        guard selected.isEmpty, let id = clipToHear, let clip = project.clip(id), let row = project.trackIndex(ofClip: id) else {
            var found = false
            change { found = $0.findChords(ofNotes: selected.isEmpty ? Set(notes) : selected) }
            if !found { errorMessage = L("Notalarda akor bulunamadı.") }
            return
        }
        let name = project.tracks[row].name
        listeningTask?.cancel()
        (heard, listening) = (nil, name)
        listeningTask = Task { [opened = opened] in
            let song = await hear(clip, grid: project.grid(in: clip))
            guard (try? await recordingEnds(in: opened)) != nil, !Task.isCancelled else { return }
            listening = nil
            // Meanwhile it may be gone, or sound another way.
            guard let now = project.clip(id), now.stretch == clip.stretch, now.offset == clip.offset, now.length == clip.length else { return }
            if let song, !song.chords.isEmpty {
                change { $0.setChords(song.chords, ofClip: id) }
            } else {
                errorMessage = L("“%@” içinde akor duyulmadı.", name)
            }
        }
    }

    var chordAtPlayhead: Project.ChordMark? { project.chordMark(at: playback.position).flatMap { $0.chord == nil ? nil : $0 } }

    /// Asks for a new chord at the playhead.
    func askChord() { askingChord = ChordQuestion(time: snapped(playback.position)) }

    /// The answer to the question.
    func setChord(_ text: String, for question: ChordQuestion) {
        guard let chord = Chord(text) else {
            // Two windows cannot follow each other at once.
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                errorMessage = L("“%@” bilinen bir akor değil. Şöyle yazın: C, F#m, Bb7, Dm7, Gsus4.", text)
            }
            return
        }
        change { project in
            if let old = question.chord { project.setChord(chord, of: old.id) } else { project.setChord(chord, at: question.time) }
        }
    }

    func setChord(_ chord: Chord, of id: UUID) { change { $0.setChord(chord, of: id) } }
    func moveChord(_ id: UUID, to time: Double) { change { $0.moveChord(id, to: time) } }
    func removeChord(_ id: UUID) { change { $0.removeChord(id) } }
    func removeChords() { change { $0.removeChords() } }

    /// Lets an instrument play them on a new track.
    func addChordTrack(_ plugin: Plugin) {
        let instrument = Project.Effect(plugin: plugin.identifier, name: plugin.name)
        change { $0.addChordTrack(name: L("Akorlar"), instrument: instrument) }
        if !plugin.isBuiltIn { engine.showEffect(instrument.id) }
    }

    // MARK: - Words

    /// nil if there is nothing to hear.
    var lyricsQuestion: LyricsQuestion? {
        let tracks = project.tracks.filter { $0.clips.contains { !$0.hasNotes } }, vocals = project.vocalTracks
        guard !tracks.isEmpty else { return nil }
        return LyricsQuestion(tracks: tracks.map { ($0.id, $0.name) }, vocals: vocals, hasLyrics: !project.lyrics.isEmpty, source: vocals.isEmpty ? .song : .vocals)
    }

    func setLyrics(_ heard: HeardLyrics) {
        guard heard.lines.contains(where: { !$0.isEmpty }) else {
            errorMessage = L("Şarkı söyleyen bir ses duyulmadı.")
            return
        }
        change { $0.setLyrics(heard, in: 0..<max($0.length, heard.lines.last?.last?.end ?? 0) + 1) }
        LyricsWindow.show(session: self)
    }

    /// There is something to write on it.
    var hasSongSheet: Bool { !project.lyrics.isEmpty || !project.chords.isEmpty }
    var hasScore: Bool { !Score.tracks(of: project).isEmpty }

    func setLyrics(text: String) { change { $0.setLyrics(text: text) } }
    func moveLyrics(_ id: UUID, to time: Double) { change { $0.moveLyrics(id, to: time) } }
    func removeLyrics(_ id: UUID? = nil) { change { $0.removeLyrics(id) } }

    // MARK: Comments

    // One can also write them down while recording.
    func addRemark(_ text: String, at time: Double?) { change(whileRecording: true) { $0.addRemark(text, at: time) } }
    func write(_ text: String, in remark: UUID) { change(gesture: "remark \(remark)", whileRecording: true) { $0.update(remark: remark) { $0.text = text } } }
    func finish(remark: UUID, _ isDone: Bool) { change(whileRecording: true) { $0.update(remark: remark) { $0.isDone = isDone } } }
    func move(remark: UUID, to time: Double?) { change(whileRecording: true) { $0.move(remark: remark, to: time) } }
    func removeRemark(_ remark: UUID) { change(whileRecording: true) { $0.removeRemarks([remark]) } }

    /// After it was written: one with nothing in it goes.
    func endRemark(_ remark: UUID) {
        let isEmpty = project.remarks.first { $0.id == remark }?.text.allSatisfy(\.isWhitespace) ?? false
        if isEmpty { change(gesture: "remark \(remark)", whileRecording: true) { $0.removeRemarks([remark]) } }
        endGesture()
    }

    /// The window with them is closed, or another one has the keyboard.
    func endRemarks() {
        isWritingRemark = false
        for remark in project.remarks where remark.text.allSatisfy(\.isWhitespace) { endRemark(remark.id) }
        endGesture()
    }

    func exportLyrics(_ kind: LyricsFile) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: kind.rawValue) ?? .plainText]
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let file = panel.url else { return }
        do {
            try Data(kind.text(of: project, title: file.deletingPathExtension().lastPathComponent).utf8).write(to: file, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            fail(L("%@ dışa aktarılamadı.", file.lastPathComponent), error)
        }
    }

    /// Writes a video with the lyrics of the song and its sound.
    func writeVideo(to file: URL, shape: LyricVideo.Shape, look: LyricLook, withChords: Bool, withoutVoice: Bool, isLoud: Bool, showing: Bool = true) {
        guard !isRecording, !isWorking else { return NSSound.beep() }
        exportProgress = 0
        videoTask = Task {
            let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
            defer {
                try? FileManager.default.removeItem(at: folder)
                (exportProgress, videoTask) = (nil, nil)
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let mix = folder.appending(path: "mix.wav"), sound = folder.appending(path: "sound.wav")
                try await finishStretching(job: job)
                try self.mix(withoutVoice ? LyricVideo.withoutVoice(project) ?? project : project, to: mix)
                let video = LyricVideo(project, shape: shape, withChords: withChords)
                let writing = Task.detached(priority: .userInitiated) {
                    _ = try SoundFile.export(mix, to: sound, as: .wav, target: isLoud ? .streaming : nil)
                    try LyricMovie.write(LyricPicture(video, shape: shape, look: look), sound: sound, to: file) { done in
                        Task { @MainActor in if Session.shared.exportProgress != nil { Session.shared.exportProgress = done } }
                    }
                }
                try await withTaskCancellationHandler { try await writing.value } onCancel: { writing.cancel() }
                if showing { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            } catch is CancellationError {
            } catch {
                fail(L("%@ dışa aktarılamadı.", file.lastPathComponent), error)
            }
        }
    }

    // MARK: - View

    /// The distance of the marks of the ruler where the tempo is this one.
    func rulerStep(_ tempo: Tempo) -> Double {
        showsBars ? tempo.rulerStep(pointsPerSecond: pointsPerSecond) : Timecode.rulerStep(pointsPerSecond: pointsPerSecond)
    }

    /// Minutes go on whatever the tempo is.
    var rulerMap: TempoMap { showsBars ? project.tempoMap : TempoMap(Tempo()) }

    static let zoomRange = 4.0...300.0
    func zoom(to scale: Double) { pointsPerSecond = min(max(Self.zoomRange.lowerBound, scale), Self.zoomRange.upperBound) }

    // MARK: - Effects

    func addEffect(_ plugin: Plugin, to id: UUID) {
        guard !isRecording else { return NSSound.beep() }
        var effect = Project.Effect(plugin: plugin.identifier, name: plugin.name)
        if plugin.identifier == Plugin.ducker { effect.key = project.likelyKey(for: id) }
        var new = project
        new.update(track: id) { $0.effects.append(effect) }
        guard tryOut(new).isEmpty else { return errorMessage = L("%@ eklentisi açılamadı.", plugin.name) }
        change { $0 = engine.withEffectStates(new) }
        showEffect(effect.id)
    }

    /// Plug-ins are set in their own windows; the engine knows how.
    func keepEffectStates() { project = engine.withEffectStates(project) }

    /// Lets the engine load a project before it takes the place of the open
    /// one. If that does not work, the open one is back; returns what is missing.
    func tryOut(_ new: Project) -> [String] {
        let failed = engine.apply(stretcher.baked(played(new)))
        if !failed.isEmpty { engine.apply(stretcher.baked(played(project))) }
        return failed
    }

    func removeEffect(_ effect: UUID, of id: UUID) {
        change { $0.update(track: id) { $0.removeEffect(effect) } }
    }

    func toggleEffect(_ effect: UUID, of id: UUID) {
        change(whileRecording: true) {
            $0.update(track: id) { strip in
                if let index = strip.effects.firstIndex(where: { $0.id == effect }) { strip.effects[index].on.toggle() }
            }
        }
    }

    func setKey(_ track: UUID?, of effect: UUID) { change { $0.setKey(track, ofEffect: effect) } }

    func moveEffect(_ effect: UUID, by places: Int) { change { $0.moveEffect(effect, by: places) } }

    /// The engine does not have an effect while its track is frozen. Whether it
    /// has it now.
    private func thaw(for effect: UUID) -> Bool {
        guard let track = project.tracks.first(where: { $0.frozen != nil && $0.chain.contains { $0.id == effect } }) else { return true }
        if !isRecording { change { $0.thaw(track.id) } }
        return !isRecording
    }

    func showEffect(_ id: UUID) {
        guard let effect = project.effects.first(where: { $0.id == id }) else { return }
        guard thaw(for: id) else { return NSSound.beep() }
        if Plugin.isOwn(effect.plugin) { EffectWindows.show(effect, session: self) } else { engine.showEffect(id) }
    }

    /// One setting of an effect or an instrument that comes with the app, from
    /// 0 to 1.
    func set(_ setting: AudioEngine.Setting, to value: Double, of effect: UUID) {
        guard thaw(for: effect) else { return NSSound.beep() }
        let written = write(value, of: setting.id, in: effect)
        engine.set(setting, to: value, of: effect)
        if written {
            let state = engine.state(of: effect)
            change(gesture: Self.writing, whileRecording: true) { $0.setState(state, ofEffect: effect) }
        } else {
            keepState(of: effect, gesture: setting.id)
        }
    }

    /// Several at once, or all of them.
    func setState(_ state: String, of effect: UUID, gesture: String? = nil) {
        guard thaw(for: effect) else { return NSSound.beep() }
        engine.setState(state, of: effect)
        keepState(of: effect, gesture: gesture)
    }

    private func keepState(of effect: UUID, gesture: String?) {
        let state = engine.state(of: effect)
        change(gesture: gesture.map { "effect \(effect) \($0)" }, whileRecording: true) { $0.setState(state, ofEffect: effect) }
    }

    // MARK: - Playback

    func togglePlay() {
        guard !isMixing else { return }
        if let waiting = resuming { // it was about to go on
            waiting.cancel()
            return resuming = nil
        }
        if engine.isPlaying {
            stop()
        } else if engine.device(.output) == nil {
            errorMessage = L("Ses çıkışı bulunamadı. Bir hoparlör veya kulaklık bağlayın ya da Gümüşay > Ayarlar'da bir çıkış seçin.")
        } else {
            // An empty song plays too: its metronome is heard.
            if project.end > 0, engine.position >= project.end, !loops { engine.position = 0 }
            engine.play()
        }
    }

    func stop() {
        engine.stop()
        if isRecording { finishRecording() }
    }

    func seek(_ position: Double) {
        if !isRecording { engine.position = max(0, position) }
    }

    // MARK: - Recording

    /// What a track records from the input that is open.
    func usedInput(of track: Project.Track) -> Project.Input {
        guard let input = track.input, input.channel + input.channels <= inputChannels else { return Project.Input() }
        return input
    }

    func toggleArmed(_ id: UUID) {
        guard !isRecording else { return NSSound.beep() }
        if !armed.contains(id), project.tracks.contains(where: { $0.id == id && $0.frozen != nil }) { change { $0.thaw(id) } }
        if armed.remove(id) != nil {
            monitored.remove(id)
            applyInput(of: id)
            // The sign of macOS for an open microphone goes away with it.
            if inputChannels > 0, !needsInput, !engine.isPlaying { closeInput() }
        } else if project.tracks.contains(where: { $0.id == id && $0.instrument != nil }) {
            findKeyboards()
            arm(id)
        } else {
            Task { if await openInput() { arm(id) } }
        }
    }

    private func arm(_ id: UUID) {
        armed.insert(id)
        applyInput(of: id)
    }

    private var armedInstruments: [UUID] { project.tracks.filter { $0.instrument != nil && armed.contains($0.id) }.map(\.id) }
    /// Whether a track is armed that needs the input.
    private var recordsSound: Bool { project.tracks.contains { $0.instrument == nil && armed.contains($0.id) } }
    private var needsInput: Bool { recordsSound || engine.listensToInput }

    /// The keyboards play this track and no other one.
    func armOnly(_ id: UUID) {
        guard !isRecording else { return }
        for other in armedInstruments where other != id { toggleArmed(other) }
        if !armed.contains(id) { toggleArmed(id) }
    }

    /// Which instrument the keys play if none is chosen: the one in the piano
    /// roll or of the selected clip, or else the first.
    private var trackToPlay: UUID? {
        let clips = editedClip.map { [$0] } ?? selection
        let tracks = project.tracks.filter { $0.instrument != nil }
        let chosen = trackInHand
        return (tracks.first { $0.id == chosen } ?? tracks.first { $0.clips.contains { clips.contains($0.id) } } ?? tracks.first)?.id
    }

    /// Which one plays a scale: the same, unless that one is a drum kit.
    var melodicTrack: UUID? {
        let tracks = project.tracks.filter { $0.instrument.map { !$0.isDrums } ?? false }
        return (tracks.first { $0.id == trackToPlay } ?? tracks.first)?.id
    }

    func moveTypingOctave(by octaves: Int) {
        typingOctave = min(max(TypingKeyboard.octaves.lowerBound, typingOctave + octaves), TypingKeyboard.octaves.upperBound)
    }

    /// The names of the tracks that the keyboards play.
    var played: [String] { project.tracks.filter { $0.instrument != nil && armed.contains($0.id) }.map(\.name) }

    /// Whether the keys play what fits the song. A drum kit has a drum on each
    /// of them.
    var playsEasily: Bool {
        easyKeys.isOn && !project.tracks.contains { armed.contains($0.id) && $0.instrument?.isDrums == true }
    }

    /// Whether the keys do anything else than usual.
    var changesKeys: Bool { playsEasily || keyArpeggio.pattern != .none }

    /// Tells the engine what the keys play, if that has changed.
    private func followSong(at position: Double) {
        let arpeggio = armedInstruments.isEmpty ? KeyArpeggio() : keyArpeggio
        if arpeggio != usedArpeggio {
            usedArpeggio = arpeggio
            engine.setArpeggio(arpeggio)
        }
        guard playsEasily else {
            if usedKeys != nil { engine.setKeyMap(nil) }
            usedKeys = nil
            return
        }
        // Who plays along presses the keys of a new chord a little early.
        let chord = easyKeys.notes == .chord ? project.chordMark(at: position + 0.1)?.chord : nil
        let song = EasyKeys.Song(key: project.key, intonation: project.intonation, chord: chord)
        if let usedKeys, usedKeys == (easyKeys, song) { return }
        usedKeys = (easyKeys, song)
        if keySong != song { keySong = song }
        engine.setKeyMap(easyKeys.map(in: song))
    }

    private func findKeyboards() {
        let now = engine.findKeyboards()
        if now != keyboards { keyboards = now }
    }

    func toggleMonitored(_ id: UUID) {
        guard !isRecording else { return NSSound.beep() }
        if monitored.remove(id) == nil { monitored.insert(id) }
        applyInput(of: id)
    }

    func setInput(_ input: Project.Input, of id: UUID) {
        change { $0.update(track: id) { $0.input = input } }
    }

    private func applyInput(of id: UUID) {
        guard let track = project.tracks.first(where: { $0.id == id }) else { return }
        if track.instrument != nil { return engine.setKeys(armed.contains(id), of: id) }
        engine.setInput(armed.contains(id) ? usedInput(of: track) : nil, of: id, monitor: monitored.contains(id))
    }

    /// Asks macOS for permission the first time.
    private func openInput() async -> Bool {
        if inputChannels > 0, engine.device(.input) != nil { return true }
        guard await Microphone.ask() else { return false }
        return use(.input, "")
    }

    /// Whether the tuner can hear.
    func startTuner() async -> Bool {
        guard await openInput() else { return false }
        engine.listensToInput = true
        return true
    }

    func stopTuner() {
        guard engine.listensToInput else { return }
        engine.listensToInput = false
        if inputChannels > 0, !recordsSound, !isRecording, !engine.isPlaying { closeInput() }
    }

    private func closeInput() {
        engine.closeInput()
        inputChannels = 0
    }

    /// Opens another device, from the settings.
    func choose(_ direction: AudioEngine.Direction, _ name: String) async {
        stop()
        if direction == .input {
            guard await Microphone.ask() else { return }
        }
        if use(direction, name), direction == .input, !needsInput { closeInput() }
        objectWillChange.send()
    }

    /// Fewer samples at once let people hear themselves sooner.
    func setBufferSize(_ size: Int) {
        guard !isRecording else { return NSSound.beep() }
        stop()
        do { try engine.setBufferSize(size) } catch { errorMessage = L("Ses arabelleği değiştirilemedi.") }
        for id in armed { applyInput(of: id) }
        objectWillChange.send()
    }

    /// The device that is open, or the input that would be opened.
    func device(_ direction: AudioEngine.Direction) -> String {
        engine.device(direction) ?? (direction == .input ? engine.preferredInput : "")
    }

    private func use(_ direction: AudioEngine.Direction, _ name: String) -> Bool {
        do {
            try engine.open(direction, name)
        } catch {
            errorMessage = direction == .input ? L("Ses girişi açılamadı. Mikrofonu veya ses kartını bağlayın ya da Gümüşay > Ayarlar'da başka bir giriş seçin.")
                : L("Ses çıkışı açılamadı. Gümüşay > Ayarlar'da başka bir çıkış seçin.")
        }
        inputChannels = engine.inputChannels
        for id in armed { applyInput(of: id) }
        return direction == .output ? engine.device(.output) != nil : inputChannels > 0
    }

    func toggleRecording() {
        if isRecording { stop() } else { Task { await record() } }
    }

    /// Records on the armed tracks, or on a new one if there are none.
    private func record() async {
        guard !isMixing, askingBand == nil else { return NSSound.beep() }
        if armed.isEmpty || recordsSound {
            guard await openInput(), !isRecording, !isMixing, askingBand == nil else { return }
        }
        if armed.isEmpty {
            addTrack()
            if let track = project.tracks.last { arm(track.id) }
        }
        if practiceSpeed != 1 {
            do { try await finishStretching() } catch { return errorMessage = L("Kayıt başlatılamadı.") }
            guard !isRecording, askingBand == nil else { return }
        }
        comparison?.isHeard = false
        if recordsInside {
            // Without one, everything would be recorded, over the clips.
            if project.loop == nil { toggleLoop() }
            guard project.loop?.isValid ?? false else { return NSSound.beep() }
        }
        if recordsInside, let part = project.loop {
            if engine.isPlaying { engine.stop() }
            (recordedLoop, recordedPart) = (nil, (part, armed))
            playStretched()
            engine.position = project.leadIn(to: part.start, bars: leadInBars)
        } else {
            recordedLoop = project.loop.flatMap { $0.on && $0.end - $0.start >= Loop.shortestRecorded ? $0 : nil }
        }
        do {
            takes = try engine.record(into: recordings).map(inLoop)
        } catch {
            if recordedPart != nil {
                recordedPart = nil
                playStretched()
            }
            errorMessage = [L("Kayıt başlatılamadı."), (error as? AudioEngineError)?.detail ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            return
        }
        recordedTracks = Set(takes.filter { !$0.path.isEmpty }.map(\.track))
        recorded += takes.filter { !$0.path.isEmpty }.map { URL(filePath: $0.path) }
        playback.takes = Dictionary(takes.map { ($0.track, LiveTake(start: $0.start)) }) { first, _ in first }
        isRecording = true
        running = armedInstruments.isEmpty ? nil : RunningNotes(start: takes.first { $0.path.isEmpty }?.start ?? engine.position)
        writeRecovery()
    }

    private func inLoop(_ take: Take) -> Take {
        var take = take
        (take.loop, take.part) = (recordedLoop, recordedPart?.part)
        return take
    }

    /// Remembers the files that a recording goes on in.
    private func watchTakes() {
        let new = engine.runningTakes.map(inLoop).filter { !takes.contains($0) }
        if new.isEmpty { return }
        takes += new
        recorded += new.filter { !$0.path.isEmpty }.map { URL(filePath: $0.path) }
        writeRecovery()
    }

    private static var clock: Double { ProcessInfo.processInfo.systemUptime }

    /// Keeps what is played while nothing is recorded.
    private func remember(at position: Double, playing: Bool) {
        let played = engine.playedKeys(), now = Self.clock
        guard !isRecording else {
            memory.forget()
            guard running != nil else { return }
            let loop = recordedLoop.map { $0.start..<$0.end }
            for (event, _) in played { running?.add(event, at: position, loop: loop) }
            running?.add(at: position, loop: loop)
            if now - keptAt > 5, running?.isEmpty == false { writeRecovery() }
            return
        }
        if !played.isEmpty, !armedInstruments.isEmpty {
            for (event, ago) in played { memory.add(event, at: now - ago) }
        }
        let loop = project.loop.flatMap { $0.on && $0.isValid ? $0.start..<$0.end : nil }
        memory.follow(time: now, position: playing ? position : nil, speed: practiceSpeed, loop: loop)
    }

    /// Makes clips of what was played last on the tracks of the keys, as if it
    /// had been recorded.
    func capture() {
        guard !isRecording else { return NSSound.beep() }
        remember(at: engine.position, playing: engine.isPlaying)
        var now = Self.clock
        // Keys that were down then are not down until now.
        if let old = captured, memory.lastKey ?? 0 <= old.memory.lastKey ?? 0, !old.clips.contains(where: { project.clip($0) != nil }) { (memory, now) = (old.memory, old.now) }
        let tracks = armedInstruments, memory = memory, place = engine.position
        guard !tracks.isEmpty, !memory.isEmpty else {
            errorMessage = L("Yakalanacak bir şey yok. Bir enstrüman kanalında kayıt düğmesini açın, çalın, sonra yeniden deneyin.")
            return
        }
        var clips: Set<UUID> = []
        change { [now] in clips = $0.capture(memory, on: tracks, at: place, now: now) }
        if clips.isEmpty { return NSSound.beep() }
        captured = (memory, now, clips)
        // Once more, and it is what was played before.
        self.memory.forgetPhrase(now: now)
        selection = clips
    }

    /// For pictures and checks: plays to the song without recording it, and
    /// captures that.
    func captureExample() async {
        guard let track = project.tracks.last(where: { $0.instrument?.isDrums == false }) else { return }
        armOnly(track.id)
        if !engine.isPlaying { togglePlay() }
        // On a slow Mac the song needs a moment, and what comes before it is
        // not played to it.
        let start = engine.position
        for _ in 0..<100 where engine.position < start + 0.1 { try? await Task.sleep(for: .seconds(0.05)) }
        for pitch in [69, 72, 76, 74, 72, 71] {
            try? await Task.sleep(for: .seconds(0.25))
            engine.playKey(pitch, velocity: 90)
            try? await Task.sleep(for: .seconds(0.25))
            engine.playKey(pitch, velocity: 0)
        }
        capture()
        stop()
    }

    private func finishRecording() {
        isRecording = false
        running = nil
        playback.takes = [:]
        let message = engine.takeMessage
        var finished = engine.finishTakes().map { AudioEngine.Recording(take: inLoop($0.take), length: $0.length, notes: $0.notes, controls: $0.controls) }
        // What is on the disk is not lost, whatever the engine says about it.
        let known = Set(finished.map(\.take.path))
        finished += takes.filter { !$0.path.isEmpty && !known.contains($0.path) }.compactMap(rescued)
        if !recordedTracks.isSubset(of: finished.map(\.take.track)) {
            errorMessage = [L("Bir kanala ses gelmediği veya diske yazılamadığı için kaydı eksik."), message].filter { !$0.isEmpty }.joined(separator: "\n")
        } else if !message.isEmpty {
            errorMessage = L("Kayıt kendiliğinden bitti. O ana kadar kaydedilenler duruyor.") + "\n" + message
        }
        takes = []
        let part = recordedPart?.part
        recordedPart = nil
        let clips = addTakes(finished)
        if needsReload { reload() }
        if let part { engine.position = clips.isEmpty ? part.start : project.leadIn(to: part.start, bars: leadInBars) }
        playStretched()
        if !clips.isEmpty { selection = clips }
        scheduleRecovery()
    }

    private func addTakes(_ finished: [AudioEngine.Recording]) -> Set<UUID> {
        var clips: Set<UUID> = []
        // A recording is never refused: it would be gone.
        change(always: true) { project in
            // Where it went round and round, a track gets one clip.
            for (track, recordings) in Dictionary(grouping: finished.filter { $0.take.loop != nil }, by: \.take.track) {
                guard let loop = recordings[0].take.loop else { continue }
                let parts = recordings.map { recording in
                    recording.notes.map { Project.Recorded(notes: $0, controls: recording.controls, start: recording.take.start, length: recording.length) }
                        ?? Project.Recorded(file: project.addFile(recording.take.path, length: recording.length), start: recording.take.start)
                }
                if let clip = project.addTakes(parts, on: track, loop: loop.start..<loop.end) { clips.insert(clip) }
            }
            for recording in finished where recording.take.part != nil {
                guard let part = recording.take.part else { continue }
                let heard = recording.notes.map { Project.Recorded(notes: $0, controls: recording.controls, start: recording.take.start, length: recording.length) }
                    ?? Project.Recorded(file: project.addFile(recording.take.path, length: recording.length), start: recording.take.start)
                if let clip = project.punch(heard, on: recording.take.track, into: part.start..<part.end) { clips.insert(clip) }
            }
            for recording in finished where recording.take.loop == nil && recording.take.part == nil {
                let take = recording.take
                let clip = if let notes = recording.notes {
                    project.addTake(notes, controls: recording.controls, on: take.track, start: take.start, length: recording.length)
                } else {
                    project.addTake(project.addFile(take.path, length: recording.length), on: take.track, start: take.start)
                }
                if let clip { clips.insert(clip) }
            }
        }
        return clips
    }

    /// What a recording has in its file although the engine knows nothing of
    /// it any more.
    private func rescued(_ take: Take) -> AudioEngine.Recording? {
        let file = URL(filePath: take.path)
        guard (try? WavRepair.repair(file)) == true, let length = engine.length(of: file) else { return nil }
        return AudioEngine.Recording(take: take, length: length)
    }

    /// But not what was copied and can still be pasted into another project.
    private func removeRecordings() {
        let paths = copiedClips?.paths ?? []
        let copied = Set(paths + paths.map { ($0 as NSString).deletingLastPathComponent })
        for file in recorded where !copied.contains(file.path) { try? FileManager.default.removeItem(at: file) }
        recorded = recorded.filter { copied.contains($0.path) }
    }

    // MARK: - Projects

    static let projectType = UTType(exportedAs: "net.sunnetci.gumusay.project", conformingTo: .package)
    static let exchangeType = UTType(importedAs: "com.bitwig.dawproject", conformingTo: .data)

    var name: String { package?.name ?? L("Adsız") }
    var isEdited: Bool { !project.isSameSong(as: saved) }

    /// Shows a project in place of the open one, on request with the settings
    /// of the plug-ins of other makers, but without loading them.
    func replace(with new: Project, saved: Project, package: ProjectPackage?, withoutPlugins: Bool = false) {
        StemSplitter.shared.cancel()
        stopWork()
        forgetQuestions()
        comparison?.isHeard = false
        listeningTask?.cancel()
        filmTask?.cancel()
        (listening, heard) = (nil, nil)
        stop()
        seek(0)
        removeRecordings()
        let wasArmed = armed
        armed = []
        memory.forget()
        captured = nil
        for id in wasArmed { applyInput(of: id) }
        if inputChannels > 0, !needsInput { closeInput() }
        history = History()
        (selection, chosenTrack) = ([], nil)
        edit(nil)
        (isWritingLyrics, cutsWords, chosenWords) = (false, false, nil)
        waveforms = [:]
        self.package = package
        self.saved = saved
        (toldMissing, missing, kept, needsReload) = ([], [], nil, false)
        opened += 1
        // A copy of the open project has the same effects. They would keep the
        // settings that they have now.
        engine.apply(Project())
        engine.skipsForeign = withoutPlugins
        let loads = !withoutPlugins && new.effects.contains { !Plugin.isOwn($0.plugin) }
        if loads { recovery.beginLoading(package: package?.url) }
        show(new)
        if loads { recovery.endLoading() }
        if new == saved { // plug-ins may write the same settings in another way
            project = engine.withEffectStates(project)
            self.saved = project
        }
    }

    func newProject() {
        if confirmClosing() { replace(with: Project(), saved: Project(), package: nil) }
    }

    /// As long as nothing is changed, there is nothing to save.
    func newProject(from template: ProjectTemplate) {
        guard confirmClosing() else { return }
        let new = template.project
        replace(with: new, saved: new, package: nil)
    }

    func newProject(from template: ProjectPackage) {
        guard confirmClosing() else { return }
        do {
            let new = try template.read()
            replace(with: new, saved: new, package: nil)
        } catch {
            fail("", error)
        }
    }

    /// Asks for a name, and keeps the tracks without their music.
    func askTemplate() {
        let alert = NSAlert(), field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.messageText = L("Şablonun adı")
        alert.informativeText = L("Kanallar, efektler, enstrümanlar ve tempo saklanır; klipler, sözler ve otomasyon saklanmaz. Aynı adlı şablonun yerine geçer.")
        field.stringValue = package?.name ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: L("Sakla"))
        alert.addCancelButton()
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, !TemplateStore.fileName(field.stringValue).isEmpty else { return }
        do {
            try templateStore.save(engine.withEffectStates(project), named: field.stringValue, current: package)
        } catch {
            fail("", error)
        }
        templates = templateStore.all
    }

    func remove(template: ProjectPackage) {
        do { try FileManager.default.trashItem(at: template.url, resultingItemURL: nil) } catch { fail("", error) }
        templates = templateStore.all
    }

    func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.projectType, Self.exchangeType]
        if panel.runModal() == .OK, let url = panel.url { open([url]) }
    }

    // MARK: Tracks of another project

    struct OtherQuestion: Identifiable {
        let id = UUID()
        let name: String
        let other: OtherProject
        var wanted: Set<UUID>
        /// Whether a track that is here too goes.
        var replaces = false
        var extras: Set<OtherProject.Extra>
    }

    func chooseOtherProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.projectType]
        panel.message = L("Kanallarını almak istediğiniz projeyi seçin.")
        if panel.runModal() == .OK, let url = panel.url { askTracks(from: url) }
    }

    /// Asks which tracks of another project are to come into this one.
    func askTracks(from url: URL, asking: Bool = true) {
        guard !isRecording else { return NSSound.beep() }
        guard url.resolvingSymlinksInPath() != package?.url.resolvingSymlinksInPath() else {
            errorMessage = L("Bu proje zaten açık. Bir kopyasını veya başka bir projeyi seçin.")
            return
        }
        do {
            let mine = engine.withEffectStates(project), other = OtherProject(try ProjectPackage(url: url).read(), for: mine)
            // Nothing of mine goes if nobody says so.
            let extras = other.extras.filter { extra in
                switch extra {
                case .sections: mine.sections.isEmpty
                case .chords: mine.chords.isEmpty
                case .lyrics: mine.lyrics.isEmpty
                case .remarks: true // mine stay
                }
            }
            var question = OtherQuestion(name: url.deletingPathExtension().lastPathComponent, other: other,
                                         wanted: Set(other.items.filter { $0.differences != [] }.map(\.id)), extras: Set(extras))
            if asking { return askingOther = question }
            question.replaces = true
            addTracks(question)
        } catch {
            fail("", error)
        }
    }

    func addTracks(_ question: OtherQuestion) {
        keepEffectStates() // so that going back brings those of my tracks along
        change { $0.add(question.wanted, of: question.other, replacing: question.replaces, extras: question.extras) }
    }

    /// A project of another program becomes a new one.
    private func openExchanged(_ url: URL) {
        let folder = StemStore().imports.appending(path: UUID().uuidString)
        // A name often says that something is a drum kit.
        let drums = Project.Effect(plugin: "Gumusay:drums", name: plugins.first { $0.identifier == "Gumusay:drums" }?.name ?? "")
        let piano = Project.Effect(plugin: "Gumusay:electric-piano", name: plugins.first { $0.identifier == "Gumusay:electric-piano" }?.name ?? "")
        let instrument: @Sendable (String) -> Project.Effect = { name in
            let effect = name.range(of: "drum|davul|kit|beat", options: [.regularExpression, .caseInsensitive]) == nil ? piano : drums
            return Project.Effect(plugin: effect.plugin, name: effect.name) // each has its own identity
        }
        Task { [plugins] in
            do {
                let result = try await Task.detached { try DAWProjectFile.read(url, into: folder, plugins: plugins, instrument: instrument) }.value
                // Now, because one could go on working meanwhile.
                while isRecording || isMixing { try await Task.sleep(for: .seconds(0.2)) }
                guard confirmClosing() else { return }
                replace(with: result.project, saved: Project(), package: nil)
                let losses = DAWProject.Loss.allCases.filter(result.losses.contains).map { loss in
                    loss == .effects && !result.missing.isEmpty ? "\(loss.text) (\(result.missing.joined(separator: ", ")))" : loss.text
                }
                if !losses.isEmpty { errorMessage = L("Proje açıldı, ama şunlar aktarılamadı: %@", losses.joined(separator: ", ")) }
            } catch {
                fail(L("Şu dosyalar açılamadı: %@", url.lastPathComponent), error)
            }
        }
    }

    func exportExchanged() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.exchangeType]
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let file = panel.url else { return }
        exportExchanged(to: file)
    }

    func exportExchanged(to file: URL) {
        let title = file.deletingPathExtension().lastPathComponent
        Task {
            do {
                try await finishStretching()
                let project = stretcher.baked(project), hasFrozen = project.tracks.contains { $0.frozen != nil }
                // Those of frozen tracks are not in the engine otherwise.
                if hasFrozen { engine.apply(project) }
                let presets = engine.presets(of: project)
                if hasFrozen { playStretched() }
                try await Task.detached { try DAWProjectFile.write(project, title: title, version: AppInfo.version, presets: presets, to: file) }.value
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } catch {
                fail(L("%@ dışa aktarılamadı.", file.lastPathComponent), error)
            }
        }
    }

    /// Opens a project, or adds audio files to the open one.
    func open(_ urls: [URL]) {
        followPackage() // it may be the one that is open, at a new place
        if let url = urls.first(where: { $0.pathExtension.lowercased() == DAWProjectFile.fileExtension }) { return openExchanged(url) }
        guard let url = urls.first(where: { $0.pathExtension == ProjectPackage.fileExtension }) else { return add(urls) }
        // It is open already, perhaps with work that was just recovered.
        if url.resolvingSymlinksInPath() == package?.url.resolvingSymlinksInPath() { return }
        do {
            let package = ProjectPackage(url: url)
            let project = try package.read()
            guard confirmClosing() else { return }
            var withoutPlugins = false
            if let crashed, crashed.package?.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path {
                withoutPlugins = asksWithoutPlugins()
                self.crashed = nil
            }
            replace(with: project, saved: project, package: package, withoutPlugins: withoutPlugins)
            noteRecent(url)
        } catch {
            fail("", error)
        }
    }

    /// The Finder can move or rename the open project, also into the Trash.
    /// Without this the next save would make a new one at the old place, with
    /// none of its sounds.
    func followPackage() {
        guard let old = package, !old.exists, let place else { return }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: place, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &isStale) else { return }
        let new = ProjectPackage(url: url)
        guard new.exists, new.url.path != old.url.path else { return }
        project = new.moved(engine.withEffectStates(project), from: old)
        saved = new.moved(saved, from: old)
        history.forAll { new.moved($0, from: old) }
        if let base = askingBand?.base { askingBand?.base = new.moved(base, from: old) }
        var relation = FileManager.URLRelationship.other
        try? FileManager.default.getRelationship(&relation, of: .trashDirectory, in: .userDomainMask, toItemAt: url)
        if relation == .contains {
            (package, saved) = (nil, Project())
            errorMessage = L("“%@” çöp sepetine atılmış. Üzerinde çalışmayı sürdürebilirsiniz; saklamak için yeni bir yere kaydedin.", old.name)
        } else {
            package = new
            noteRecent(url)
        }
        // The engine still has the old places.
        if isRecording || isMixing { needsReload = true } else { reload() }
        scheduleRecovery()
    }

    /// A song that is worked on for a while follows the project as well. `place`
    /// is where the project was when it was copied.
    private func follow(_ song: inout Project, from place: inout ProjectPackage?) {
        guard let old = place, let package, package.url != old.url, !old.exists else { return }
        song = package.moved(song, from: old)
        place = package
    }

    private func reload() {
        needsReload = false
        if engine.isPlaying { stop() }
        project = engine.withEffectStates(project)
        engine.apply(Project())
        stretcher.prepare(played(project))
        playStretched()
        for id in armed { applyInput(of: id) } // the engine has new tracks
    }

    @discardableResult
    func save() -> Bool {
        followPackage()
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
            missing = try new.write(project, current: package)
            package = new
            saved = project
            recoveryTask?.cancel()
            // What is being recorded is not saved yet.
            if isRecording { writeRecovery() } else { recovery.clear() }
            noteRecent(new.url)
            if !toldMissing.isSuperset(of: missing) {
                toldMissing.formUnion(missing)
                errorMessage = L("Proje kaydedildi, ama şu ses dosyaları bulunamadı: %@. Eski yerlerine koyarsanız sonraki kayıtta projeye eklenirler.", missing.joined(separator: ", "))
            }
            return true
        } catch {
            fail("", error)
            return false
        }
    }

    /// Saves the project, and keeps this state of it under a name.
    func keepVersion(named name: String) -> Bool {
        guard save(), let package else { return false }
        do {
            try package.keepVersion(named: name)
            return true
        } catch {
            fail("", error)
            return false
        }
    }

    /// The project becomes what it was then, which can be undone.
    func goBack(to version: ProjectVersion) -> Bool {
        followPackage()
        guard let package, !isRecording else { return false }
        do {
            var old = try package.read(version)
            // No step to undo, so they would be lost.
            old.details = project.details
            project = engine.withEffectStates(project)
            change { [old] in $0 = old.loadedAnew(over: project) }
            return true
        } catch {
            fail("", error)
            return false
        }
    }

    private func noteRecent(_ url: URL) {
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        recentProjects = NSDocumentController.shared.recentDocumentURLs
    }

    /// Asks what to do with changes. False if the project is to stay open.
    /// What was `answered` already is not asked again.
    func confirmClosing(answered: Project? = nil) -> Bool {
        guard !isMixing, confirmStopping() else { return false }
        if isRecording { stop() } // the recording is a change too
        // The band that is being tried is not wanted yet.
        if let band = askingBand {
            finishBand(band, keeping: false)
            askingBand = nil
        }
        followPackage()
        project = engine.withEffectStates(project)
        guard isEdited, project != answered else { return confirmLosing() }
        let alert = NSAlert()
        alert.messageText = L("“%@” projesindeki değişiklikler kaydedilsin mi?", name)
        alert.informativeText = L("Kaydetmezseniz değişiklikler kaybolur.")
        alert.addButton(withTitle: L("Kaydet"))
        alert.addCancelButton()
        alert.addButton(withTitle: L("Kaydetme")).hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save() && confirmLosing()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    /// The files can only be put back while the project knows where they were.
    private func confirmLosing() -> Bool {
        if missing.isEmpty { return true }
        errorMessage = nil // it says the same
        guard NSAlert.confirms(L("Şu ses dosyaları bulunamadı: %@", missing.joined(separator: ", ")),
                                L("Proje onlar olmadan kaydedildi. Eski yerlerine koyup yeniden kaydederseniz eklenirler; proje kapandıktan sonra bu olmaz."),
                                L("Yine de kapat"), cancel: L("Açık kalsın")) else { return false }
        missing = [] // it is not asked twice
        return true
    }

    // MARK: - Recovery

    /// Writes the copy for after a crash, soon but not at every step.
    private func scheduleRecovery() {
        recoveryTask?.cancel()
        guard isEdited || isRecording else {
            kept = nil // the settings of plug-ins are looked at again
            return recovery.clear()
        }
        recoveryTask = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { writeRecovery() }
        }
    }

    private func writeRecovery() {
        // Now the engine has something else.
        if isMixing { return scheduleRecovery() }
        write(engine.withEffectStates(project))
    }

    private func write(_ now: Project) {
        (kept, keptAt) = (now, Self.clock)
        let song = running.map { $0.added(to: now, on: Set(armedInstruments)) } ?? now
        recovery.writeSoon(song, package: package?.url, takes: takes.filter { !$0.path.isEmpty })
    }

    /// What is set in the window of a plug-in is no change that the app hears
    /// of. It is looked for from time to time.
    private func keepForeignSettings() {
        guard !isRecording, askingBand == nil, project.effects.contains(where: { !Plugin.isOwn($0.plugin) }) else { return }
        let now = engine.withEffectStates(project)
        if now != kept, !now.isSameSong(as: saved) { write(now) }
    }

    /// The project whose plug-ins were being loaded when the app ended.
    private var crashed: RecoveryStore.Loading?

    private func asksWithoutPlugins() -> Bool {
        let alert = NSAlert()
        alert.messageText = L("Proje eklentiler olmadan açılsın mı?")
        alert.informativeText = L("Gümüşay bu projenin eklentilerini yüklerken kapanmış. Eklentisiz açılan projede ayarları durur; projeyi yeniden açtığınızda eklentiler de yüklenir.")
        alert.addButton(withTitle: L("Eklentisiz aç"))
        alert.addButton(withTitle: L("Eklentilerle dene"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Offers what was open when the app ended unexpectedly, with what was
    /// being recorded.
    func offerRecovery() {
        // Not while another copy of the app works with these files.
        guard NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").count < 2 else { return }
        crashed = recovery.interruptedLoading()
        guard let (project, url, takes) = recovery.read() else {
            // Of a time long ago. A copy that this version cannot read stays
            // for one that can, with its recordings.
            if recovery.exists { recovery.setAside() } else { try? FileManager.default.removeItem(at: recordings) }
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Kaydedilmemiş proje kurtarılsın mı?")
        alert.informativeText = L("Gümüşay beklenmedik biçimde kapanmış. Son değişiklikleriniz duruyor.")
        alert.addButton(withTitle: L("Kurtar"))
        alert.addButton(withTitle: L("Çöp sepetine at")).hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else {
            crashed = nil
            for folder in [recovery.folder, recordings] { try? FileManager.default.trashItem(at: folder, resultingItemURL: nil) }
            return recovery.clear()
        }
        // Another one may have been the one that was loading: it is asked about
        // when that is opened.
        let isThis = crashed.map { $0.package?.resolvingSymlinksInPath().path == url?.resolvingSymlinksInPath().path } ?? false
        let package = url.map(ProjectPackage.init(url:)), withoutPlugins = isThis && asksWithoutPlugins()
        if isThis { crashed = nil }
        replace(with: project, saved: (try? package?.read()) ?? Project(), package: package, withoutPlugins: withoutPlugins)
        _ = addTakes(takes.compactMap(rescued))
        recorded = (try? FileManager.default.contentsOfDirectory(at: recordings, includingPropertiesForKeys: nil)) ?? []
    }

    // MARK: - Audio files

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio] + ScoreFile.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }

    /// The loop, if the song has something there. It need not be on.
    var loopToExport: Range<Double>? { project.loop.flatMap { $0.start < project.length ? $0.start..<$0.end : nil } }

    /// Asks where to, and writes the song or a part of it there: as it is, or as
    /// loud as the target wants it.
    func export(as format: SoundFile.Format, target: Mastering.Target?, part: Range<Double>? = nil, slowed: Bool = false) {
        guard !isRecording, !isWorking else { return NSSound.beep() }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .audio]
        panel.nameFieldStringValue = "\(package?.name ?? L("Miks")).\(format.fileExtension)"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task { await export(to: file, as: format, target: target, part: part, slowed: slowed) }
    }

    func export(to file: URL, as format: SoundFile.Format, target: Mastering.Target?, part: Range<Double>? = nil, slowed: Bool = false) async {
        exportProgress = 0
        defer { exportProgress = nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let mix = folder.appending(path: "mix.wav")
            try await finishStretching(slowed: slowed, job: job)
            let part = part.map { $0.lowerBound / practiceSpeed..<$0.upperBound / practiceSpeed }
            try self.mix(to: mix)
            let report = exportReport
            var tags = project.tags(name: package?.name)
            tags.bpm = tags.bpm.map { $0 * practiceSpeed }
            if part != nil { tags.lyrics = nil } // those of the whole song
            exported = try await Task.detached { [tags] in
                let result = try SoundFile.export(mix, part: part, to: file, as: format, target: target, tags: tags) { try report($0) }
                return Exported(file: file, target: target, result: result)
            }.value
        } catch {
            fail(L("%@ dışa aktarılamadı.", file.lastPathComponent), error)
        }
    }
}

extension Session {
    struct TuningQuestion: Identifiable {
        let id = UUID()
        let clip: UUID
        let name: String
        let recording: LoadedSound
        /// Where the recording begins in the file of the clip.
        let start: Double
        let takes: [UUID: Project.Clip.Take]
        var correction: PitchCorrection
    }

    /// Finds the pitch in a clip and shows what would be corrected.
    func askTuning(for id: UUID, asking: Bool = true) {
        guard !isWorking, !isRecording, let clip = project.clip(id), let file = clip.file.flatMap(project.file), let row = project.trackIndex(ofClip: id) else { return NSSound.beep() }
        let name = project.tracks[row].name, part = clip.heardPart
        guard part.upperBound - part.lowerBound <= LoadedSound.longest - 2 else {
            errorMessage = L("Perde en çok 10 dakikalık bir klipte düzeltilebilir. Klibi önce bölün.")
            return
        }
        // A little more, so that the clip can still be made longer.
        let start = max(0, part.lowerBound - 1), length = min(file.length, part.upperBound + 1) - start
        tuning = (L("“%@” dinleniyor…", name), 0)
        let takes = project.takesHeard
        Task { [opened = opened] in
            let report = tuningReport
            guard let (recording, pitch) = try? await Task.detached(priority: .userInitiated, operation: {
                let recording = try LoadedSound(file.url, from: start, length: length)
                return (recording, try recording.pitch { try report($0) })
            }).value else {
                tuning = nil
                guard self.opened == opened, !job.isStopped else { return }
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            let question = TuningQuestion(clip: id, name: name, recording: recording, start: start, takes: takes, correction: PitchCorrection(pitch, scale: project.key, intonation: project.intonation, transposed: clip.pitch))
            guard !question.correction.notes.isEmpty else {
                errorMessage = L("“%@” içinde tek sesli bir ezgi duyulmadı. Perde düzeltme vokal ve aynı anda tek nota çalan enstrümanlar içindir.", name)
                return
            }
            if asking { askingTuning = question } else { tune(question) }
        }
    }

    /// Puts the corrected recording into the clip, as a take beside the one
    /// that was sung.
    func tune(_ question: TuningQuestion) {
        guard !isWorking else { return NSSound.beep() }
        tuning = (L("“%@” akort ediliyor…", question.name), 0)
        let source = project.clip(question.clip)?.file.flatMap(project.file)?.url.deletingPathExtension().lastPathComponent ?? question.name
        let file = StemSplitter.shared.store.corrected.appending(path: "\(ProjectPackage.shortened(source)) \(UUID().uuidString.prefix(8)).wav")
        Task { [opened = opened] in
            defer { tuning = nil }
            let report = tuningReport
            do {
                try await Task.detached(priority: .userInitiated) {
                    var recording = question.recording
                    try recording.correct(question.correction) { try report($0) }
                    try recording.write(to: file)
                }.value
                guard let length = engine.length(of: file) else { throw CocoaError(.fileReadCorruptFile) }
                try await recordingEnds(in: opened, job: job)
                change { $0.addTake(Project.AudioFile(path: file.path, length: length), to: question.clip, startingAt: question.start, of: question.takes[question.clip]) }
                selection = [question.clip] // so that the keys choose between both
            } catch is CancellationError {
            } catch {
                fail(L("“%@” düzeltilemedi.", question.name), error)
            }
        }
    }

    /// Recordings whose hits are moved together: one, or several microphones
    /// or instruments that were played together.
    struct TimingQuestion: Identifiable {
        struct Part {
            let clip: UUID
            var sound: LoadedSound
            /// Where the sound begins in the file of the clip; before the file
            /// if it is negative.
            let start: Double
        }

        let id = UUID()
        let name: String
        var parts: [Part]
        let takes: [UUID: Project.Clip.Take]
        /// Where the sounds begin in the project, and how fast they are played.
        let start: Double
        let speed: Double
        var correction: TimingCorrection
        /// For the picture, 100 in a second.
        let peaks: [Float]
    }

    /// Finds the hits in a clip, or in all that are selected with it, and shows
    /// how they lie on the grid.
    func askTiming(for id: UUID, asking: Bool = true) {
        let clips = project.clips.filter { !$0.hasNotes && ($0.id == id || selection.contains(id) && selection.contains($0.id)) }
        guard !isWorking, !isRecording, let first = clips.first(where: { $0.id == id }), let row = project.trackIndex(ofClip: id),
              let from = clips.map(\.start).min(), let to = clips.map(\.end).max() else { return NSSound.beep() }
        let name = clips.count == 1 ? project.tracks[row].name : L("%ld klip", clips.count), speed = first.speed
        guard clips.allSatisfy({ $0.speed == speed }) else {
            errorMessage = L("Birlikte düzeltilecek kliplerin hızı aynı olmalı.")
            return
        }
        guard (to - from + 2) * speed * Double(clips.count) <= LoadedSound.longest else {
            errorMessage = L("Zamanlama en çok 10 dakikalık kayıtta düzeltilebilir; birlikte düzeltilen kliplerde süreler toplanır. Klipleri önce bölün.")
            return
        }
        // A little more on both sides, so that the clips can still be made longer.
        let start = from - 1, end = to + 1, map = project.tempoMap
        let files = clips.compactMap { clip in
            clip.file.flatMap(project.file).map { file -> (clip: Project.Clip, url: URL, span: Range<Double>) in
                let begin = clip.heardPart.lowerBound + (start - clip.start) * speed
                return (clip, file.url, begin..<begin + (end - start) * speed)
            }
        }
        tuning = (L("“%@” dinleniyor…", name), 0)
        let takes = project.takesHeard
        Task { [opened = opened] in
            let report = tuningReport
            let heard = try? await Task.detached(priority: .userInitiated) { () -> ([TimingQuestion.Part], [PlayedHit], [Float]) in
                var parts: [TimingQuestion.Part] = [], hits: [[PlayedHit]] = []
                for (index, file) in files.enumerated() {
                    let sound = try LoadedSound(file.url, padded: file.span)
                    parts.append(.init(clip: file.clip.id, sound: sound, start: file.span.lowerBound))
                    let all = try sound.hits { try report((Double(index) + $0) / Double(files.count)) }
                    hits.append(all.map { PlayedHit(time: start + $0.time / speed, strength: $0.strength) }
                        .filter { $0.time > file.clip.start - 0.01 && $0.time < file.clip.end })
                }
                var peaks: [Float] = []
                for part in parts {
                    let own = part.sound.peaks(Int((end - start) * 100))
                    peaks = peaks.isEmpty ? own : zip(peaks, own).map(max)
                }
                return (parts, TimingCorrection.together(hits), peaks)
            }.value
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            guard let (parts, hits, peaks) = heard else {
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            guard Set(parts.map(\.sound.rate)).count == 1 else {
                errorMessage = L("Birlikte düzeltilecek dosyaların örnekleme hızı aynı olmalı.")
                return
            }
            let question = TimingQuestion(name: name, parts: parts, takes: takes, start: start, speed: speed,
                                          correction: TimingCorrection(hits, map: map, heard: from - 0.01..<to), peaks: peaks)
            guard question.correction.count > 1 else {
                errorMessage = L("“%@” içinde vuruş duyulmadı. Bu komut davul, gitar veya piyano gibi belirgin vuruşu olan kayıtlar içindir.", name)
                return
            }
            if asking { askingTiming = question } else { correctTiming(question) }
        }
    }

    /// Puts the evened recordings into their clips, each as a take beside the
    /// one that was played.
    func correctTiming(_ question: TimingQuestion) {
        guard !isWorking else { return NSSound.beep() }
        tuning = (L("“%@” ızgaraya oturtuluyor…", question.name), 0)
        let folder = StemSplitter.shared.store.corrected
        let files = question.parts.map { part -> URL in
            let source = project.clip(part.clip)?.file.flatMap(project.file)?.url.deletingPathExtension().lastPathComponent ?? question.name
            return folder.appending(path: "\(ProjectPackage.shortened(source)) \(UUID().uuidString.prefix(8)).wav")
        }
        let hits = question.correction.hits.map(\.time), targets = question.correction.targets
        Task { [opened = opened] in
            defer { tuning = nil }
            let report = tuningReport
            do {
                try await Task.detached(priority: .userInitiated) {
                    var sounds = question.parts.map(\.sound)
                    let moves = zip(hits, targets).map { (from: ($0 - question.start) * question.speed, to: ($1 - question.start) * question.speed) }
                    try LoadedSound.move(&sounds, hits: moves) { try report(0.8 * $0) }
                    for (sound, file) in zip(sounds, files) { try sound.write(to: file) }
                }.value
                let lengths = files.map { engine.length(of: $0) }
                guard !lengths.contains(nil) else { throw CocoaError(.fileReadCorruptFile) }
                try await recordingEnds(in: opened, job: job)
                change { project in
                    for (index, part) in question.parts.enumerated() {
                        project.addTake(Project.AudioFile(path: files[index].path, length: lengths[index] ?? 0), to: part.clip, startingAt: part.start, of: question.takes[part.clip])
                        // The hit that the clip begins with.
                        guard let start = project.clip(part.clip)?.start, let first = hits.firstIndex(where: { abs($0 - start) < 0.02 }) else { continue }
                        project.openStart(of: part.clip, to: targets[first] - 0.006)
                    }
                }
                selection = Set(question.parts.map(\.clip)) // so that the keys choose between both
            } catch is CancellationError {
            } catch {
                fail(L("“%@” düzeltilemedi.", question.name), error)
            }
        }
    }

    /// What was sung in one or more clips of a track, for second voices.
    struct HarmonyQuestion: Identifiable {
        struct Part {
            let clip: Project.Clip
            let sound: LoadedSound
            /// Where the sound begins in the file of the clip.
            let start: Double
            let melody: PitchCorrection

            /// The time in the project of a place in the pitch.
            func time(of place: Int) -> Double {
                clip.start + (start + Double(place) * SungPitch.step - clip.heardPart.lowerBound) / clip.speed
            }
        }

        let id = UUID()
        let track: UUID
        let name: String
        let parts: [Part]
        var key: Key
        var voices: Set<HarmonyVoice> = [.thirdAbove]
    }

    /// Finds the melody in a clip, and in those of its track that are selected
    /// with it, and asks which voices are to sing along.
    func askHarmony(for id: UUID, asking: Bool = true) {
        guard !isWorking, !isRecording, let row = project.trackIndex(ofClip: id) else { return NSSound.beep() }
        let track = project.tracks[row], name = track.name, clips = track.clips.filter { !$0.hasNotes && ($0.id == id || selection.contains(id) && selection.contains($0.id)) }
        guard clips.reduce(0, { $0 + ($1.length + 2) * $1.speed }) <= LoadedSound.longest else {
            errorMessage = L("İkinci ses en çok 10 dakikalık kayıt için yapılabilir. Klipleri önce bölün veya daha azını seçin.")
            return
        }
        let files = clips.compactMap { clip -> (clip: Project.Clip, url: URL, start: Double, length: Double)? in
            guard let file = clip.file.flatMap(project.file) else { return nil }
            let start = max(0, clip.heardPart.lowerBound - 1)
            return (clip, file.url, start, min(file.length, clip.heardPart.upperBound + 1) - start)
        }
        tuning = (L("“%@” dinleniyor…", name), 0)
        Task { [opened = opened] in
            let report = tuningReport, key = project.key
            let heard = try? await Task.detached(priority: .userInitiated) { () -> [HarmonyQuestion.Part] in
                try files.enumerated().map { index, file in
                    let sound = try LoadedSound(file.url, from: file.start, length: file.length)
                    let pitch = try sound.pitch { try report((Double(index) + $0) / Double(files.count)) }
                    return .init(clip: file.clip, sound: sound, start: file.start, melody: PitchCorrection(pitch, scale: key, transposed: file.clip.pitch))
                }
            }.value
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            guard let heard else {
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            let parts = heard.filter { !$0.melody.notes.isEmpty }
            guard let longest = parts.max(by: { $0.melody.notes.count < $1.melody.notes.count }), let likely = key ?? longest.melody.likelyKey else {
                errorMessage = L("“%@” içinde tek sesli bir ezgi duyulmadı. Perde düzeltme vokal ve aynı anda tek nota çalan enstrümanlar içindir.", name)
                return
            }
            var question = HarmonyQuestion(track: track.id, name: name, parts: parts, key: likely)
            if asking {
                askingHarmony = question
            } else {
                question.voices = [.thirdAbove, .thirdBelow]
                addHarmony(question)
            }
        }
    }

    /// Lets the voices sing, each on a track of its own.
    func addHarmony(_ question: HarmonyQuestion) {
        guard !isWorking else { return NSSound.beep() }
        let voices = HarmonyVoice.allCases.filter(question.voices.contains), folder = StemSplitter.shared.store.corrected, spans = project.chordSpans
        guard !voices.isEmpty else { return }
        tuning = (L("“%@” için ikinci ses söyleniyor…", question.name), 0)
        Task { [opened = opened] in
            defer { tuning = nil }
            let report = tuningReport
            do {
                let files = try await Task.detached(priority: .userInitiated) { () -> [[UUID: URL]] in
                    var done = 0.0
                    let all = Double(voices.count * question.parts.count)
                    return try voices.enumerated().map { number, voice in
                        var files: [UUID: URL] = [:]
                        for part in question.parts {
                            var melody = part.melody, sound = part.sound
                            melody.scale = question.key
                            let own = voice.part(of: melody, in: question.key) { place in
                                let time = part.time(of: place)
                                return spans.last { $0.start <= time && time < $0.end }?.chord
                            }
                            let before = done
                            try sound.sing(own, number: number) { try report((before + $0) / all) }
                            let file = folder.appending(path: "\(question.name.replacingOccurrences(of: "/", with: "-").prefix(60)) \(voice.rawValue) \(UUID().uuidString.prefix(8)).wav")
                            try sound.write(to: file)
                            files[part.clip.id] = file
                            done += 1
                        }
                        return files
                    }
                }.value
                let sung = try zip(voices, files).map { voice, files in
                    var own: [UUID: (file: Project.AudioFile, start: Double)] = [:]
                    for part in question.parts {
                        guard let url = files[part.clip.id], let length = engine.length(of: url) else { throw CocoaError(.fileReadCorruptFile) }
                        own[part.clip.id] = (Project.AudioFile(path: url.path, length: length), part.start)
                    }
                    return (name: "\(question.name) · \(voice.name)", files: own)
                }
                try await recordingEnds(in: opened, job: job)
                let effects = engine.withEffectStates(project).tracks.first { $0.id == question.track }?.effects
                change { _ = $0.addVoices(sung, below: question.track, effects: effects) }
            } catch is CancellationError {
            } catch {
                fail(L("“%@” için ikinci ses yapılamadı.", question.name), error)
            }
        }
    }

    /// The noise in one or more recordings, each with its own.
    struct NoiseQuestion: Identifiable {
        struct Part {
            let clip: UUID
            let sound: LoadedSound
            /// Where the sound begins in the file of the clip.
            let start: Double
            let noise: NoiseReduction
        }

        let id = UUID()
        let name: String
        let parts: [Part]
        let takes: [UUID: Project.Clip.Take]
        /// In dB.
        var amount: Double

        /// That of the loudest one, in dB.
        var level: Double { parts.compactMap(\.noise.level).max() ?? 0 }
    }

    /// Listens for the noise that is all through a clip, and through those that
    /// are selected with it.
    func askNoise(for id: UUID, asking: Bool = true) {
        guard let (clips, name) = audioClips(around: id) else { return }
        let files = clips.compactMap { clip -> (clip: UUID, url: URL, start: Double, length: Double)? in
            guard let file = clip.file.flatMap(project.file) else { return nil }
            let start = max(0, clip.heardPart.lowerBound - 1)
            return (clip.id, file.url, start, min(file.length, clip.heardPart.upperBound + 1) - start)
        }
        tuning = (L("“%@” dinleniyor…", name), 0)
        let takes = project.takesHeard
        Task { [opened = opened] in
            let report = tuningReport
            let heard = try? await Task.detached(priority: .userInitiated) { () -> [NoiseQuestion.Part] in
                try files.enumerated().map { index, file in
                    let sound = try LoadedSound(file.url, from: file.start, length: file.length)
                    let noise = try sound.noise { try report((Double(index) + $0) / Double(files.count)) }
                    return .init(clip: file.clip, sound: sound, start: file.start, noise: noise)
                }
            }.value
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            guard let heard else {
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            // Less than this no one hears, not even in a mastered song.
            let question = NoiseQuestion(name: name, parts: heard.filter { ($0.noise.level ?? -200) > -85 }, takes: takes, amount: 15)
            guard !question.parts.isEmpty else {
                errorMessage = L("“%@” içinde sürekli bir gürültü duyulmadı.", name)
                return
            }
            if asking { askingNoise = question } else { reduceNoise(question) }
        }
    }

    /// Puts the quieter recordings into their clips, each as a take beside the
    /// one that was recorded.
    func reduceNoise(_ question: NoiseQuestion) {
        guard !isWorking else { return NSSound.beep() }
        tuning = (L("“%@” gürültüden arındırılıyor…", question.name), 0)
        let folder = StemSplitter.shared.store.corrected
        let files = question.parts.map { part -> URL in
            let source = project.clip(part.clip)?.file.flatMap(project.file)?.url.deletingPathExtension().lastPathComponent ?? question.name
            return folder.appending(path: "\(ProjectPackage.shortened(source)) \(UUID().uuidString.prefix(8)).wav")
        }
        Task { [opened = opened] in
            defer { tuning = nil }
            let report = tuningReport
            do {
                try await Task.detached(priority: .userInitiated) {
                    for (index, part) in question.parts.enumerated() {
                        var sound = part.sound, noise = part.noise
                        noise.amount = question.amount
                        try sound.reduce(noise) { try report((Double(index) + $0) / Double(question.parts.count)) }
                        try sound.write(to: files[index])
                    }
                }.value
                let lengths = files.map { engine.length(of: $0) }
                guard !lengths.contains(nil) else { throw CocoaError(.fileReadCorruptFile) }
                try await recordingEnds(in: opened, job: job)
                change { project in
                    for (index, part) in question.parts.enumerated() {
                        project.addTake(Project.AudioFile(path: files[index].path, length: lengths[index] ?? 0), to: part.clip, startingAt: part.start, of: question.takes[part.clip])
                    }
                }
                selection = Set(question.parts.map(\.clip)) // so that the keys choose between both
            } catch is CancellationError {
            } catch {
                fail(L("“%@” düzeltilemedi.", question.name), error)
            }
        }
    }

    /// Where one or more recordings have nothing but silence.
    struct SilenceQuestion: Identifiable {
        struct Part {
            let clip: Project.Clip
            /// Of what the clip plays.
            let sound: SoundFinder
        }

        let id = UUID()
        let name: String
        let parts: [Part]
        /// In dB, for all of them.
        var threshold: Double

        /// What stays of each, in seconds from its beginning in the file.
        var kept: [[Range<Double>]] { parts.map { $0.sound.sounds(above: threshold) } }

        /// What goes, in seconds of the song.
        func silence(_ kept: [[Range<Double>]]) -> Double {
            zip(parts, kept).reduce(0) { sum, one in
                sum + max(0, one.0.clip.length - one.1.reduce(0) { $0 + $1.upperBound - $1.lowerBound } / one.0.clip.speed)
            }
        }
    }

    /// The audio clips that a command for one of them is for, and how to call
    /// them.
    private func audioClips(around id: UUID) -> (clips: [Project.Clip], name: String)? {
        let clips = project.clips.filter { !$0.hasNotes && ($0.id == id || selection.contains(id) && selection.contains($0.id)) }
        guard !isWorking, !isRecording, !clips.isEmpty, let row = project.trackIndex(ofClip: id) else {
            NSSound.beep()
            return nil
        }
        guard clips.reduce(0, { $0 + ($1.length + 2) * $1.speed }) <= LoadedSound.longest else {
            errorMessage = L("Bu en çok 10 dakikalık kayıtta yapılabilir. Klipleri önce bölün veya daha azını seçin.")
            return nil
        }
        return (clips, clips.count == 1 ? project.tracks[row].name : L("%ld klip", clips.count))
    }

    /// Looks for the silence in a clip, and in those that are selected with it.
    func askSilence(for id: UUID, asking: Bool = true) {
        guard let (clips, name) = audioClips(around: id) else { return }
        let files = clips.compactMap { clip in clip.file.flatMap(project.file).map { (clip: clip, url: $0.url) } }
        tuning = (L("“%@” dinleniyor…", name), 0)
        Task { [opened = opened] in
            let report = tuningReport
            let heard = try? await Task.detached(priority: .userInitiated) { () -> [SilenceQuestion.Part] in
                try files.enumerated().map { index, file in
                    let part = file.clip.heardPart
                    let sound = try LoadedSound(file.url, from: part.lowerBound, length: part.upperBound - part.lowerBound).sounds
                    try report(Double(index + 1) / Double(files.count))
                    return .init(clip: file.clip, sound: sound)
                }
            }.value
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            guard let heard else {
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            // The most careful one, so that nothing that was played goes.
            guard let threshold = heard.compactMap(\.sound.guess).min() else {
                errorMessage = L("“%@” içinde sessizlik duyulmadı.", name)
                return
            }
            let question = SilenceQuestion(name: name, parts: heard, threshold: threshold)
            if asking { askingSilence = question } else { removeSilence(question) }
        }
    }

    /// Cuts the silence out of the clips. Nothing moves.
    func removeSilence(_ question: SilenceQuestion) {
        var kept: Set<UUID> = []
        change { project in
            for (part, sounds) in zip(question.parts, question.kept) {
                // Not if it was changed in the meantime.
                guard project.clip(part.clip.id) == part.clip, !sounds.isEmpty else { continue }
                kept.formUnion(project.keep(sounds.map { sound in
                    part.clip.start + sound.lowerBound / part.clip.speed..<part.clip.start + sound.upperBound / part.clip.speed
                }, of: part.clip.id))
            }
        }
        selection = kept
    }

    /// The way of the faders for one or more recordings.
    struct RideQuestion: Identifiable {
        let id = UUID()
        let name: String
        var ride: Project.Ride
    }

    /// Listens how loud each phrase of a clip is, and of those that are
    /// selected with it.
    func askRide(for id: UUID, asking: Bool = true) {
        guard let (clips, name) = audioClips(around: id) else { return }
        let files = clips.compactMap { clip in clip.file.flatMap(project.file).map { (clip: clip, url: $0.url) } }
        tuning = (L("“%@” dinleniyor…", name), 0)
        Task { [opened = opened] in
            let report = tuningReport
            let heard = try? await Task.detached(priority: .userInitiated) { () -> [(clip: Project.Clip, sound: LevelRide)] in
                try files.enumerated().map { index, file in
                    let part = file.clip.heardPart
                    let sound = try LoadedSound(file.url, from: part.lowerBound, length: part.upperBound - part.lowerBound).ride
                    try report(Double(index + 1) / Double(files.count))
                    return (clip: file.clip, sound: sound)
                }
            }.value
            tuning = nil
            guard self.opened == opened, !job.isStopped else { return } // of another project
            guard let heard else {
                errorMessage = L("“%@” okunamadı.", name)
                return
            }
            guard let way = project.ride(heard) else {
                errorMessage = L("“%@” içinde eşitlenecek en az iki cümle duyulmadı.", name)
                return
            }
            if asking { askingRide = RideQuestion(name: name, ride: way) } else { ride(way) }
        }
    }

    /// Writes the way of the fader and shows it.
    func ride(_ ride: Project.Ride) {
        change { $0.apply(ride) }
        for track in ride.tracks { show(.volume, of: track.id) }
        showsAutomation = true
    }

    /// Lets the clips play backwards, each as a take beside the one that was
    /// recorded.
    func reverse(_ id: UUID) {
        guard let (clips, name) = audioClips(around: id) else { return }
        let folder = StemSplitter.shared.store.corrected
        let jobs = clips.compactMap { clip -> (clip: UUID, from: URL, part: Range<Double>, to: URL)? in
            guard let file = clip.file.flatMap(project.file), let part = project.mirror(of: clip.id) else { return nil }
            return (clip.id, file.url, part, folder.appending(path: "\(ProjectPackage.shortened(file.url.deletingPathExtension().lastPathComponent)) \(UUID().uuidString.prefix(8)).wav"))
        }
        tuning = (L("“%@” ters çevriliyor…", name), 0)
        let takes = project.takesHeard
        Task { [opened = opened] in
            defer { tuning = nil }
            let report = tuningReport
            do {
                try await Task.detached(priority: .userInitiated) {
                    for (index, job) in jobs.enumerated() {
                        var sound = try LoadedSound(job.from, from: job.part.lowerBound, length: job.part.upperBound - job.part.lowerBound)
                        sound.reverse()
                        try sound.write(to: job.to)
                        try report(Double(index + 1) / Double(jobs.count))
                    }
                }.value
                let lengths = jobs.map { engine.length(of: $0.to) }
                guard !lengths.contains(nil) else { throw CocoaError(.fileReadCorruptFile) }
                try await recordingEnds(in: opened, job: job)
                change { project in
                    for (index, job) in jobs.enumerated() {
                        project.addTake(Project.AudioFile(path: job.to.path, length: lengths[index] ?? 0), to: job.clip, startingAt: job.part.lowerBound, of: takes[job.clip])
                    }
                }
                selection = Set(jobs.map(\.clip)) // so that the keys choose between both
            } catch is CancellationError {
            } catch {
                fail(L("“%@” ters çevrilemedi.", name), error)
            }
        }
    }

    /// Turns a track with its instrument and its effects into one recording on
    /// a track below, and mutes the first one.
    func bounce(_ id: UUID) {
        guard !isWorking, !isRecording,
              let track = project.tracks.first(where: { $0.id == id }), !track.clips.isEmpty else { return NSSound.beep() }
        let folder = StemSplitter.shared.store.corrected
        let file = folder.appending(path: "\(track.name.replacingOccurrences(of: "/", with: "-").prefix(60)) \(UUID().uuidString.prefix(8)).wav")
        tuning = (L("“%@” sese çevriliyor…", track.name), 0)
        Task { [opened = opened] in
            defer { tuning = nil }
            do {
                try await finishStretching(job: job)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await Task.sleep(for: .seconds(0.1)) // so that the window says what takes a while
                try await recordingEnds(in: opened, job: job)
                try mix(project.soundOnly(of: id), to: file)
                guard let end = try await Task.detached(operation: { try SoundFile.end(of: file) }).value, let length = engine.length(of: file) else {
                    try? FileManager.default.removeItem(at: file)
                    errorMessage = L("“%@” kanalında ses duyulmadı.", track.name)
                    return
                }
                try await recordingEnds(in: opened, job: job)
                var clip: UUID?
                change { clip = $0.bounce(id, into: Project.AudioFile(path: file.path, length: length), end: end, name: L("%@ (ses)", track.name)) }
                if let clip { selection = [clip] }
            } catch is CancellationError {
            } catch {
                fail(L("“%@” sese çevrilemedi.", track.name), error)
            }
        }
    }

    /// Lets the engine play a recording of the track, so that its instrument
    /// and its effects need no computing any more, or takes that back.
    func toggleFrozen(_ id: UUID) {
        guard !isWorking, !isRecording,
              let track = project.tracks.first(where: { $0.id == id }) else { return NSSound.beep() }
        if track.frozen != nil { return change { $0.thaw(id) } }
        guard !track.clips.isEmpty else { return NSSound.beep() }
        Task { await freeze(id) }
    }

    /// False if the user has stopped it.
    @discardableResult
    private func freeze(_ id: UUID) async -> Bool {
        guard !isWorking, !isRecording,
              let track = project.tracks.first(where: { $0.id == id }), track.frozen == nil, !track.clips.isEmpty else {
            NSSound.beep()
            return true
        }
        if armed.contains(id) { toggleArmed(id) }
        let folder = StemSplitter.shared.store.corrected
        let file = folder.appending(path: "\(track.name.replacingOccurrences(of: "/", with: "-").prefix(60)) \(UUID().uuidString.prefix(8)).wav")
        tuning = (L("“%@” donduruluyor…", track.name), 0)
        let number = opened
        defer { tuning = nil }
        do {
            try await finishStretching(job: job)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try await Task.sleep(for: .seconds(0.1)) // so that the window says what takes a while
            try await recordingEnds(in: number, job: job)
            // Plug-ins may write their settings only when they are asked.
            project = engine.withEffectStates(project)
            try mix(project.soundOnly(of: id), to: file)
            guard let length = engine.length(of: file) else { throw CocoaError(.fileReadUnknown) }
            change { $0.freeze(id, into: Project.AudioFile(path: file.path, length: length)) }
        } catch is CancellationError {
            return false
        } catch {
            fail(L("“%@” dondurulamadı.", track.name), error)
        }
        return true
    }

    private func open(_ window: ProjectCommand.Window) {
        switch window {
        case .sheetMusic: showsScore = hasScore
        case .songSheet: showsSongSheet = hasSongSheet
        case .lyricVideo: showsVideo = !project.lyrics.isEmpty
        case .lyrics: StemSplitter.shared.askingLyrics = lyricsQuestion
        case .compare: ComparisonWindow.toggle(session: self)
        case .loudness: MeterWindow.toggle(session: self)
        case .tuner: TunerWindow.toggle(session: self)
        case .sounds: SoundWindow.toggle(session: self)
        case .export: exporting = true
        case .addVideo: chooseVideo()
        case .saveVideo: exportsFilm = project.video != nil
        case .cleanSpeech: askSpeech()
        case .otherProject: chooseOtherProject()
        case .remarks: RemarksWindow.show(session: self)
        }
    }

    struct ToneQuestion: Identifiable {
        let id = UUID()
        /// Of the other song.
        let name: String
        var match: ToneMatch
    }

    /// Asks for a song whose tone the project is to have.
    func chooseTone() {
        guard !isWorking, !isRecording else { return NSSound.beep() }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = L("Tınısını beğendiğiniz bir şarkı seçin")
        if panel.runModal() == .OK, let file = panel.url { askTone(like: file) }
    }

    /// Listens to the project as it sounds now and to the other song.
    func askTone(like other: URL, asking: Bool = true) {
        guard !isWorking, !isRecording, !project.heardTracks.isEmpty else { return NSSound.beep() }
        let name = other.deletingPathExtension().lastPathComponent
        let mix = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString).wav")
        tuning = (L("“%@” dinleniyor…", name), 0)
        Task { [opened = opened] in
            defer {
                tuning = nil
                try? FileManager.default.removeItem(at: mix)
            }
            let report = tuningReport
            do {
                guard let wanted = try await Task.detached(operation: { try ToneCurve.of(other) { try report($0 / 2) } }).value else {
                    errorMessage = L("“%@” içinde ses duyulmadı.", name)
                    return
                }
                try await finishStretching(job: job)
                try self.mix(to: mix)
                guard let match = try await Task.detached(operation: { () -> ToneMatch? in
                    try ToneCurve.of(mix) { try report(0.5 + $0 / 2) }.map { ToneMatch(own: $0, wanted: wanted) }
                }).value else {
                    errorMessage = L("Şarkı henüz boş.")
                    return
                }
                try await recordingEnds(in: opened, job: job)
                if asking { askingTone = ToneQuestion(name: name, match: match) } else { apply(match) }
            } catch is CancellationError {
            } catch {
                fail(L("“%@” okunamadı.", name), error)
            }
        }
    }

    /// Puts an equalizer behind the other effects of the master.
    func apply(_ match: ToneMatch) {
        var effect = Project.Effect(plugin: "Gumusay:eq", name: Plugin.name(ofBuiltIn: "Gumusay:eq") ?? "Equalizer")
        effect.state = match.settings.text
        change { $0.update(track: Project.masterID) { $0.effects.append(effect) } }
    }

    /// Says how far something is. Throws when the user has stopped it.
    var tuningReport: @Sendable (Double) throws -> Void {
        { [job] progress in
            try job.check()
            Task { @MainActor in if Session.shared.tuning != nil { Session.shared.tuning?.progress = progress } }
        }
    }

    var exportReport: @Sendable (Double) throws -> Void {
        { [job] progress in
            try job.check()
            Task { @MainActor in if Session.shared.exportProgress != nil { Session.shared.exportProgress = progress } }
        }
    }

    /// The track of what is selected or open, if that is only one.
    var trackInHand: UUID? {
        // What was clicked last counts: another clip can be selected while one
        // is open below.
        let clips = selection.isEmpty ? Set([editedClip].compactMap(\.self)) : selection
        if clips.isEmpty { return project.tracks.first { $0.id == chosenTrack }?.id }
        var found: UUID?
        for track in project.tracks where track.clips.contains(where: { clips.contains($0.id) }) {
            if found != nil { return nil }
            found = track.id
        }
        return found
    }

    /// Does what the assistant understood, as one step. What asks something
    /// waits until its window has closed.
    func carryOut(_ commands: [ProjectCommand]) {
        // A copy of a track takes the settings along that its plug-ins have now.
        let copies = commands.contains { if case .duplicate = $0 { true } else { false } }
        if commands.contains(where: \.changesProject) {
            let states = copies ? engine.withEffectStates(project) : nil
            change { project in
                if let states { project = states }
                for command in commands { project.apply(command) }
            }
        }
        for command in commands {
            switch command {
            case .practise(let speed): setPracticeSpeed(speed)
            case .metronome(let on): metronome = on
            default: break
            }
        }
        afterAssistant = commands.first(where: \.asks)
    }

    func goOnAfterAssistant() {
        let command = afterAssistant
        afterAssistant = nil
        switch command {
        case .play(let instrument, let style):
            guard var question = partQuestion else { return }
            question.wish = (instrument, style)
            StemSplitter.shared.askingPart = question
        case .balance: Task { await balanceTracks() }
        case .correctPitch(let track):
            // The one that is selected, or else the longest.
            let clips = audioClips(of: [track])
            if let clip = clips.first(where: { selection.contains($0.id) }) ?? clips.max(by: { $0.length < $1.length }) { askTuning(for: clip.id) }
        case .correctTiming(let tracks):
            let clips = audioClips(of: tracks)
            selection = Set(clips.map(\.id))
            if let first = clips.first { askTiming(for: first.id) }
        case .addHarmony(let track):
            let clips = audioClips(of: [track])
            selection = Set(clips.map(\.id))
            if let first = clips.first { askHarmony(for: first.id) }
        case .reduceNoise(let tracks):
            let clips = audioClips(of: tracks)
            selection = Set(clips.map(\.id))
            if let first = clips.first { askNoise(for: first.id) }
        case .removeSilence(let tracks):
            let clips = audioClips(of: tracks)
            selection = Set(clips.map(\.id))
            if let first = clips.first { askSilence(for: first.id) }
        case .toAudio(let track): bounce(track)
        case .matchTone: chooseTone()
        case .band(let style, let chords): askBand(style: style, chords: chords)
        case .freeze(let tracks): Task { for track in tracks { guard await freeze(track) else { return } } }
        case .open(let window): open(window)
        case .song(let form): askPlan(form: form)
        case .capture: capture()
        case .beatbox(let track): if let clip = audioClips(of: [track]).max(by: { $0.length < $1.length }) { askBeat(for: clip.id) }
        case .help(let words): HelpWindow.toggle(about: words)
        case .keepVersion(let name): _ = keepVersion(named: name)
        default: break
        }
    }

    /// Those that are heard.
    private func audioClips(of tracks: [UUID]) -> [Project.Clip] {
        project.tracks.filter { tracks.contains($0.id) }.flatMap(\.clips).filter { !$0.hasNotes && !$0.mute }
    }

    struct BalanceQuestion: Identifiable {
        let id = UUID()
        let balance: MixBalance
    }

    /// Listens to every track that is heard, and shows the mix that it would
    /// make of them.
    func balanceTracks() async {
        guard !isRecording, !isWorking else { return NSSound.beep() }
        balanceProgress = 0
        defer { balanceProgress = nil }
        let file = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try await finishStretching(job: job)
            var song = project, place = package
            let number = opened, tracks = song.heardTracks
            var heard: [MixBalance.Heard] = []
            for (index, track) in tracks.enumerated() {
                try await finishStretching(job: job)
                follow(&song, from: &place)
                try mix(song.beforeFader(track.id), to: file)
                heard.append(.init(track, sound: try await Task.detached { try SoundFile.listen(to: file) }.value))
                balanceProgress = Double(index + 1) / Double(tracks.count)
            }
            guard number == opened else { return }
            guard heard.contains(where: { !$0.isFixed }) else {
                errorMessage = L("Dengelenecek ses duyulmadı.")
                return
            }
            askingBalance = BalanceQuestion(balance: MixBalance(heard))
        } catch {
            fail(L("Kanallar dinlenemedi."), error)
        }
    }

    func apply(_ balance: MixBalance) { change { $0.apply(balance) } }

    /// Asks for a folder and writes a file of each track that is heard there.
    func exportTracks(as format: SoundFile.Format, part: Range<Double>? = nil) {
        guard !isRecording, !isWorking else { return NSSound.beep() }
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.message = L("Kanalların dosyaları için bir klasör seçin")
        panel.prompt = L("Dışa aktar")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        // In a folder of their own, so that nothing is replaced.
        let title = "\(name) – \(L("Kanallar"))"
        let place = (1...).lazy.map { folder.appending(path: $0 == 1 ? title : "\(title) \($0)") }.first { !FileManager.default.fileExists(atPath: $0.path) }!
        Task { await exportTracks(to: place, as: format, part: part) }
    }

    func exportTracks(to folder: URL, as format: SoundFile.Format, part: Range<Double>? = nil, showing: Bool = true) async {
        exportProgress = 0
        defer { exportProgress = nil }
        let mix = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: mix) }
        do {
            try await finishStretching(job: job)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var song = project, place = package
            let tracks = song.heardTracks
            var files: [URL] = []
            for (index, track) in tracks.enumerated() {
                try await finishStretching(job: job)
                follow(&song, from: &place)
                try self.mix(song.alone(track.id), to: mix)
                let file = folder.appending(path: "\(track.fileName(number: index + 1)).\(format.fileExtension)")
                let tags = song.tags(name: package?.name, track: track.name)
                _ = try await Task.detached { [job] in try SoundFile.export(mix, part: part, to: file, as: format, target: nil, tags: tags) { _ in try job.check() } }.value
                files.append(file)
                exportProgress = Double(index + 1) / Double(tracks.count)
            }
            if showing { NSWorkspace.shared.activateFileViewerSelecting(files) }
        } catch {
            fail(L("%@ dışa aktarılamadı.", folder.lastPathComponent), error)
        }
    }
}

extension DAWProject.Loss {
    var text: String {
        switch self {
        case .effects: L("efektler ve enstrümanlar")
        case .tempoChanges: L("tempo değişiklikleri")
        case .stretchedClips: L("içinde hızı değişen ses")
        case .files: L("bulunamayan ses dosyaları")
        }
    }
}

/// A song that was written, and how loud it became.
struct Exported: Identifiable {
    let id = UUID()
    let file: URL
    let target: Mastering.Target?
    let result: Mastering.Result
}

/// Copies a file into a folder of its own; nil if that fails.
private func copy(_ file: URL, into folder: URL) -> URL? {
    let folder = folder.appending(path: "Imported \(UUID().uuidString)")
    let name = ProjectPackage.shortened(file.deletingPathExtension().lastPathComponent)
    let copy = folder.appending(path: file.pathExtension.isEmpty ? name : "\(name).\(file.pathExtension)")
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
    } catch {
        try? FileManager.default.removeItem(at: folder)
        return nil
    }
}
