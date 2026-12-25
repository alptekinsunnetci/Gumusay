// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import Combine
import GumusayCore
import SwiftUI

/// The notes of a drum track below the arrangement: a row for each drum, and a
/// cell for each step.
struct BeatGridPanel: View {
    @EnvironmentObject private var session: Session
    let clip: Project.Clip
    let track: Project.Track
    let rows: [Drum.Row]
    @Binding var showsNotes: Bool
    @State private var step: BeatGrid.Step?
    /// For new notes while no other one says how much it swings.
    @State private var swing = 0.5

    private func grid(swing: Double) -> BeatGrid { session.project.beatGrid(for: clip, step: step ?? BeatGrid.likelyStep(of: clip.notes), swing: swing) }

    var body: some View {
        let straight = grid(swing: 0.5), now = BeatGrid.swing(of: clip.notes, on: straight) ?? swing
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(track.name).fontWeight(.medium).lineLimit(1)
                InstrumentMenu(track: track)
                Spacer()
                Menu(L("Hazır ritimler")) {
                    RhythmList(fits: { rhythm in session.project.tempoMap.parts.contains { rhythm.fits($0.tempo) } }) { rhythm in
                        (step, swing) = (rhythm.step, rhythm.swing)
                        session.fill(clip.id, with: rhythm)
                    }
                }
                .fixedSize()
                .help(L("Klibi bir ritimle doldur"))
                // Not for the pieces of a loop that was cut up.
                if let instrument = track.instrument, instrument.isDrums {
                    Menu(L("Geçiş")) { FillList(session: session, clip: clip.id, instrument: instrument) }
                        .fixedSize()
                        .help(L("Çalma çizgisinin ölçüsünü, o klipte değilse son ölçüyü bir geçişle bitir"))
                }
                Picker(L("Adım"), selection: Binding(get: { straight.step }, set: { step = $0 })) {
                    ForEach(BeatGrid.Step.allCases, id: \.self) { Text($0.name) }
                }
                .labelsHidden().fixedSize()
                .help(L("Izgaradaki iki kutunun arası"))
                if straight.step.canSwing {
                    Text("Swing").foregroundStyle(.secondary)
                    Slider(value: Binding(get: { now }, set: { value in
                        swing = value
                        let grid = grid(swing: value)
                        session.changeNotes(gesture: "swing") { grid.swung($0) }
                    }), in: BeatGrid.swings) { if !$0 { session.endGesture() } }
                        .frame(width: 80)
                        .named(L("Her ikinci adım gecikir: en solda düz, ortayı geçince üçleme gibi"))
                    Text(now, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
                }
                ShapeButton(clip: clip, forDrums: true)
                NotesToggle(showsNotes: $showsNotes)
                Button { session.edit(nil) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .named(L("Vuruş ızgarasını kapat"))
            }
            .controlSize(.small)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Theme.panel)
            BeatCells(session: session, clip: clip, track: track.id, rows: rows, grid: grid(swing: now))
        }
        .frame(height: PianoRollPanel.height)
    }
}

/// Changes between the grid and the piano roll, for tracks with drums.
struct NotesToggle: View {
    @Binding var showsNotes: Bool

