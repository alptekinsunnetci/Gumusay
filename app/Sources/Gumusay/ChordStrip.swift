// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The chords of the song over the ruler. A click puts the playhead at the
/// beginning of one, dragging lets it begin elsewhere, and a double click asks
/// for its name.
struct ChordStrip: View {
    @EnvironmentObject private var session: Session
    let width: Double
    @State private var dragged: (id: UUID, time: Double)?

    var body: some View {
        let project = shown, scale = session.pointsPerSecond
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.15)
            ForEach(project.chordSpans) { span in
                block(span, named: span.chord.name(in: project.key), width: max(2, (span.end - span.start) * scale - 1))
                    .offset(x: span.start * scale, y: 1)
            }
        }
        .frame(width: width, height: Theme.chordHeight, alignment: .topLeading)
        .clipped()
        .help(L("Akorlar: gitmek için tıklayın, başlangıcını değiştirmek için sürükleyin, başka bir akor için çift tıklayın"))
    }

    private func block(_ span: Project.ChordSpan, named name: String, width: Double) -> some View {
        Text(name).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Theme.silver)
            .padding(.horizontal, 5)
            .frame(width: width, height: Theme.chordHeight - 2, alignment: .leading)
            .background(Theme.silver.opacity(0.13), in: .rect(cornerRadius: 3))
            .contentShape(Rectangle())
            .gesture(drag(span.mark))
            .contextMenu { ChordItems(session: session) { session.project.chordMark(span.id) } }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { session.seek(span.mark.start) }
            .accessibilityAction(named: L("Akoru değiştir…")) { session.askingChord = .init(time: span.mark.start, chord: span.mark) }
    }

    /// While one is dragged, as it will be.
    private var shown: Project {
        guard let dragged else { return session.project }
        var project = session.project
        project.moveChord(dragged.id, to: dragged.time)
        return project
    }

    private func drag(_ mark: Project.ChordMark) -> some Gesture {
        // Not in its own space, which moves along.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if dragged != nil || abs(value.translation.width) >= 3 {
                    dragged = (mark.id, session.snapped(max(0, mark.start + value.translation.width / session.pointsPerSecond)))
                }
            }
            .onEnded { _ in
                if let dragged {
                    session.moveChord(dragged.id, to: dragged.time)
                } else if NSApp.currentEvent?.clickCount == 2 {
                    session.askingChord = .init(time: mark.start, chord: mark)
                } else {
                    session.seek(mark.start)
                }
                dragged = nil
            }
    }
}

/// What can be done with a chord, in its menu and in that of the app.
struct ChordItems: View {
    @ObservedObject var session: Session
    /// nil where there is none.
    let mark: () -> Project.ChordMark?

    var body: some View {
        Button(L("Akoru değiştir…")) { act { mark, _ in session.askingChord = .init(time: mark.start, chord: mark) } }
        // What is mistaken for each other most often.
        Button(L("Majörü minör, minörü majör yap")) {
            act { mark, chord in session.setChord(Chord(root: chord.root, kind: chord.kind == .minor ? .major : .minor), of: mark.id) }
        }
        Button(L("Akoru sil")) { act { mark, _ in session.removeChord(mark.id) } }
    }

    private func act(_ body: (Project.ChordMark, Chord) -> Void) {
        if let mark = mark(), let chord = mark.chord { body(mark, chord) } else { NSSound.beep() }
    }
}

/// Asks for the name of a chord.
struct ChordNaming: ViewModifier {
    @EnvironmentObject private var session: Session
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(L("Akor"), isPresented: Binding(
                get: { session.askingChord != nil }, set: { if !$0 { session.askingChord = nil } }
            )) {
                TextField("C, F#m, Bb7", text: $name)
                Button(L("Tamam")) { [question = session.askingChord] in if let question { session.setChord(name, for: question) } }
                Button(L("İptal"), role: .cancel) {}
            }
            .onChange(of: session.askingChord?.time) { _, time in
                if time != nil { name = session.askingChord?.chord?.chord?.name(in: session.project.key) ?? "" }
            }
    }
}
