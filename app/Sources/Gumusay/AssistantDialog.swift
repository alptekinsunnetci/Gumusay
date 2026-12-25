// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

struct AssistantQuestion: Identifiable {
    let id = UUID()
    var request = ""
}

/// Takes a request in the user's own words, shows what the assistant
/// understood, and does it if the user agrees.
struct AssistantDialog: View {
    @EnvironmentObject private var session: Session
    @ObservedObject private var splitter = StemSplitter.shared
    @Environment(\.dismiss) private var dismiss
    @State private var request: String
    /// The request that the plan is for.
    @State private var asked: String

    init(question: AssistantQuestion) {
        _request = State(initialValue: question.request)
        _asked = State(initialValue: question.request)
    }

    private var plan: Assistant.Plan? { request == asked ? splitter.plan : nil }
    private var canApply: Bool { plan.map { !$0.commands.isEmpty } ?? false }

    var body: some View {
        let downloaded = splitter.store.hasAssistantModel
        let missing = downloaded ? 0 : AssistantModel.downloadSize + 1_000_000_000 - (splitter.store.freeSpace ?? .max / 2)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Ne yapayım?")).font(.headline)
            TextField(L("Ne yapayım?"), text: $request, prompt: Text(L("Nakaratı bir kez daha çal, bası biraz kıs")), axis: .vertical)
                .labelsHidden().lineLimit(2...4)
                .disabled(splitter.work != nil)
            if let work = splitter.work {
                progress(work)
            } else if let plan {
                PlanView(plan: plan, project: session.project)
            } else {
                Text(L("Düzey, yön, susturma, solo, efekt, kanal adı, tempo, ton, makam, bölümler, döngü, açılarak başlama ve kısılarak bitme için söyleyebilirsiniz. Notaların çalınışını değiştirebilir, kanalları dengeletebilir, yeni bir parti, ikinci ses veya eşlik eden bir orkestra isteyebilir, perdeyi, zamanlamayı ve gürültüyü düzelttirebilir, notaları veya sözleri açtırabilirsiniz. “Vokal sıcak duyulsun” gibi bir tını isteyebilir, kanalları klasöre toplatabilir, döngüden şarkı kurdurabilir, davula geçiş çaldırabilir, şarkıya not düşebilir, bir şeyin nasıl yapıldığını sorabilirsiniz. Önce ne anladığını gösterir; siz onaylamadan bir şey değişmez."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !downloaded, splitter.work == nil {
                ModelNotice(size: AssistantModel.downloadSize, author: AssistantModel.author, license: AssistantModel.license,
                            source: AssistantModel.source, licenseSource: AssistantModel.licenseSource)
            }
            if missing > 0 {
                Label(L("Diskte yeterli yer yok: %@ daha gerekiyor.", missing.formatted(.byteCount(style: .file))), systemImage: "exclamationmark.triangle")
            }
            Text(L("İsteğiniz bu Mac'te okunur; hiçbir yere gönderilmez."))
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(canApply ? L("Uygula") : downloaded ? L("Sor") : L("İndir ve sor")) {
                    if canApply, let plan {
                        session.carryOut(plan.commands)
                        dismiss()
                    } else {
                        asked = request
                        splitter.ask(request, download: !downloaded)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(splitter.work != nil || missing > 0 || request.allSatisfy(\.isWhitespace) || session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onDisappear {
            splitter.forgetPlan()
            // Nothing else can be at work while this window is open.
            if splitter.work != nil { splitter.cancel() }
        }
    }

    @ViewBuilder private func progress(_ work: StemSplitter.Work) -> some View {
        if case .downloading(let fraction) = work.progress {
            ProgressView(value: fraction) { Text(L("Model indiriliyor…")) }
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(work.title)
            }
        }
    }
}

private struct PlanView: View {
    let plan: Assistant.Plan
    let project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(plan.lines(in: project).enumerated()), id: \.offset) { Label($1, systemImage: "checkmark.circle") }
            ForEach(plan.problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}
