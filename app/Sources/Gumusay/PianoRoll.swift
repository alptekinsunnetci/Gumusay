// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import Combine
import GumusayCore
import SwiftUI

/// The notes of one clip, below the arrangement: in a grid with the names of
/// the drums, or in the piano roll.
struct NotesPanel: View {
    let clip: Project.Clip
    let track: Project.Track
    @AppStorage("drumsAsNotes") private var showsNotes = false

    var body: some View {
        if let rows = track.instrument.flatMap({ Drum.rows(of: $0, notes: clip.notes) }) {
            if showsNotes {
                PianoRollPanel(clip: clip, track: track, showsNotes: $showsNotes)
            } else {
                BeatGridPanel(clip: clip, track: track, rows: rows, showsNotes: $showsNotes).id(clip.id)
            }
        } else {
            PianoRollPanel(clip: clip, track: track)
        }
    }
}

struct PianoRollPanel: View {
    @EnvironmentObject private var session: Session
    let clip: Project.Clip
    let track: Project.Track
    /// For drums, which have another view as well.
    var showsNotes: Binding<Bool>?
    /// What the lane at the bottom shows; nil for how hard the notes are.
    @State private var lane: Control.Kind?
    static let height = 330.0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(track.name).fontWeight(.medium).lineLimit(1)
                InstrumentMenu(track: track)
                Spacer()
                if let lane, clip.controls.contains(where: { $0.kind == lane }) {
                    Button(L("Temizle")) { session.changeControls(clip.controls.filter { $0.kind != lane }) }
                        .help(L("Bu klipteki bütün hareketlerini sil"))
                }
                Picker(L("Alttaki şerit"), selection: $lane) {
                    Text(L("Vuruş gücü")).tag(Control.Kind?.none)
                    ForEach(kinds, id: \.self) { Text($0.name).tag(Control.Kind?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
                .help(L("Alttaki şeritte ne görünsün: vuruş gücü, pedal veya tekerlekler"))
                ShapeButton(clip: clip)
                Button(L("Izgaraya oturt")) { session.quantizeNotes() }
                    .disabled(session.selectedNotes.isEmpty)
                    .help(L("Seçili notaların başını en yakın çizgiye taşı (Q)"))
                if let showsNotes { NotesToggle(showsNotes: showsNotes) }
                Button { session.edit(nil) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .named(L("Piano roll'u kapat"))
            }
            .controlSize(.small)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Theme.panel)
            PianoRoll(session: session, clip: clip, track: track, map: session.project.tempoMap, grid: session.grid, selected: session.selectedNotes, lane: lane)
        }
        .frame(height: Self.height)
    }

    private var kinds: [Control.Kind] {
        let usual: [Control.Kind] = [.sustain, .bend, .modulation]
        return usual + Set(clip.controls.map(\.kind) + [lane].compactMap(\.self)).subtracting(usual).sorted { $0.rawValue < $1.rawValue }
    }
}

extension Control.Kind {
    var name: String {
        switch self {
        case .sustain: L("Pedal")
        case .bend: L("Pitch bend")
        case .modulation: L("Modülasyon")
        case .expression: L("Ekspresyon")
        default: "CC \(rawValue)"
        }
    }
}

private struct PianoRoll: NSViewRepresentable {
    let session: Session
    let clip: Project.Clip
    let track: Project.Track
    let map: TempoMap
    let grid: SnapGrid
    let selected: Set<UUID>
    let lane: Control.Kind?

    func makeNSView(context: Context) -> PianoRollView { PianoRollView(session: session) }
    func updateNSView(_ view: PianoRollView, context: Context) {
        view.show(clip, on: track.id, map: map, selected: selected, lane: lane)
    }
}

/// Double-click in the grid for a new note, drag notes and their ends, and
/// drag in the lane at the bottom for how hard they are played. The lane can
/// also show a pedal, where a drag presses it down, or a wheel, which is drawn
/// with the mouse; a double click lets go. Everything is
/// drawn where PianoRollLayout says, which also finds the note under the
/// mouse. Until the mouse is released, only the picture changes.
final class PianoRollView: NSView {
    private static let keysWidth = 58.0, rulerHeight = 18.0, velocityHeight = 54.0

