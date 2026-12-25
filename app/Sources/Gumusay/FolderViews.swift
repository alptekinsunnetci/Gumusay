// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

extension Theme {
    static let folderHeight = 32.0
}

extension Session {
    /// The rows of the arrangement.
    var rows: TrackRows { TrackRows(project, track: trackHeight.points, folder: Theme.folderHeight) }

    /// The tracks that the menu puts into a folder: those of the selected
    /// clips, or the one in hand.
    var tracksForFolder: Set<UUID> {
        let selected = Set(project.tracks.filter { $0.clips.contains { selection.contains($0.id) } }.map(\.id))
        return selected.isEmpty ? Set([trackInHand].compactMap(\.self)) : selected
    }

    func addFolder(of tracks: Set<UUID>) {
        let names = Set(project.folders.map(\.name))
        let name = (1...).lazy.map { L("Klasör %ld", $0) }.first { !names.contains($0) }!
        var folder: UUID?
        change { folder = $0.addFolder(named: name, of: tracks) }
        if let folder { renamingFolder = folder }
    }

    /// With all tracks but the first, for the pictures.
    func addFolder(named name: String, isClosed: Bool) {
        change { project in
            guard let folder = project.addFolder(named: name, of: Set(project.tracks.dropFirst().map(\.id))) else { return }
            project.update(folder: folder) { $0.isClosed = isClosed }
        }
    }

    func put(track: UUID, into folder: UUID?) { change { $0.put(track: track, into: folder) } }
    func removeFolder(_ id: UUID) { change { $0.removeFolder(id) } }
    func moveRow(_ row: Int, to gap: Int) { change { $0.moveRow(row, to: gap) } }
    func toggleMute(folder id: UUID) { change(whileRecording: true) { $0.toggleMute(ofFolder: id) } }
    func toggleSolo(folder id: UUID) { change(whileRecording: true) { $0.toggleSolo(ofFolder: id) } }

    func rename(folder id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { change { $0.update(folder: id) { $0.name = name } } }
    }

    func selectClips(ofFolder id: UUID) { selection = Set(project.tracks[project.tracks(in: id)].flatMap(\.clips).map(\.id)) }
}

/// A row, which stays the same one when others come and go.
struct ShownRow: Identifiable {
    let id: UUID
    let index: Int
    let content: TrackRows.Row

    static func all(_ rows: TrackRows, in project: Project) -> [ShownRow] {
        rows.rows.enumerated().map { index, row in
            switch row {
            case .track(let track): ShownRow(id: project.tracks[track].id, index: index, content: row)
            case .folder(let id, _): ShownRow(id: id, index: index, content: row)
            }
        }
    }
}

/// The M and S of a folder, for all that is in it.
private struct FolderSwitches: View {
    @EnvironmentObject private var session: Session
    let folder: Project.Folder
    let tracks: Range<Int>

    var body: some View {
        let inside = session.project.tracks[tracks]
        SwitchButton(text: "M", on: inside.allSatisfy(\.mute), color: .orange, help: L("Klasörü sustur")) { session.toggleMute(folder: folder.id) }
        SwitchButton(text: "S", on: inside.allSatisfy(\.solo), color: .yellow, help: L("Yalnızca bu klasörü çal")) { session.toggleSolo(folder: folder.id) }
    }
}

/// Opens and closes it.
private struct FolderArrow: View {
    @EnvironmentObject private var session: Session
    let folder: Project.Folder