    var body: some View {
        Picker(L("Notaların görünüşü"), selection: $showsNotes) {
            Image(systemName: "square.grid.3x3.fill").named(L("Vuruş ızgarası")).tag(false)
            Image(systemName: "pianokeys").named(L("Piano roll")).tag(true)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}

/// What a drummer plays to lead over to the next bar.
struct FillList: View {
    @ObservedObject var session: Session
    let clip: UUID
    let instrument: Project.Effect

    var body: some View {
        ForEach(DrumFill.all.filter { $0.suits(instrument) }) { fill in
            Button(fill.name) { session.add(fill, to: clip) }.disabled(session.isRecording)
        }
    }
}

/// The rhythms, with those for another signature below.
struct RhythmList: View {
    let fits: (Rhythm) -> Bool
    let choose: (Rhythm) -> Void

    var body: some View {
        let all = Rhythm.all
        ForEach(all.filter(fits)) { rhythm in Button(title(rhythm)) { choose(rhythm) } }
        let others = all.filter { !fits($0) }
        if !others.isEmpty {
            Divider()
            // They say why.
            ForEach(others) { Button(title($0)) {}.disabled(true) }
        }
    }

    private func title(_ rhythm: Rhythm) -> String { rhythm.signature == "4/4" || rhythm.name.contains(rhythm.signature) ? rhythm.name : "\(rhythm.name) · \(rhythm.signature)" }
}

private struct BeatCells: NSViewRepresentable {
    let session: Session
    let clip: Project.Clip
    let track: UUID
    let rows: [Drum.Row]
    let grid: BeatGrid

    func makeNSView(context: Context) -> BeatCellsView { BeatCellsView(session: session) }
    func updateNSView(_ view: BeatCellsView, context: Context) { view.show(clip, on: track, rows: rows, grid: grid) }
}

/// A click lets a drum sound in a cell or not, and a drag does the same to all
/// cells of the row that it passes. With ⌥ it changes how hard they are played.
final class BeatCellsView: NSView {
    private static let namesWidth = 124.0, rulerHeight = 18.0, rowHeight = 22.0
    private static let normal = 96, loud = 120, soft = 58

    private let session: Session
    private var clip = Project.Clip(notes: [], start: 0, length: 1)
    private var track = UUID()
    private var rows: [Drum.Row] = []
    private var grid: BeatGrid?
    /// The notes while the mouse is down.
    private var preview: [Note]?
    private var painting: (row: Int, velocity: Int?, last: Int)?
    private var sounding: Int?
    /// The cell that the arrow keys have reached.
    private var cursor: (row: Int, cell: Int)?
    private var elements: [DrawnElement] = []
    private var cellWidth = 24.0
    private var left = 0.0, top = 0.0 // how far it is scrolled
    private var shownOnce = false
    private let playhead = CALayer()
    private var following: AnyCancellable?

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
        setAccessibilityLabel(L("Vuruş ızgarası"))
        toolTip = L("Tıklayın veya sürükleyin. ⌥ ile tıklamak vuruşu sert, normal veya hafif yapar.")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: What is shown

    private var notes: [Note] { preview ?? clip.notes }
    private var area: CGRect {
        CGRect(x: Self.namesWidth, y: Self.rulerHeight, width: max(1, bounds.width - Self.namesWidth), height: max(1, bounds.height - Self.rulerHeight))
    }

    func show(_ clip: Project.Clip, on track: UUID, rows: [Drum.Row], grid: BeatGrid) {
        if clip.id != self.clip.id {
            (preview, painting, cursor, shownOnce) = (nil, nil, nil, false)
            stopSound()
        }
        let otherStep = self.grid?.step != grid.step
        if otherStep || self.rows.map(\.pitch) != rows.map(\.pitch) { (cursor, elements) = (nil, []) }
        (self.clip, self.track, self.rows, self.grid) = (clip, track, rows, grid)
        if !shownOnce || otherStep { showAll() }
        scroll(x: 0, y: 0)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if !shownOnce { showAll() }
        scroll(x: 0, y: 0)
    }

    /// The whole clip if its cells stay large enough for the mouse.
    private func showAll() {
        guard let grid, !grid.cells.isEmpty, bounds.width > Self.namesWidth else { return }
        shownOnce = true
        cellWidth = min(max(16, area.width / Double(grid.cells.count)), 48)
        (left, top) = (0, 0)
    }

    private func scroll(x: Double, y: Double) {
        left = min(max(0, left + x), max(0, Double(grid?.cells.count ?? 0) * cellWidth - area.width))
        top = min(max(0, top + y), max(0, Double(rows.count) * Self.rowHeight - area.height))
        needsDisplay = true
        movePlayhead(to: session.playback.position)
    }

    private func x(_ cell: Int) -> Double { area.minX + Double(cell) * cellWidth - left }
    private func y(_ row: Int) -> Double { area.minY + Double(row) * Self.rowHeight - top }

    private func movePlayhead(to position: Double) {
        guard let grid else { return }
        let time = session.project.tempoMap.quarters(at: position) - session.project.origin(of: clip)
        var place: Double?
        // The last cell that has begun, and how much of it is over.
        if let first = grid.cells.first, time >= first.start - 1e-6, position < clip.end {
            var cell = min(grid.cells.count - 1, Int((time - first.start) / grid.step.length) + 1)
            while cell > 0, grid.cells[cell].start > time + 1e-6 { cell -= 1 }
            let next = cell + 1 < grid.cells.count ? grid.cells[cell + 1].start : grid.cells[cell].start + grid.step.length
            place = Double(cell) + min(1, (time - grid.cells[cell].start) / (next - grid.cells[cell].start))
        }
        if let place, session.playback.isPlaying, painting == nil {
            // Turns the page when it leaves the window.
            let at = place * cellWidth - left
            if at > area.width || at < 0 {
                let page = min(max(0, place * cellWidth), max(0, Double(grid.cells.count) * cellWidth - area.width))
                if page != left { (left, needsDisplay) = (page, true) }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let x = area.minX + (place ?? 0) * cellWidth - left
        playhead.isHidden = place == nil || x < area.minX || x > bounds.width
        playhead.frame = CGRect(x: x, y: 0, width: 1, height: bounds.height)
        CATransaction.commit()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor(Theme.background).setFill()
        bounds.fill()
        guard let grid, !grid.cells.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        CGRect(x: area.minX, y: 0, width: area.width, height: bounds.height).clip()
        let visible = max(0, Int(left / cellWidth))..<min(grid.cells.count, Int((left + area.width) / cellWidth) + 1)
        for cell in visible where grid.cells[cell].bar != nil || cell == visible.lowerBound {
            if let bar = grid.cells[cell].bar { text(String(bar), at: CGPoint(x: x(cell) + 4, y: 3), size: 9.5, color: .secondaryLabelColor) }
        }
        NSGraphicsContext.saveGraphicsState()
        area.clip()
        var beat = grid.cells[..<visible.lowerBound].count(where: \.isBeat)
        var velocities: [Int: Int] = [:] // by row and cell
        let byPitch = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.pitch, $0) })
        for note in notes {
            guard let row = byPitch[note.pitch], let cell = grid.cell(at: note.start), visible.contains(cell) else { continue }
            let key = row * grid.cells.count + cell
            velocities[key] = max(velocities[key] ?? 0, note.velocity)
        }
        for cell in visible {
            if grid.cells[cell].isBeat { beat += 1 }
            for row in rows.indices where y(row) < bounds.maxY && y(row) + Self.rowHeight > area.minY {
                let frame = CGRect(x: x(cell), y: y(row), width: cellWidth, height: Self.rowHeight).insetBy(dx: 1.5, dy: 2)
                let shape = NSBezierPath(roundedRect: frame, xRadius: 3, yRadius: 3)
                NSColor.white.withAlphaComponent(beat % 2 == 1 ? 0.11 : 0.055).setFill()
                shape.fill()
                if let velocity = velocities[row * grid.cells.count + cell] {
                    // As high as it is loud.
                    let height = max(4, frame.height * Double(velocity) / 127)
                    let color = velocity > (Self.normal + Self.loud) / 2 ? NSColor(Theme.loop) : NSColor(Theme.silver)
                    color.withAlphaComponent(0.55 + 0.45 * Double(velocity) / 127).setFill()
                    NSBezierPath(roundedRect: CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), xRadius: 3, yRadius: 3).fill()
                }
            }
            if let cursor, cursor.cell == cell, window?.firstResponder === self {
                NSColor.white.setStroke()
                let frame = NSBezierPath(roundedRect: CGRect(x: x(cell), y: y(cursor.row), width: cellWidth, height: Self.rowHeight).insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
                frame.lineWidth = 1.5
                frame.stroke()
            }
            if grid.cells[cell].bar != nil {
                NSColor.white.withAlphaComponent(0.3).setFill()
                CGRect(x: x(cell), y: 0, width: 1, height: bounds.height).fill(using: .sourceOver)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.restoreGraphicsState()
        drawNames()
    }

    private func drawNames() {
        NSColor(Theme.panel).setFill()
        CGRect(x: 0, y: 0, width: Self.namesWidth, height: bounds.height).fill()
        NSGraphicsContext.saveGraphicsState()
        CGRect(x: 0, y: area.minY, width: Self.namesWidth, height: area.height).clip()
        for (row, drum) in rows.enumerated() {
            if sounding == drum.pitch {
                NSColor(Theme.loop).withAlphaComponent(0.35).setFill()
                CGRect(x: 0, y: y(row), width: Self.namesWidth, height: Self.rowHeight).fill(using: .sourceOver)
            }
            text(drum.name, at: CGPoint(x: 10, y: y(row) + 4), size: 11, color: .labelColor)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func text(_ string: String, at point: CGPoint, size: Double, color: NSColor) {
        (string as NSString).draw(at: point, withAttributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
    }

    // MARK: Mouse

    private func row(at y: Double) -> Int? {
        let row = Int(((y - area.minY + top) / Self.rowHeight).rounded(.down))
        return rows.indices.contains(row) ? row : nil
    }

    private func cell(at x: Double) -> Int? {
        let cell = Int(((x - area.minX + left) / cellWidth).rounded(.down))
        return grid?.cells.indices.contains(cell) == true ? cell : nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        cursor = nil
        if !session.selection.isEmpty { session.selection = [] } // so that the keys mean the notes
        let place = convert(event.locationInWindow, from: nil)
        guard place.y >= area.minY else {
            if let grid, let cell = cell(at: place.x), place.x >= area.minX {
                session.seek(session.project.tempoMap.seconds(at: session.project.origin(of: clip) + grid.cells[cell].start))
            }
            return
        }
        guard let row = row(at: place.y) else { return }
        guard place.x >= area.minX else { return play(rows[row].pitch, velocity: Self.normal) }
        guard let grid, let cell = cell(at: place.x) else { return }
        let velocity = velocity(after: velocity(row, cell), harder: event.modifierFlags.contains(.option))
        painting = (row, velocity, cell)
        preview = grid.set(clip.notes, cell: cell, pitch: rows[row].pitch, velocity: velocity)
        if let velocity { play(rows[row].pitch, velocity: velocity) }
        needsDisplay = true
    }

    /// How hard the drum is played there; nil if it is not.
    private func velocity(_ row: Int, _ cell: Int) -> Int? {
        guard let grid, rows.indices.contains(row), grid.cells.indices.contains(cell) else { return nil }
        return grid.notes(clip.notes, in: cell, pitch: rows[row].pitch).map(\.velocity).max()
    }

    /// What a click makes of it. nil takes the note away.
    private func velocity(after there: Int?, harder: Bool) -> Int? {
        guard harder else { return there == nil ? Self.normal : nil }
        return switch there {
        case nil: Self.loud
        case let old? where old > (Self.normal + Self.loud) / 2: Self.normal
        case let old? where old > (Self.normal + Self.soft) / 2: Self.soft
        default: Self.loud
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let grid, let (row, velocity, last) = painting, let cell = cell(at: max(area.minX, convert(event.locationInWindow, from: nil).x)), cell != last else { return }
        // A fast mouse leaves some out.
        for passed in min(cell, last)...max(cell, last) where passed != last {
            let pitch = rows[row].pitch, isThere = !grid.notes(notes, in: passed, pitch: pitch).isEmpty
            // Drawing notes leaves those alone that are there.
            if velocity == nil || !isThere || event.modifierFlags.contains(.option) {
                preview = grid.set(notes, cell: passed, pitch: pitch, velocity: velocity)
            }
        }
        painting?.last = cell
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        stopSound()
        if let preview, preview != clip.notes {
            clip.notes = preview // until the project comes back with it
            session.changeNotes { _ in preview }
        }
        (preview, painting) = (nil, nil)
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let factor = event.hasPreciseScrollingDeltas ? 1.0 : 10.0
        if event.modifierFlags.contains(.command) {
            zoom(by: exp(event.scrollingDeltaY * factor / 200), at: convert(event.locationInWindow, from: nil).x)
        } else {
            scroll(x: -event.scrollingDeltaX * factor, y: -event.scrollingDeltaY * factor)
        }
    }

    override func magnify(with event: NSEvent) { zoom(by: 1 + event.magnification, at: convert(event.locationInWindow, from: nil).x) }

    private func zoom(by factor: Double, at x: Double) {
        let cell = (x - area.minX + left) / cellWidth
        cellWidth = min(max(8, cellWidth * factor), 80)
        left = cell * cellWidth - (x - area.minX)
        scroll(x: 0, y: 0)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53 where cursor != nil: (cursor, needsDisplay) = (nil, true)
        case 53: session.escape()
        case 36, 76:
            guard let cursor else { return super.keyDown(with: event) }
            press(cursor.row, cursor.cell, harder: event.modifierFlags.contains(.option))
        case 123: go(rows: 0, cells: -1)
        case 124: go(rows: 0, cells: 1)
        case 125: go(rows: 1, cells: 0)
        case 126: go(rows: -1, cells: 0)
        default: super.keyDown(with: event)
        }
    }

    /// Whether Return belongs to a cell now.
    var hasCursor: Bool { cursor != nil }

    private func go(rows down: Int, cells right: Int) {
        guard let grid, !rows.isEmpty, !grid.cells.isEmpty else { return }
        if !session.selection.isEmpty { session.selection = [] }
        let new: (row: Int, cell: Int) = cursor.map { (row: min(max(0, $0.row + down), rows.count - 1), cell: min(max(0, $0.cell + right), grid.cells.count - 1)) } ?? (row: 0, cell: Int(left / cellWidth))
        cursor = new
        // So that it can be seen.
        let x = x(new.cell), y = y(new.row)
        scroll(x: min(0, x - area.minX) + max(0, x + cellWidth - bounds.width), y: min(0, y - area.minY) + max(0, y + Self.rowHeight - bounds.height))
        AccessibilityNotification.Announcement("\(name(new.row, new.cell)), \(velocity(new.row, new.cell) == nil ? L("Kapalı") : L("Açık"))").post()
    }

    private func press(_ row: Int, _ cell: Int, harder: Bool = false) {
        guard !session.isRecording else { return NSSound.beep() }
        guard let grid, rows.indices.contains(row), grid.cells.indices.contains(cell) else { return }
        let pitch = rows[row].pitch, velocity = velocity(after: velocity(row, cell), harder: harder)
        let new = grid.set(clip.notes, cell: cell, pitch: pitch, velocity: velocity)
        clip.notes = new // until the project comes back with it
        session.changeNotes { _ in new }
        if let velocity {
            play(pitch, velocity: velocity)
            Task {
                try? await Task.sleep(for: .seconds(0.2))
                stopSound()
            }
        }
        needsDisplay = true
    }

    // MARK: VoiceOver

    /// "Snare, bar 2, step 5"
    private func name(_ row: Int, _ cell: Int) -> String {
        guard let grid, rows.indices.contains(row), grid.cells.indices.contains(cell) else { return "" }
        let bar = grid.cells[...cell].last { $0.bar != nil }?.bar ?? 1
        return L("%@, ölçü %ld, adım %ld", rows[row].name, bar, grid.cells[cell].index + 1)
    }

    override func accessibilityChildren() -> [Any]? {
        guard let grid else { return [] }
        // They say what is there now, so they stay as long as the grid has its size.
        if elements.count != rows.count * grid.cells.count {
            elements = rows.indices.flatMap { row in grid.cells.indices.map { element(row, $0) } }
        }
        return elements
    }

    private func element(_ row: Int, _ cell: Int) -> DrawnElement {
        let element = DrawnElement()
        element.setAccessibilityParent(self)
        element.setAccessibilityRole(.checkBox)
        element.label = { [weak self] in self?.name(row, cell) ?? "" }
        element.value = { [weak self] in self?.velocity(row, cell) == nil ? 0 : 1 }
        element.place = { [weak self] in
            guard let self else { return .zero }
            return placeOnScreen(CGRect(x: x(cell), y: y(row), width: cellWidth, height: Self.rowHeight), in: area)
        }
        element.press = { [weak self] in self?.press(row, cell) }
        return element
    }

    // MARK: Sound

    private func play(_ pitch: Int, velocity: Int) {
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
