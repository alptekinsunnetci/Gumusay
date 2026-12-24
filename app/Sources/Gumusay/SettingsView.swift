// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import GumusayEngine
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var updater: Updater
    @ObservedObject private var splitter = StemSplitter.shared
    @ObservedObject private var session = Session.shared
    @State private var downloaded: Set<StemModel> = []

    var body: some View {
        Form {
            Section(L("Ses aygıtları")) {
                devices(L("Çıkış"), .output)
                devices(L("Giriş"), .input)
                let size = session.engine.bufferSize
                if size > 0 {
                    Picker(selection: Binding(get: { size }, set: { session.setBufferSize($0) })) {
                        ForEach(Array(Set(session.engine.bufferSizes + [size])).sorted(), id: \.self) { Text(L("%ld örnek", $0)).tag($0) }
                    } label: {
                        Text(L("Ses arabelleği"))
                        Text(session.inputChannels > 0 ? L("Girişten çıkışa %.1f ms. Küçüğü kendinizi daha erken duyurur, büyüğü Mac'i daha az yorar.", session.engine.latency * 1000)
                            : L("Küçüğü çalarken kendinizi daha erken duyurur, büyüğü Mac'i daha az yorar."))
                    }
                    .disabled(session.isRecording)
                }
                LabeledContent(L("MIDI klavyeleri"), value: session.keyboards.isEmpty ? L("Bağlı değil") : session.keyboards.joined(separator: ", "))
            }
            Section(L("Eklentiler")) {
                LabeledContent(L("Bulunan efekt ve enstrümanlar"), value: session.plugins.count.formatted())
                let failed = session.engine.failedPlugins
                if session.pluginsLeft == 0, !failed.isEmpty {
                    LabeledContent(L("Açılamayanlar")) {
                        Text(failed.map { URL(filePath: $0).deletingPathExtension().lastPathComponent }.joined(separator: "\n"))
                            .multilineTextAlignment(.trailing)
                            .help(failed.joined(separator: "\n"))
                    }
                }
                if session.pluginsLeft > 0 {
                    Text(L("Eklentiler taranıyor: %ld kaldı", session.pluginsLeft)).foregroundStyle(.secondary)
                } else {
                    Button(L("Eklentileri yeniden tara")) { session.scanPlugins(again: true) }.disabled(session.isRecording)
                }
            }
            Section(L("Güncelleme")) {
                Toggle(L("Yeni sürümleri günde bir kez denetle"), isOn: $updater.automaticChecks)
                LabeledContent(L("Sürüm"), value: "\(AppInfo.version) (\(AppInfo.build))")
                Button(L("Güncellemeleri denetle…")) { updater.checkNow() }
            }
            Section(L("Yapay zekâ modelleri")) {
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
                LabeledContent {
                    if splitter.store.hasNoteModel {
                        Button(L("Sil")) {
                            do { try splitter.store.deleteNoteModel() } catch { NSAlert(error: error).runModal() }
                            refresh()
                        }
                        .disabled(splitter.work != nil)
                    } else {
                        Text(L("İndirilmedi"))
                    }
                } label: {
                    Text(L("Sesten notaya (Basic Pitch)"))
                    Text(NoteModel.downloadSize.formatted(.byteCount(style: .file)))
                }
                LabeledContent {
                    if splitter.store.hasSomeOfPartModel {
                        Button(L("Sil")) {
                            do { try splitter.store.deletePartModel() } catch { NSAlert(error: error).runModal() }
                            refresh()
                        }
                        .disabled(splitter.work != nil)
                    } else {
                        Text(L("İndirilmedi"))
                    }
                } label: {
                    Text(L("Parti yazma (ACE-Step 1.5)"))
                    Text(PartModel.downloadSize.formatted(.byteCount(style: .file)))
                }
                LabeledContent {
                    if splitter.store.hasSomeOfAssistantModel {
                        Button(L("Sil")) {
                            do { try splitter.store.deleteAssistantModel() } catch { NSAlert(error: error).runModal() }
                            refresh()
                        }
                        .disabled(splitter.work != nil)
                    } else {
                        Text(L("İndirilmedi"))
                    }
                } label: {
                    Text(L("Asistan (Qwen3 4B)"))
                    Text(AssistantModel.downloadSize.formatted(.byteCount(style: .file)))
                }
                Button(L("Ayrılmış stem'leri Finder'da göster")) { showStems() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 600)
        .onAppear(perform: refresh)
        .onReceive(splitter.$work) { _ in refresh() }
    }

    private func devices(_ title: String, _ direction: AudioEngine.Direction) -> some View {
        Picker(title, selection: Binding(
            get: { session.device(direction) },
            set: { name in Task { await session.choose(direction, name) } }
        )) {
            ForEach(session.engine.devices(direction), id: \.self) { Text($0).tag($0) }
        }
        .disabled(session.isRecording)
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