    private let session: Session
    private var clip = Project.Clip(notes: [], start: 0, length: 1) { didSet { placed = nil } }
    /// The notes of the clip, to be found by VoiceOver.
    private var placed: [UUID: Note]?
    private var track = UUID()
    private var map = TempoMap(Tempo())
    private var selected: Set<UUID> = []
    /// The notes while something is dragged.
    private var preview: [Note]?
    private var previewControls: [Control]?
    private var lane: Control.Kind?
    private var drag: Drag?
    private var layout = PianoRollLayout(pointsPerQuarter: 60, rowHeight: 13, first: 0)
    private var top = 0.0 // how far it is scrolled down
    private var sounding: Int?
    /// How long the next new note is.
    private var newLength = 1.0
    private var shownOnce = false
    private var elements: [UUID: DrawnElement] = [:]
    private let playhead = CALayer()
    private var following: AnyCancellable?

    private enum Drag {
        case select(from: CGPoint, before: Set<UUID>, to: CGPoint)
        case move(Note, from: CGPoint)
        case lengthen(Note, from: CGPoint)
        case add(Note)
        case velocity(Set<UUID>, from: CGPoint)
        /// From here to where the mouse is the pedal is down. What was there
        /// before is in `without`.
        case press(from: Double, without: [Control])
        case turn(time: Double, value: Int)
        case keys
    }

