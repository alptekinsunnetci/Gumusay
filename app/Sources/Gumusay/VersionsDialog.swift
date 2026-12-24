// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// The earlier states of the project: names the present one, and goes back to
/// another.
struct VersionsDialog: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    let package: ProjectPackage
    @State private var versions: [ProjectVersion]?
    @State private var selected: ProjectVersion.ID?
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("“%@” projesinin eski hâlleri", package.name)).font(.headline).lineLimit(1)
            HStack {
                TextField(L("Bu hâlin adı, örneğin “Müzisyenlere giden”"), text: $name).onSubmit(keep)
                Button(L("Adıyla sakla"), action: keep).disabled(named.isEmpty || session.isRecording)
            }
            if let versions {
                List(versions, selection: $selected) { version in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(version.name ?? version.date.formatted(date: .complete, time: .shortened)).fontWeight(version.name == nil ? .regular : .semibold)
                            if version.name != nil { Text(version.date, format: .dateTime.day().month().year().hour().minute()).font(.callout).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text(L("%ld kanal, %@", version.tracks, Timecode.rulerText(version.length, step: 1))).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .contextMenu { Button(L("Bu hâli sil"), role: .destructive) { remove(version) } }
                }
                .frame(height: 260)
                .overlay {
                    if versions.isEmpty { Text(L("Projeyi kaydettikçe eski hâlleri burada birikir.")).foregroundStyle(.secondary) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).frame(height: 260)
            }
            Text(L("Gümüşay kaydettiğiniz hâlleri projenin içinde saklar: son günün hepsini, sonra her günün ve her ayın son hâlini. Ad verdikleriniz siz silene kadar kalır. Geri dönmek ⌘Z ile geri alınabilir; kaydedene kadar dosya değişmez."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("Sil")) { if let version = chosen { remove(version) } }.disabled(chosen == nil)
                Spacer()
                Button(L("Kapat")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Bu hâline dön")) {
                    if let version = chosen, session.goBack(to: version) { dismiss() }
                }
                .disabled(chosen == nil || session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 520)
        .task { await load() }
    }

    private var named: String { name.trimmingCharacters(in: .whitespaces) }
    private var chosen: ProjectVersion? { versions?.first { $0.id == selected } }

    private func load() async { versions = await Task.detached { [package] in package.versions() }.value }

    private func keep() {
        guard !named.isEmpty, session.keepVersion(named: named) else { return }
        name = ""
        Task { await load() }
    }

    private func remove(_ version: ProjectVersion) {
        try? package.remove(version)
        versions?.removeAll { $0.id == version.id }
    }
}
