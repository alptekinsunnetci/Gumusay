// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import GumusayEngine
import SwiftUI

/// Does what the knobs, faders and buttons of a MIDI controller are linked to,
/// and learns new links.
@MainActor
final class KnobDesk: ObservableObject {
    static let shared = KnobDesk()

    enum Goal: Hashable {
        /// Only in this project.
        case target(KnobLink.Target)
        case place(KnobMap.Place)
    }

    /// The window is open, perhaps for one strip of the mixer.
    struct Question: Identifiable {
        let id = UUID()
        var strip: UUID?
        var target: KnobLink.Target?
    }

    struct Move: Equatable {
        let knob: Knob
        let value: Int
    }

    @Published var question: Question?
    /// The next knob that moves gets this.
    @Published var learning: Goal?
    /// What moved last, while the window is open.
    @Published private(set) var last: Move?
    @Published private(set) var map = KnobMap() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(map), forKey: "knobs") }
    }
    /// Whether a knob first has to come past the value that a setting has.
    @Published var waits = UserDefaults.standard.object(forKey: "knobsWait") as? Bool ?? true {
        didSet { UserDefaults.standard.set(waits, forKey: "knobsWait") }
    }

    private var pickup = KnobPickup()
    private var pressed: Set<Knob> = []
    private var ending: Task<Void, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: "knobs"), let known = try? JSONDecoder().decode(KnobMap.self, from: data) { map = known }
    }

    func ask(strip: UUID? = nil, target: KnobLink.Target? = nil) {
        let target = target ?? strip.map { .volume($0) }
        last = nil
        learning = target.map { .target($0) }
        question = Question(strip: strip, target: target)
    }

    func clear(_ place: KnobMap.Place) { map.clear(place) }

    func move(_ knob: Knob, to value: Int, in session: Session) {
        let press = value >= 64 && pressed.insert(knob).inserted
        if value < 64 { pressed.remove(knob) }
        if question != nil { last = Move(knob: knob, value: value) }
        if question != nil, let learning {
            guard knob.canBeLinked else { return }
            switch learning {
            case .target(let target):
                session.link(knob, to: target)
                self.learning = nil
            case .place(let place):
                map.add(knob, to: place)
                // Of these there are several, until the user has enough.
                if place != .levels, place != .pans { self.learning = nil }
            }
            return
        }
        let position = Knob.position(of: value)
        if let target = session.project.target(of: knob) {
            act(on: target, knob, position, press, session)
        } else if let (place, index) = map.place(of: knob) {
            let track = session.project.tracks.indices.contains(index) ? session.project.tracks[index].id : nil
            switch place {
            case .levels: if let track { act(on: .volume(track), knob, position, press, session) }
            case .pans: if let track { act(on: .pan(track), knob, position, press, session) }
            case .master: act(on: .volume(Project.masterID), knob, position, press, session)
            case .button(let button): if press { self.press(button, session) }
            }
        }
    }

    /// For the pictures and tests: "21=100,22=40" links these knobs to what
    /// the first track has, one after the other, and moves them there.
    func show(_ moves: String, in session: Session) {
        guard let track = session.project.tracks.first else { return }
        let moves = moves.split(separator: ",").compactMap { move -> Move? in
            let numbers = move.split(separator: "=").compactMap { Int($0) }
            return numbers.count == 2 ? Move(knob: Knob(channel: 1, number: numbers[0]), value: numbers[1]) : nil
        }
        for (move, target) in zip(moves, session.knobTargets(of: track)) { session.link(move.knob, to: target.target) }
        for number in 80..<84 { map.add(Knob(channel: 1, number: number), to: .levels) }
        map.add(Knob(channel: 1, number: 90), to: .button(.play))
        question = Question(strip: track.id, target: .volume(track.id))
        waits = false
        for move in moves { self.move(move.knob, to: move.value, in: session) }
        waits = true
    }

    private func press(_ button: KnobMap.Button, _ session: Session) {
        switch button {
        case .play: session.togglePlay()
        case .record: session.toggleRecording()
        case .start: session.seek(0)
        case .loop: session.toggleLoop()
        case .metronome: session.metronome.toggle()
        }
    }

    private func act(on target: KnobLink.Target, _ knob: Knob, _ position: Double, _ press: Bool, _ session: Session) {
        func takes(_ now: Double) -> Bool { !waits || pickup.takes(knob, at: position, now: now) }
        /// What automation moves is not moved by hand, unless that is written.
        func automated(_ id: UUID, _ target: Automation.Target) -> (isFree: Bool, value: Double?) {
            guard let automation = session.project.strips.first(where: { $0.id == id })?.automation(of: target) else { return (true, nil) }
            return (session.canWrite, automation.value(at: session.playback.position))
        }
        switch target {
        case .volume(let id):
            let (isFree, value) = automated(id, .volume)
            guard isFree, let now = value.map({ FaderScale.position(of: Automation.level($0)) }) ?? session.project.position(of: target), takes(now) else { return }
            session.setVolume(FaderScale.level(at: position), of: id)
        case .pan(let id):
            let (isFree, value) = automated(id, .pan)
            guard isFree, let now = value ?? session.project.position(of: target), takes(now) else { return }
            session.setPan(position * 2 - 1, of: id)
        case .send(let id, let bus):
            guard let now = session.project.position(of: target), takes(now) else { return }
            session.setSend(FaderScale.level(at: position), from: id, to: bus)
        case .mute(let id): if press { session.toggleMute(id) }
        case .solo(let id): if press { session.toggleSolo(id) }
        case .effect(let id, let parameter):
            guard let strip = session.project.strips.first(where: { $0.chain.contains { $0.id == id } }) else { return }
            let (isFree, value) = automated(strip.id, .effect(id, parameter: parameter))
            guard isFree else { return }
            if let setting = session.engine.settings(of: id).first(where: { $0.id == parameter }) {
                // One of a few is not between two values.
                guard !setting.choices.isEmpty || takes(value ?? setting.value) else { return }
                session.set(setting, to: position, of: id)
            } else if let now = session.engine.value(of: parameter, in: id) {
                guard takes(value ?? now) else { return }
                _ = session.write(position, of: parameter, in: id)
                session.engine.setValue(position, of: parameter, in: id)
            }
        }
        // A turn is one step for undo, up to a rest.
        ending?.cancel()
        ending = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { session.endGesture() }
        }
    }
}