    init(session: Session) {
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        playhead.backgroundColor = NSColor.white.cgColor
        playhead.zPosition = 1
        layer?.addSublayer(playhead)
        following = session.playback.$position.sink { [weak self] in self?.movePlayhead(to: $0) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(L("Piano roll"))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: What is shown

    private var notes: [Note] { preview ?? clip.notes }
    private var controls: [Control] { previewControls ?? clip.controls }
    /// The beginning and the end of the clip in the time of its notes.
    private var first = 0.0, last = 1.0
    /// Where that time begins, in quarter notes of the song.
    private var origin = 0.0
    private func tempo(at time: Double) -> Tempo { map.part(atQuarter: origin + time).tempo }
    /// The distance of the lines there; nil without a grid.
    private func step(at time: Double) -> Double? { session.noteStep(tempo(at: time)) }
    private var grid: CGRect {
        CGRect(x: Self.keysWidth, y: Self.rulerHeight, width: max(1, bounds.width - Self.keysWidth),
               height: max(1, bounds.height - Self.rulerHeight - Self.velocityHeight))
    }

    func show(_ clip: Project.Clip, on track: UUID, map: TempoMap, selected: Set<UUID>, lane: Control.Kind?) {
        let other = clip.id != self.clip.id
        (self.clip, self.track, self.map, self.selected, self.lane) = (clip, track, map, selected, lane)
        if drag == nil || other { previewControls = nil }
        let heard = session.project.heardQuarters(of: clip)
        (first, last, origin) = (heard.lowerBound, heard.upperBound, session.project.origin(of: clip))
        if other {
            (preview, drag, elements, shownOnce) = (nil, nil, [:], false)
            stopSound()
        }
        if !shownOnce, bounds.width > Self.keysWidth { showAll() }
        needsDisplay = true
        movePlayhead(to: session.playback.position)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if !shownOnce, size.width > Self.keysWidth, size.height > 0 { showAll() }
        scroll(x: 0, y: 0)
    }

    /// The whole clip, with its notes in the middle.
    private func showAll() {
        shownOnce = true
        layout.pointsPerQuarter = min(max(24, (grid.width - 20) / max(1, last - first)), 160)
        layout.first = first
        let pitches = clip.notes.map(\.pitch)
        let middle = ((pitches.min() ?? 54) + (pitches.max() ?? 66)) / 2
        top = layout.y(middle) - grid.height / 2
        newLength = step(at: first).map { max($0, 0.25) } ?? 1
        scroll(x: 0, y: 0)
    }

    private func scroll(x: Double, y: Double) {
        let tempo = tempo(at: last), room = 8 * tempo.bar / tempo.quarter
        layout.first = min(max(first - 1, layout.first + x / layout.pointsPerQuarter), max(first, last + room - grid.width / layout.pointsPerQuarter))
        top = min(max(0, top + y), max(0, layout.height - grid.height))
        needsDisplay = true
        movePlayhead(to: session.playback.position)
    }

    private func zoom(by factor: Double, at x: Double) {
        let time = layout.time(x - grid.minX)
        layout.pointsPerQuarter = min(max(8, layout.pointsPerQuarter * factor), 600)
        layout.first = time - (x - grid.minX) / layout.pointsPerQuarter
        scroll(x: 0, y: 0)
    }

    private func movePlayhead(to position: Double) {
        let x = grid.minX + layout.x(map.quarters(at: position) - origin)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playhead.isHidden = x < grid.minX || x > bounds.width
        playhead.frame = CGRect(x: x, y: 0, width: 1, height: bounds.height)
        CATransaction.commit()
    }

    /// From the view to the layout and back.
    private func inGrid(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - grid.minX, y: point.y - grid.minY + top) }
    private func frame(_ note: Note) -> CGRect { layout.frame(note).offsetBy(dx: grid.minX, dy: grid.minY - top) }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor(Theme.background).setFill()
        bounds.fill()
        NSGraphicsContext.saveGraphicsState()
        grid.union(CGRect(x: grid.minX, y: 0, width: grid.width, height: bounds.height)).clip()
        drawRows()
        drawLines()
        if let lane { draw(lane) } else { drawVelocities() }
        NSGraphicsContext.saveGraphicsState()
        grid.clip()
        for note in notes { draw(note) }
        if case .select(let from, _, let to) = drag {
            let area = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
                .offsetBy(dx: grid.minX, dy: grid.minY - top)
            NSColor(Theme.silver).withAlphaComponent(0.15).setFill()
            area.fill()
            NSColor(Theme.silver).setStroke()
            NSBezierPath(rect: area.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        // What is outside of the clip is not heard.
        NSColor.black.withAlphaComponent(0.45).setFill()
        let (from, to) = (grid.minX + layout.x(first), grid.minX + layout.x(last))
        if from > grid.minX { CGRect(x: grid.minX, y: 0, width: from - grid.minX, height: bounds.height).fill(using: .sourceOver) }
        if to < bounds.maxX { CGRect(x: to, y: 0, width: bounds.maxX - to, height: bounds.height).fill(using: .sourceOver) }
        NSGraphicsContext.restoreGraphicsState()
        drawKeys()
    }

    private var visiblePitches: ClosedRange<Int> { layout.pitch(top + grid.height)...layout.pitch(top) }

    private func drawRows() {
        for pitch in visiblePitches {
            let row = CGRect(x: grid.minX, y: grid.minY + layout.y(pitch) - top, width: grid.width, height: layout.rowHeight).intersection(grid)
            if !Note.isBlack(pitch) {
                NSColor.white.withAlphaComponent(0.045).setFill()
                row.fill(using: .sourceOver)
            }
            if pitch % 12 == 0 {
                NSColor.white.withAlphaComponent(0.12).setFill()
                CGRect(x: row.minX, y: row.maxY - 1, width: row.width, height: 1).fill(using: .sourceOver)
            }
        }
    }

    private func drawLines() {
        for part in map.parts { drawLines(of: part) }
        NSColor.white.withAlphaComponent(0.15).setFill()
        CGRect(x: grid.minX, y: grid.maxY, width: grid.width, height: 1).fill(using: .sourceOver)
        CGRect(x: grid.minX, y: grid.minY, width: grid.width, height: 1).fill(using: .sourceOver)
    }

    private func drawLines(of part: TempoMap.Part) {
        let bar = part.tempo.bar / part.tempo.quarter, beat = part.tempo.beat / part.tempo.quarter
        var step = session.noteStep(part.tempo) ?? beat
        while step * layout.pointsPerQuarter < 7 { step = step < beat ? beat : step < bar ? bar : step * 2 }
        let start = part.quarter - origin
        var line = ((layout.first - start) / step).rounded(.up)
        if part.bar > 0 { line = max(0, line) }
        let end = min(layout.time(grid.width), map.end(of: part).map { $0.quarter - origin - step * 0.01 } ?? .infinity)
        while start + line * step <= end {
            // From the beginning of the part.
            let time = line * step
            let x = grid.minX + layout.x(start + time)
            let isBar = abs((time / bar).rounded() * bar - time) < 1e-6, isBeat = abs((time / beat).rounded() * beat - time) < 1e-6
            NSColor.white.withAlphaComponent(isBar ? 0.28 : isBeat ? 0.13 : 0.06).setFill()
            CGRect(x: x, y: isBar ? 0 : grid.minY, width: 1, height: bounds.height).fill(using: .sourceOver)
            if isBar, time >= -1e-6 {
                text(String(part.bar + Int((time / bar).rounded()) + 1), at: CGPoint(x: x + 4, y: 3), size: 9.5, color: .secondaryLabelColor)
            }
            line += 1
        }
    }

    private func draw(_ note: Note) {
        let frame = frame(note)
        guard frame.intersects(grid) else { return }
        let chosen = selected.contains(note.id)
        let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5)
        let strength = 0.45 + 0.55 * Double(note.velocity) / 127
        (chosen ? NSColor(Theme.loop) : NSColor(Theme.silver)).withAlphaComponent(strength).setFill()
        shape.fill()
        (chosen ? NSColor.white : NSColor.black.withAlphaComponent(0.5)).setStroke()
        shape.stroke()
        if frame.width > 30, layout.rowHeight >= 12 {
            text(Note.name(of: note.pitch), at: CGPoint(x: frame.minX + 4, y: frame.minY), size: 9, color: .black)
        }
    }

    private func drawVelocities() {
        for note in notes {
            let x = frame(note).minX
            guard x >= grid.minX - 4, x <= grid.maxX else { continue }
            let height = (Self.velocityHeight - 8) * Double(note.velocity) / 127
            (selected.contains(note.id) ? NSColor(Theme.loop) : NSColor(Theme.silver)).withAlphaComponent(0.8).setFill()
            CGRect(x: x, y: bounds.maxY - height, width: 2, height: height).fill()
            NSBezierPath(ovalIn: CGRect(x: x - 2, y: bounds.maxY - height - 3, width: 6, height: 6)).fill()
        }
    }

    private static let laneHeight = velocityHeight - 8

    /// Where a value is in the lane, from its bottom.
    private func height(_ value: Int, of kind: Control.Kind) -> Double { Self.laneHeight * Double(value) / Double(kind.highest) }

    private func value(at y: Double, of kind: Control.Kind) -> Int {
        let value = Int(((bounds.maxY - y) / Self.laneHeight * Double(kind.highest)).rounded())
        // The wheel springs back to its middle.
        if kind == .bend, abs(value - kind.neutral) < 700 { return kind.neutral }
        return min(max(0, value), kind.highest)
    }

    private func draw(_ kind: Control.Kind) {
        let base = bounds.maxY - (kind == .bend ? height(kind.neutral, of: kind) : 0)
        if kind == .bend {
            NSColor.white.withAlphaComponent(0.15).setFill()
            CGRect(x: grid.minX, y: base, width: grid.width, height: 1).fill(using: .sourceOver)
        }
        NSColor(Theme.loop).withAlphaComponent(0.75).setFill()
        if kind.isPedal {
            for span in ControlEditing.spans(of: kind, in: controls) {
                let from = grid.minX + layout.x(span.lowerBound), to = min(bounds.maxX + 10, grid.minX + layout.x(min(span.upperBound, last)))
                guard to > grid.minX, from < bounds.maxX else { continue }
                NSBezierPath(roundedRect: CGRect(x: from, y: bounds.maxY - 26, width: max(2, to - from), height: 18), xRadius: 3, yRadius: 3).fill()
            }
            return
        }
        let mine = controls.filter { $0.kind == kind }
        for (index, control) in mine.enumerated() {
            let from = grid.minX + layout.x(control.time), to = grid.minX + layout.x(index + 1 < mine.count ? mine[index + 1].time : last)
            guard to > grid.minX, from < bounds.maxX else { continue }
            let y = bounds.maxY - height(control.value, of: kind)
            CGRect(x: from, y: min(y, base), width: max(1, to - from), height: max(1, abs(y - base))).fill(using: .sourceOver)
            CGRect(x: from, y: y - 1, width: max(1, to - from), height: 2).fill()
        }
    }

    private func drawKeys() {
        NSColor(Theme.panel).setFill()
        CGRect(x: 0, y: 0, width: Self.keysWidth, height: bounds.height).fill()
        text(lane?.name ?? L("Vuruş gücü"), at: CGPoint(x: 6, y: grid.maxY + 6), size: 9.5, color: .secondaryLabelColor)
        NSGraphicsContext.saveGraphicsState()
        CGRect(x: 0, y: grid.minY, width: Self.keysWidth, height: grid.height).clip()
        for pitch in visiblePitches {
            let key = CGRect(x: 0, y: grid.minY + layout.y(pitch) - top, width: Self.keysWidth - 1, height: layout.rowHeight)
            let black = Note.isBlack(pitch)
            (sounding == pitch ? NSColor(Theme.loop) : black ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.86, alpha: 1)).setFill()
            key.insetBy(dx: 0, dy: 0.5).fill()
            if pitch % 12 == 0 { text(Note.name(of: pitch), at: CGPoint(x: Self.keysWidth - 24, y: key.minY), size: 9, color: .darkGray) }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func text(_ string: String, at point: CGPoint, size: Double, color: NSColor) {
        (string as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let place = convert(event.locationInWindow, from: nil), point = inGrid(place)
        let adding = !event.modifierFlags.isDisjoint(with: [.shift, .command])
        if place.x < grid.minX {
            drag = .keys
            if grid.minY <= place.y, place.y < grid.maxY { play(layout.pitch(point.y)) }
        } else if place.y < grid.minY {
            session.seekSnapping(to: map.seconds(at: origin + layout.time(point.x)))
        } else if let lane, place.y >= grid.maxY {
            touch(lane, at: place, time: max(first, layout.time(point.x)), event)
        } else if place.y >= grid.maxY {
            guard let near = notes.min(by: { abs(layout.x($0.start) - point.x) < abs(layout.x($1.start) - point.x) }),
                  abs(layout.x(near.start) - point.x) < 12 else { return }
            if !selected.contains(near.id) { select([near.id]) }
            drag = .velocity(selected, from: place)
        } else if let (note, part) = layout.hit(notes, point) {
            if event.clickCount == 2, !adding { return remove(note) }
            if adding, selected.contains(note.id) {
                return select(selected.subtracting([note.id]))
            }
            if !selected.contains(note.id) { select(adding ? selected.union([note.id]) : [note.id]) }
            play(note.pitch, velocity: note.velocity)
            drag = part == .end ? .lengthen(note, from: point) : .move(note, from: point)
        } else if event.clickCount == 2 {
            add(at: point)
        } else {
            if !adding { select([]) }
            drag = .select(from: point, before: adding ? selected : [], to: point)
        }
    }

    private func touch(_ kind: Control.Kind, at place: CGPoint, time: Double, _ event: NSEvent) {
        if event.clickCount == 2 {
            previewControls = ControlEditing.removed(kind, at: time, in: clip.controls)
            drag = .keys // nothing more until the mouse is released
        } else if kind.isPedal {
            let near = 6 / layout.pointsPerQuarter
            if let span = ControlEditing.spans(of: kind, in: clip.controls).first(where: { min(abs($0.lowerBound - time), abs($0.upperBound - time)) < near }) {
                // One of its ends moves, and the other one stays.
                let without = ControlEditing.set(kind, kind.neutral, from: span.lowerBound, to: span.upperBound, in: clip.controls)
                drag = .press(from: abs(span.lowerBound - time) < near ? min(span.upperBound, last) : span.lowerBound, without: without)
            } else if !ControlEditing.spans(of: kind, in: clip.controls).contains(where: { $0.contains(time) }) {
                drag = .press(from: max(first, snapped(time, event)), without: clip.controls)
            }
        } else {
            let value = value(at: place.y, of: kind)
            previewControls = ControlEditing.drawn(kind, from: (time, value), to: (time, value), step: 1, in: clip.controls)
            drag = .turn(time: time, value: value)
        }
        needsDisplay = true
    }

    private func add(at point: CGPoint) {
        let time = layout.time(point.x)
        let start = max(first, step(at: time).map { map.line(nearQuarter: origin + time + $0 * 1e-6, step: $0, .down) - origin } ?? time)
        let note = Note(start: start, length: newLength, pitch: layout.pitch(point.y))
        preview = clip.notes + [note]
        select([note.id])
        play(note.pitch, velocity: note.velocity)
        drag = .add(note)
        needsDisplay = true
    }

    private func remove(_ note: Note) {
        (preview, drag) = (nil, nil)
        select([])
        session.changeNotes { notes in notes.filter { $0.id != note.id } }
    }

    /// The nearest line, or the time itself while ⌘ is held.
    private func snapped(_ time: Double, _ event: NSEvent) -> Double {
        guard let step = step(at: time), !event.modifierFlags.contains(.command) else { return time }
        return map.line(nearQuarter: origin + time, step: step) - origin
    }

    override func mouseDragged(with event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil), point = inGrid(place)
        switch drag {
        case .keys:
            if place.x < grid.minX, grid.minY <= place.y, place.y < grid.maxY, layout.pitch(point.y) != sounding { play(layout.pitch(point.y)) }
        case .press(let from, let without):
            guard let lane else { return }
            let time = max(first, snapped(layout.time(point.x), event))
            previewControls = ControlEditing.set(lane, lane.highest, from: min(from, time), to: max(from, time), in: without)
        case .turn(let time, let value):
            guard let lane else { return }
            let now = (time: max(first, layout.time(point.x)), value: self.value(at: place.y, of: lane))
            previewControls = ControlEditing.drawn(lane, from: (time, value), to: now, step: max(1.0 / 32, 2 / layout.pointsPerQuarter), in: controls)
            drag = .turn(time: now.time, value: now.value)
        case .select(let from, let before, _):
            drag = .select(from: from, before: before, to: point)
            let area = CGRect(x: min(from.x, point.x), y: min(from.y, point.y), width: max(1, abs(from.x - point.x)), height: max(1, abs(from.y - point.y)))
            select(before.union(layout.notes(clip.notes, in: area)))
        case .move(let note, let from):
            guard preview != nil || hypot(point.x - from.x, point.y - from.y) > 3 else { return }
            let sideways = (point.x - from.x) / layout.pointsPerQuarter
            // Not a hair to the side when it only goes up or down.
            let quarters = abs(point.x - from.x) < 4 ? 0 : snapped(note.start + sideways, event) - note.start
            preview = NoteEditing.moved(clip.notes, selected, by: quarters, semitones: layout.pitch(point.y) - note.pitch, first: first)
            if let now = preview?.first(where: { $0.id == note.id }), now.pitch != sounding { play(now.pitch, velocity: note.velocity) }
        case .lengthen(let note, let from):
            let end = snapped(note.end + (point.x - from.x) / layout.pointsPerQuarter, event)
            preview = NoteEditing.lengthened(clip.notes, selected, by: max(end, note.start + (step(at: note.start) ?? Note.shortest)) - note.end)
        case .add(let note):
            let end = snapped(layout.time(point.x), event)
            // Only a clear drag makes it longer or shorter than the last one.
            if abs(layout.x(end) - layout.x(note.start)) > 4, point.x > layout.x(note.start) + 4 {
                var note = note
                note.length = max(end - note.start, step(at: note.start) ?? Note.shortest)
                preview = clip.notes + [note]
            }
        case .velocity(let ids, let from):
            preview = NoteEditing.louder(clip.notes, ids, by: Int((from.y - place.y) / (Self.velocityHeight - 8) * 127))
        case nil: return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        stopSound()
        if let preview {
            if case .lengthen(let note, _) = drag { newLength = preview.first { $0.id == note.id }?.length ?? newLength }
            if case .add(let note) = drag { newLength = preview.first { $0.id == note.id }?.length ?? newLength }
            if preview != clip.notes {
                clip.notes = preview // until the project comes back with it
                session.changeNotes { _ in preview }
            }
        }
        (preview, drag) = (nil, nil)
        // It stays until the project comes back with it.
        if let new = previewControls, new != clip.controls { session.changeControls(new) } else { previewControls = nil }
        needsDisplay = true
    }

    private func select(_ ids: Set<UUID>) {
        selected = ids
        if session.selectedNotes != ids {
            if !session.selection.isEmpty { session.selection = [] }
            session.selectedNotes = ids
        }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        let place = convert(event.locationInWindow, from: nil)
        let atEnd = grid.contains(place) && layout.hit(notes, inGrid(place))?.part == .end
        (atEnd ? NSCursor.resizeLeftRight : place.y >= grid.maxY && place.x >= grid.minX ? (lane == nil ? .resizeUpDown : .crosshair) : .arrow).set()
    }

    override func scrollWheel(with event: NSEvent) {
        let factor = event.hasPreciseScrollingDeltas ? 1.0 : 10.0
        if event.modifierFlags.contains(.command) {
            zoom(by: exp(event.scrollingDeltaY * factor / 200), at: convert(event.locationInWindow, from: nil).x)
        } else {
            scroll(x: -event.scrollingDeltaX * factor, y: -event.scrollingDeltaY * factor)
        }
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, at: convert(event.locationInWindow, from: nil).x)
    }

    // MARK: Keys

    override func selectAll(_ sender: Any?) { select(Set(clip.notes.map(\.id))) }

    /// Goes to the note before or after the selected ones, or to the one that
    /// is nearest to the playhead.
    private func step(later: Bool) {
        let all = clip.notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }
        guard !all.isEmpty else { return NSSound.beep() }
        let places = all.indices.filter { selected.contains(all[$0].id) }
        let new: Int
        if let end = later ? places.last : places.first {
            new = min(max(0, end + (later ? 1 : -1)), all.count - 1)
        } else {
            let time = map.quarters(at: session.playback.position) - origin
            new = all.indices.min { abs(all[$0].start - time) < abs(all[$1].start - time) } ?? 0
        }
        select([all[new].id])
        let frame = frame(all[new])
        scroll(x: min(0, frame.minX - grid.minX - 20) + max(0, frame.maxX - grid.maxX + 20), y: min(0, frame.minY - grid.minY) + max(0, frame.maxY - grid.maxY))
        AccessibilityNotification.Announcement(name(of: all[new])).post()
    }

    // MARK: VoiceOver

    /// "C4, bar 2, beat 3"
    private func name(of note: Note) -> String {
        L("%@, konum %@", Note.name(of: note.pitch), map.position(map.seconds(at: origin + note.start)))
    }

    override func accessibilityChildren() -> [Any]? {
        clip.notes.sorted { ($0.start, $0.pitch) < ($1.start, $1.pitch) }.map { note -> DrawnElement in
            let element = elements[note.id] ?? DrawnElement()
            elements[note.id] = element
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.button)
            element.label = { [weak self] in self?.name(of: note) ?? "" }
            element.value = { L("vuruş gücü %ld", note.velocity) }
            element.setAccessibilitySelected(selected.contains(note.id))
            element.place = { [weak self] in
                guard let self else { return .zero }
                let notes = placed ?? Dictionary(clip.notes.map { ($0.id, $0) }) { first, _ in first }
                placed = notes
                return notes[note.id].map { self.placeOnScreen(self.frame($0), in: self.grid) } ?? .zero
            }
            element.press = { [weak self] in
                self?.window?.makeFirstResponder(self)
                self?.select([note.id])
            }
            return element
        }
    }

