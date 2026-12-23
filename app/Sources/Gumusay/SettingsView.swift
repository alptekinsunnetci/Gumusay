// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var updater: Updater
    @ObservedObject private var splitter = StemSplitter.shared
    @State private var downloaded: Set<StemModel> = []

    var body: some View {
        Form {
            Section(L("Güncelleme")) {
                Toggle(L("Yeni sürümleri günde bir kez denetle"), isOn: $updater.automaticChecks)
                LabeledContent(L("Sürüm"), value: "\(AppInfo.version) (\(AppInfo.build))")
                Button(L("Güncellemeleri denetle…")) { updater.checkNow() }
            }
            Section(L("Stem modelleri")) {
                ForEach(StemModel.allCases) { model in
                    LabeledContent {
                        if downloaded.contains(model) {
                            Button(L("Sil")) { delete(model) }.disabled(splitter.work != nil)
                        } else {
                            Text(L("İndirilmedi"))
                        }
                    } label: {
                        Text(model.title)
                        Text(model.downloadSize.formatted(.byteCount(style: .file)))
                    }
                }
                Button(L("Ayrılmış stem'leri Finder'da göster")) { showStems() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 440)
        .onAppear(perform: refresh)
        .onReceive(splitter.$work) { _ in refresh() }
    }

    private func refresh() {
        downloaded = Set(StemModel.allCases.filter(splitter.store.isDownloaded))
    }

    private func delete(_ model: StemModel) {
        do {
            try splitter.store.delete(model)
        } catch {
            Session.shared.errorMessage = error.localizedDescription
        }
        refresh()
    }

    private func showStems() {
        let folder = splitter.store.stems
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
