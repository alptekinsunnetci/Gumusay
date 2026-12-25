// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The window with what is to be remembered about the song: a click on the
/// place of a comment goes there.
@MainActor
enum RemarksWindow {
    private static let panel = SidePanel()

    static func toggle(session: Session) {
        panel.toggle(L("Notlar"), at: { NSPoint(x: $0.maxX - $1.width - 24, y: $0.maxY - 130) }, resizes: true, left: { session.endRemarks() }) {
            RemarksPanel(session: session, playback: session.playback)
        }
    }

    static func show(session: Session) { if !panel.isOpen { toggle(session: session) } }
}

private struct RemarksPanel: View {
    @ObservedObject var session: Session
    @ObservedObject var playback: Session.Playback
    @State private var text = ""
    @State private var isHere = true
    /// Where the song was when somebody began to write.
    @State private var begun: Double?
    @FocusState private var written: Written?

    private enum Written: Hashable { case new, old(UUID) }

    /// While the song plays, the place goes on; the comment does not.
    private var place: Double { playback.isPlaying ? begun ?? playback.position : playback.position }

    var body: some View {
        let remarks = session.project.remarks
        VStack(spacing: 0) {
            if remarks.isEmpty {
                Text(L("Şarkının bir yerine veya bütününe not düşün: “burada gitar girsin” gibi. Notlar projeyle birlikte gider, arkadaşınız da görür."))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(remarks) { row($0) } }.padding(.vertical, 6)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                TextField(L("Yeni not"), text: $text, axis: .vertical).lineLimit(1...4).focused($written, equals: .new).onSubmit(add)
                HStack {
                    Picker(L("Yeri"), selection: $isHere) {
                        Text(L("Çalma çizgisi: %@", session.project.tempoMap.position(place))).monospacedDigit().tag(true)
                        Text(L("Bütün şarkı")).tag(false)
                    }
                    .labelsHidden().fixedSize()
                    Spacer()
                    Button(L("Ekle"), action: add).disabled(text.allSatisfy(\.isWhitespace))
                }
            }
            .padding(10)
        }
        .textFieldStyle(.roundedBorder)
        .frame(minWidth: 320, idealWidth: 360, maxWidth: .infinity, minHeight: 240, idealHeight: 380, maxHeight: .infinity)
        .background(Theme.panel)
        .onChange(of: text.isEmpty) { begun = text.isEmpty ? nil : playback.position }
        .onChange(of: written) { old, new in
            session.isWritingRemark = new != nil
            if case .old(let id)? = old { session.endRemark(id) }
        }
    }

    private func add() {
        session.addRemark(text, at: isHere ? place : nil)
        text = ""
        written = nil // the keys play the song again
    }

    private func row(_ remark: Project.Remark) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle(L("Tamamlandı"), isOn: Binding { remark.isDone } set: { session.finish(remark: remark.id, $0) })
                .labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 2) {
                if let start = remark.start {
                    Button { session.seek(start) } label: { Text(verbatim: session.project.tempoMap.position(start)).monospacedDigit() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(Theme.loop).help(L("Oraya git"))
                } else {
                    Text(L("Bütün şarkı")).font(.caption).foregroundStyle(.secondary)
                }
                TextField(L("Not"), text: Binding { remark.text } set: { session.write($0, in: remark.id) }, axis: .vertical)
                    .textFieldStyle(.plain).focused($written, equals: .old(remark.id))
                    .strikethrough(remark.isDone).foregroundStyle(remark.isDone ? .secondary : .primary)
            }
            Button { session.removeRemark(remark.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Notu sil")).accessibilityLabel(L("Notu sil"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .contextMenu {
            Button(L("Çalma çizgisine taşı")) { session.move(remark: remark.id, to: playback.position) }
            Button(L("Bütün şarkıyla ilgili olsun")) { session.move(remark: remark.id, to: nil) }.disabled(remark.start == nil)
        }
    }
}

/// Where the comments are, over the loop. A click goes to one and opens the
/// window.
struct RemarkMarks: View {
    @EnvironmentObject private var session: Session

    var body: some View {
        ForEach(session.project.remarks.filter { $0.start != nil && !$0.isDone }) { remark in
            Button {
                session.seek(remark.start ?? 0)
                RemarksWindow.show(session: session)
            } label: {
                Image(systemName: "text.bubble.fill").font(.system(size: 10)).foregroundStyle(Theme.silver)
                    .frame(width: 16, height: Theme.loopHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(remark.text)
            .accessibilityLabel(remark.text)
            .offset(x: (remark.start ?? 0) * session.pointsPerSecond)
        }
    }
}
