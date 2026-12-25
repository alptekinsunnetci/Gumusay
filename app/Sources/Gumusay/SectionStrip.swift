// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The sections of the song over the ruler. A click puts the playhead at the
/// beginning of one, dragging lets it begin elsewhere, and a double click asks
/// for its name.
struct SectionStrip: View {
    @EnvironmentObject private var session: Session
    let width: Double
    @State private var dragged: (id: UUID, time: Double)?

    var body: some View {
        let project = shown, scale = session.pointsPerSecond
        let names = project.sections.map(\.name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.25)
            ForEach(project.sections) { section in
                if let span = project.span(ofSection: section.id) {
                    let color = Theme.sections[(names.firstIndex(of: section.name) ?? 0) % Theme.sections.count]
                    Text(section.name).font(.caption2.weight(.semibold)).lineLimit(1).foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(width: max(2, (span.upperBound - span.lowerBound) * scale - 1), height: Theme.sectionHeight - 2, alignment: .leading)
                        .background(color, in: .rect(cornerRadius: 3))
                        .contentShape(Rectangle())
                        .gesture(drag(section))
                        .contextMenu { SectionItems(session: session) { section.id } }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { session.seek(section.start) }
                        .accessibilityAction(named: L("Adını değiştir…")) { session.renamingSection = section.id }
                        .offset(x: span.lowerBound * scale, y: 1)
                }
            }
        }
        .frame(width: width, height: Theme.sectionHeight, alignment: .topLeading)
        .clipped()
        .help(L("Bölümler: gitmek için tıklayın, başlangıcını değiştirmek için sürükleyin, adı için çift tıklayın"))
    }

    /// While one is dragged, as it will be.
    private var shown: Project {
        guard let dragged else { return session.project }
        var project = session.project
        project.moveSection(dragged.id, to: dragged.time)
        return project
    }

    private func drag(_ section: Project.Section) -> some Gesture {
        // Not in its own space, which moves along.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if dragged != nil || abs(value.translation.width) >= 3 {
                    dragged = (section.id, session.snapped(max(0, section.start + value.translation.width / session.pointsPerSecond)))
                }
            }
            .onEnded { _ in
                if let dragged {
                    session.moveSection(dragged.id, to: dragged.time)
                } else if NSApp.currentEvent?.clickCount == 2 {
                    session.renamingSection = section.id
                } else {
                    session.seek(section.start)
                }
                dragged = nil
            }
    }
}

/// What can be done with a section, in its menu and in that of the app.
struct SectionItems: View {
    @ObservedObject var session: Session
    var hasKeys = false
    /// nil where there is none.
    let section: () -> UUID?

    var body: some View {
        Menu(L("Bölümün adı")) {
            ForEach(Project.Section.names, id: \.self) { name in Button(name) { act { session.rename(section: $0, to: name) } } }
            Divider()
            Button(L("Başka…")) { act { session.renamingSection = $0 } }
        }
        Button(L("Bölümü döngüye al")) { act(session.loop(section:)) }
        Divider()
        Button(L("Bölümü çoğalt")) { act(session.duplicateSection) }
            .keyboardShortcut(hasKeys ? KeyboardShortcut("d", modifiers: [.command, .shift]) : nil)
        Button(L("Bölümü öne al")) { act { session.moveSection($0, later: false) } }
        Button(L("Bölümü arkaya al")) { act { session.moveSection($0, later: true) } }
        Button(L("Bölümü müziğiyle sil")) { act(session.cutSection) }
        Divider()
        Button(L("Yalnız işareti kaldır")) { act(session.removeSection) }
    }

    private func act(_ body: (UUID) -> Void) {
        if let id = section() { body(id) } else { NSSound.beep() }
    }
}

/// Asks for the name of a section.
struct SectionNaming: ViewModifier {
    @EnvironmentObject private var session: Session
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(L("Bölümün adı"), isPresented: Binding(
                get: { session.renamingSection != nil }, set: { if !$0 { session.renamingSection = nil } }
            )) {
                TextField(L("Bölümün adı"), text: $name)
                Button(L("Tamam")) { [id = session.renamingSection] in if let id { session.rename(section: id, to: name) } }
                Button(L("İptal"), role: .cancel) {}
            }
            .onChange(of: session.renamingSection) { _, id in
                if let section = id.flatMap(session.project.section) { name = section.name }
            }
    }
}