/// Opens the window for one setting, from the menu of its slider.
struct KnobItem: View {
    let session: Session
    let target: KnobLink.Target

    var body: some View {
        Button(session.project.knob(for: target).map { L("MIDI düğmesi: %@…", $0.name) } ?? L("MIDI düğmesine bağla…")) { KnobDesk.shared.ask(target: target) }
    }
}

/// Which knobs of a MIDI controller do what.
struct KnobsDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var desk = KnobDesk.shared
    @State private var target: KnobLink.Target?
    let question: KnobDesk.Question

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L("MIDI denetleyici")).font(.headline)
                Spacer()
                Text(state).font(.callout.monospacedDigit()).foregroundStyle(session.keyboards.isEmpty ? .orange : .secondary)
            }
            if question.target != nil || question.strip != nil { asked }
            Form {
                Section {
                    row(.levels, L("Kanalların düzeyleri, sırayla"))
                    row(.pans, L("Kanalların yönleri, sırayla"))
                    row(.master, L("Ana çıkışın düzeyi"))
                    ForEach(KnobMap.Button.allCases, id: \.self) { row(.button($0), name(of: $0)) }
                } header: {
                    Text(L("Her projede"))
                }
                Section {
                    let links = session.project.shownKnobs
                    ForEach(links, id: \.target) { link in
                        LabeledContent(session.name(of: link.target)) {
                            Text(link.knob.name).monospacedDigit()
                            Button(L("Bağı kaldır"), systemImage: "xmark.circle.fill") { session.link(nil, to: link.target) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    if links.isEmpty {
                        Text(L("Mikserde bir kanala, efekt penceresinde bir ayara sağ tıklayıp “MIDI düğmesine bağla…” deyin."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L("Yalnızca bu projede"))
                }
                Toggle(isOn: $desk.waits) {
                    Text(L("Ses sıçramasın"))
                    Text(L("Düğme, ayarın o anki değerine gelene kadar bekler."))
                }
            }
            .formStyle(.grouped)
            .frame(height: 380)
            HStack {
                Spacer()
                Button(L("Bitti")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .closes(withEscape: { dismiss() })
        .onAppear { target = question.target }
        .onDisappear { desk.learning = nil }
    }

    private var state: String {
        if let last = desk.last { return L("%@ oynadı: %ld", last.knob.name, last.value) }
        return session.keyboards.isEmpty ? L("Bağlı MIDI aygıtı yok") : session.keyboards.joined(separator: ", ")
    }

    /// The setting for which the window was opened.
    private var asked: some View {
        HStack(spacing: 10) {
            if let strip = session.project.strips.first(where: { $0.id == question.strip }) {
                Text(strip.id == Project.masterID ? L("Ana çıkış") : strip.name).lineLimit(1)
                Picker(L("Ayar"), selection: Binding(get: { target }, set: { choose($0) })) {
                    ForEach(session.knobTargets(of: strip), id: \.target) { Text($0.name).tag(KnobLink.Target?.some($0.target)) }
                }
                .labelsHidden()
            } else if let target {
                Text(session.name(of: target)).lineLimit(1)
            }
            Spacer()
            if let target {
                if desk.learning == .target(target) {
                    Text(L("Şimdi düğmeyi çevirin")).foregroundStyle(Theme.loop)
                } else {
                    Text(session.project.knob(for: target)?.name ?? L("Bağlı değil")).monospacedDigit()
                    Button(L("Değiştir")) { desk.learning = .target(target) }
                }
            }
        }
        .padding(10)
        .background(.white.opacity(0.06), in: .rect(cornerRadius: 8))
    }

    private func choose(_ new: KnobLink.Target?) {
        target = new
        desk.learning = new.flatMap { session.project.knob(for: $0) == nil ? .target($0) : nil }
    }

    private func row(_ place: KnobMap.Place, _ title: String) -> some View {
        let knobs = desk.map.knobs(at: place), learns = desk.learning == .place(place)
        return LabeledContent {
            if learns {
                Text(L("Şimdi oynatın")).foregroundStyle(Theme.loop)
                Button(L("Bitti")) { desk.learning = nil }
            } else {
                if !knobs.isEmpty {
                    Button(L("Bağı kaldır"), systemImage: "xmark.circle.fill") { desk.clear(place) }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                Button(knobs.isEmpty || place == .levels || place == .pans ? L("Öğret") : L("Değiştir")) { desk.learning = .place(place) }
            }
        } label: {
            Text(title)
            if !knobs.isEmpty { Text(knobs.map(\.name).joined(separator: " · ")).monospacedDigit() }
        }
    }

    private func name(of button: KnobMap.Button) -> String {
        switch button {
        case .play: L("Çal / Durdur")
        case .record: L("Kayda başla")
        case .start: L("Başa dön")
        case .loop: L("Döngü")
        case .metronome: L("Metronom")
        }
    }
}

extension Session {
    /// Everything of a strip that a knob can move.
    func knobTargets(of strip: Project.Track) -> [(name: String, target: KnobLink.Target)] {
        var found: [(String, KnobLink.Target)] = [(L("Ses düzeyi"), .volume(strip.id)), (L("Sol / sağ"), .pan(strip.id))]
        if strip.id != Project.masterID { found.append((L("Sustur"), .mute(strip.id))) }
        if project.tracks.contains(where: { $0.id == strip.id }) {
            found.append((L("Yalnızca bunu çal"), .solo(strip.id)))
            found += project.buses.map { (L("%@ bus'ına gönderim", $0.name), .send(strip.id, to: $0.id)) }
        }
        for effect in strip.chain {
            let own = Plugin.isOwn(effect.plugin)
            let settings = own ? engine.settings(of: effect.id).map { ($0.id, $0.name) } : engine.parameters(of: effect.id).prefix(300).map { ($0.id, $0.name) }
            found += settings.map { ("\(effect.name) · \($0.1)", .effect(effect.id, parameter: $0.0)) }
        }
        return found
    }

    /// "Vocals: Level".
    func name(of target: KnobLink.Target) -> String {
        let strip = project.strips.first { strip in
            switch target {
            case .volume(let id), .pan(let id), .send(let id, _), .mute(let id), .solo(let id): strip.id == id
            case .effect(let id, _): strip.chain.contains { $0.id == id }
            }
        }
        guard let strip else { return "" }
        let name = knobTargets(of: strip).first { $0.target == target }?.name ?? ""
        return "\(strip.id == Project.masterID ? L("Ana çıkış") : strip.name): \(name)"
    }
}