    override func keyDown(with event: NSEvent) {
        // Without a selected note the arrows find one, and with ⌥ the next one.
        if let key = event.specialKey, key == .leftArrow || key == .rightArrow, selected.isEmpty || event.modifierFlags.contains(.option) {
            return step(later: key == .rightArrow)
        }
        guard !selected.isEmpty, let key = event.specialKey else {
            if event.keyCode == 53 { session.escape() } else { super.keyDown(with: event) }
            return
        }
        let octave = event.modifierFlags.contains(.shift) ? 12 : 1
        let step = step(at: clip.notes.filter { selected.contains($0.id) }.map(\.start).min() ?? first) ?? 0.25
        switch key {
        case .upArrow: session.transposeNotes(by: octave)
        case .downArrow: session.transposeNotes(by: -octave)
        case .leftArrow, .rightArrow:
            let distance = key == .leftArrow ? -step : step
            session.changeNotes { NoteEditing.moved($0, selected, by: distance, semitones: 0, first: first) }
        default: super.keyDown(with: event)
        }
    }

    // MARK: Sound

    private func play(_ pitch: Int, velocity: Int = 100) {
        stopSound()
        sounding = pitch
        session.engine.playNote(pitch, velocity: velocity, on: track)
        needsDisplay = true
    }

    private func stopSound() {
        guard let pitch = sounding else { return }
        sounding = nil
        session.engine.playNote(pitch, velocity: 0, on: track)
        needsDisplay = true
    }
}