    var body: some View {
        Button { session.toggleFolder(folder.id) } label: {
            Image(systemName: "chevron.right").rotationEffect(.degrees(folder.isClosed ? 0 : 90)).frame(width: 14, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(folder.isClosed ? L("Klasörü aç") : L("Klasörü kapat"))
        .accessibilityLabel(folder.isClosed ? L("Klasörü aç") : L("Klasörü kapat"))
    }
}

struct FolderHeader: View {
    @EnvironmentObject private var session: Session
    let folder: Project.Folder
    let tracks: Range<Int>
    /// It is dragged this far from its place; nil at the end.
    let drag: (Double?) -> Void

    var body: some View {
        HStack(spacing: 5) {
            FolderArrow(folder: folder)
            Image(systemName: "folder.fill").foregroundStyle(Theme.loop.opacity(0.8)).accessibilityHidden(true)
            Text(folder.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            Text(verbatim: "\(tracks.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            FolderSwitches(folder: folder, tracks: tracks)
        }
        .padding(.horizontal, 8)
        .frame(height: Theme.folderHeight)
        .background(Theme.loop.opacity(0.07))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { session.renamingFolder = folder.id }
        .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .global).onChanged { drag($0.translation.height) }.onEnded { _ in drag(nil) })
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(folder.name)
        .contextMenu {
            Button(L("Adını değiştir…")) { session.renamingFolder = folder.id }
            Button(folder.isClosed ? L("Klasörü aç") : L("Klasörü kapat")) { session.toggleFolder(folder.id) }
            Button(L("İçindeki klipleri seç")) { session.selectClips(ofFolder: folder.id) }
            Divider()
            Button(L("Klasörü dağıt")) { session.removeFolder(folder.id) }
        }
    }
}

/// The row of a folder in the timeline: small, what its tracks have there.
struct FolderLane: View {
    @EnvironmentObject private var session: Session
    let folder: Project.Folder
    let tracks: Range<Int>
    let width: Double
    /// In points; what is outside of it is not drawn.
    let span: ClosedRange<Double>

    var body: some View {
        let inside = session.project.tracks[tracks], scale = session.pointsPerSecond
        let height = (Theme.folderHeight - 8) / Double(max(1, inside.count))
        let from = max(0, span.lowerBound), to = max(from, min(width, span.upperBound))
        Canvas { context, _ in
            for (row, track) in inside.enumerated() {
                for clip in track.clips where clip.end * scale > from && clip.start * scale < to {
                    let left = max(from, clip.start * scale), right = min(to, clip.end * scale)
                    let place = CGRect(x: left - from, y: 4 + Double(row) * height, width: max(1, right - left - 1), height: max(1, height - (height > 4 ? 1 : 0)))
                    context.fill(Path(place), with: .color(Theme.clip(track.shownColor, selected: true).opacity(track.mute || clip.mute ? 0.3 : 0.9)))
                }
            }
        }
        .frame(width: to - from)
        .offset(x: from)
        .frame(width: width, height: Theme.folderHeight, alignment: .leading)
        .background(Theme.loop.opacity(0.05))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { session.toggleFolder(folder.id) }
        .onTapGesture { session.selectClips(ofFolder: folder.id) }
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
        .help(L("Tıklayınca içindeki klipler seçilir, çift tıklayınca klasör açılır veya kapanır"))
        .accessibilityHidden(true)
    }
}

/// In the mixer, in front of its tracks.
struct FolderStrip: View {
    @EnvironmentObject private var session: Session
    let folder: Project.Folder
    let tracks: Range<Int>

    var body: some View {
        VStack(spacing: 6) {
            FolderArrow(folder: folder)
            Text(folder.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                .frame(width: 190)
                .rotationEffect(.degrees(-90))
                .frame(width: 20, height: 190)
            Text(verbatim: "\(tracks.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            FolderSwitches(folder: folder, tracks: tracks)
        }
        .padding(.vertical, 8)
        .frame(width: 32)
        .background(Theme.loop.opacity(0.07))
        .overlay(alignment: .trailing) { Theme.line.frame(width: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(folder.name)
    }
}

/// What the menu of a track has about folders.
struct FolderItems: View {
    @EnvironmentObject private var session: Session
    let track: Project.Track

    var body: some View {
        Menu(L("Klasör")) {
            Button(L("Yeni klasör")) { session.addFolder(of: [track.id]) }
            ForEach(session.project.folders.filter { $0.id != track.folder }) { folder in
                Button(folder.name) { session.put(track: track.id, into: folder.id) }
            }
            if track.folder != nil {
                Divider()
                Button(L("Klasörden çıkar")) { session.put(track: track.id, into: nil) }
            }
        }
    }
}

/// The window for the name of a folder.
struct FolderNaming: ViewModifier {
    @EnvironmentObject private var session: Session
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .alert(L("Klasörün adı"), isPresented: Binding(get: { session.renamingFolder != nil }, set: { if !$0 { session.renamingFolder = nil } })) {
                TextField(L("Klasörün adı"), text: $name)
                Button(L("Tamam")) { [id = session.renamingFolder] in if let id { session.rename(folder: id, to: name) } }
                Button(L("İptal"), role: .cancel) {}
            }
            .onChange(of: session.renamingFolder) { _, id in
                if let folder = id.flatMap({ session.project.folder($0) }) { name = folder.name }
            }
    }
}
