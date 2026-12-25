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
                LabeledContent {
                    Button(L("Düğmeler…")) {
                        KnobDesk.shared.ask()
                        NSApp.windows.first { $0.identifier?.rawValue == AppDelegate.mainWindow }?.makeKeyAndOrderFront(nil)
                    }
                } label: {
                    Text(L("MIDI klavyeleri"))
                    Text(session.keyboards.isEmpty ? L("Bağlı değil") : session.keyboards.joined(separator: ", "))
                }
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
                row(L("Sesten notaya (Basic Pitch)"), NoteModel.downloadSize, splitter.store.hasNoteModel, splitter.store.deleteNoteModel)
                row(L("Söz yazma (Whisper)"), LyricsModel.downloadSize, splitter.store.hasSomeOfLyricsModel, splitter.store.deleteLyricsModel)
                row(L("Parti yazma (ACE-Step 1.5)"), PartModel.downloadSize, splitter.store.hasSomeOfPartModel, splitter.store.deletePartModel)
                row(L("Asistan (Qwen3 4B)"), AssistantModel.downloadSize, splitter.store.hasSomeOfAssistantModel, splitter.store.deleteAssistantModel)
                Button(L("Ayrılmış stem'leri Finder'da göster")) { showStems() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 600)
        .onAppear(perform: refresh)
        .onReceive(splitter.$work) { _ in refresh() }
    }

    /// A model and the button that deletes it.
    private func row(_ title: String, _ size: Int64, _ isThere: Bool, _ delete: @escaping () throws -> Void) -> some View {
        LabeledContent {
            if isThere {
                Button(L("Sil")) {
                    remove(title, size, delete)
                }
                .disabled(splitter.work != nil)
            } else {
                Text(L("İndirilmedi"))
            }
        } label: {
            Text(title)
            Text(size.formatted(.byteCount(style: .file)))
        }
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
        remove(model.title, model.downloadSize) { try splitter.store.delete(model) }
    }

    private func remove(_ title: String, _ size: Int64, _ delete: () throws -> Void) {
        guard NSAlert.confirms(L("“%@” modeli silinsin mi?", title), L("Yeniden gerektiğinde %@ indirilir.", size.formatted(.byteCount(style: .file))), L("Sil")) else { return }
        do { try delete() } catch { NSAlert(error: error).runModal() }
        refresh()
    }

    private func showStems() {
        let folder = splitter.store.stems
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