// MARK: - Instruments

/// The instruments, by maker; those of General MIDI in a menu of their own.
struct InstrumentList: View {
    let instruments: [Plugin]
    let choose: (Plugin) -> Void
    private static let general = "General MIDI/"

    var body: some View {
        let groups = Plugin.groups(instruments)
        ForEach(groups.first { $0.maker == "Gümüşay" }?.plugins ?? [], id: \.plugin, content: button)
        Divider()
        let general = groups.filter { $0.maker.hasPrefix(Self.general) }
        if !general.isEmpty {
            Menu("General MIDI") {
                ForEach(general, id: \.maker) { group in
                    Menu(String(group.maker.dropFirst(Self.general.count))) { ForEach(group.plugins, id: \.plugin, content: button) }
                }
            }
        }
        ForEach(groups.filter { $0.maker != "Gümüşay" && !$0.maker.hasPrefix(Self.general) }, id: \.maker) { group in
            Menu(group.maker.isEmpty ? L("Diğer") : group.maker) { ForEach(group.plugins, id: \.plugin, content: button) }
        }
    }

    private func button(_ entry: Plugin.Entry) -> some View { Button(entry.title) { choose(entry.plugin) } }
}

/// Shows the instrument of a track; a menu to choose another one or to open
/// its window.
struct InstrumentMenu: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track
    /// Shortens a long name instead of growing with it.
    var isNarrow = false

    var body: some View {
        if let instrument = track.instrument {
            Menu {
                // Those of macOS have no settings.
                if !instrument.plugin.hasPrefix("GM:") {
                    Button(Plugin.isOwn(instrument.plugin) ? L("Sesini ayarla…") : L("Penceresini aç")) { session.showEffect(instrument.id) }
                    Divider()
                }
                InstrumentList(instruments: session.instruments) { session.setInstrument($0, of: track.id) }
            } label: {
                Label(instrument.name, systemImage: "pianokeys").labelStyle(.titleAndIcon)
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: !isNarrow, vertical: true)
            .help(L("Enstrümanı değiştir"))
        }
    }
}
