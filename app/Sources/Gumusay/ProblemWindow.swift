// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// Helps to say what went wrong. It shows every word of the report and sends
/// nothing by itself.
struct ProblemView: View {
    @State private var report: ProblemReport
    @State private var whatHappened = ""
    @State private var withCrash = true
    @State private var isCopied = false

    init() { _report = State(initialValue: Session.shared.problemReport) }

    private var text: String {
        var report = report
        if !withCrash { report.crash = nil }
        return report.text(whatHappened: whatHappened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Ne oldu?")).font(.headline)
            Text(L("Ne yaptığınızı, ne beklediğinizi ve ne olduğunu yazın. Türkçe veya İngilizce olabilir."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $whatHappened)
                .font(.body).frame(height: 90)
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line) }
                .accessibilityLabel(L("Ne oldu?"))
            if let crash = report.crash {
                Toggle(L("Çökme kaydını ekle: %@", crash.date.formatted(date: .abbreviated, time: .shortened)), isOn: $withCrash)
            }
            Text(L("Rapor")).font(.headline)
            ScrollView {
                Text(text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            .frame(height: 170)
            .background(Theme.panel)
            Text(L("Gümüşay kendiliğinden hiçbir şey göndermez. GitHub'daki raporu herkes okuyabilir ve göndermek için bir GitHub hesabı gerekir. Proje, kanal ve dosya adları raporda yoktur; sizin yazdıklarınız olduğu gibi gider."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !ProblemReport.fits(text, title: title, in: AppInfo.sourceURL) {
                Text(L("Bu rapor bir bağlantı için çok uzun, GitHub'da sonu eksik kalır. Bütünü panoya kopyalanır; orada metnin yerine yapıştırın.")).font(.callout).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(isCopied ? L("Kopyalandı") : L("Raporu kopyala")) { copy() }
                Button(L("GitHub'da aç…")) {
                    // The address has no room for a long one.
                    copy()
                    NSWorkspace.shared.open(ProblemReport.issue(in: AppInfo.sourceURL, title: title, text: text))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(whatHappened.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onChange(of: text) { isCopied = false }
    }

    /// The first line, if it is not a whole story.
    private var title: String {
        let line = whatHappened.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 80 ? line.prefix(79) + "…" : line
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        isCopied = true
    }
}

@MainActor
enum ProblemWindow {
    private static let panel = SidePanel()

    static func toggle() {
        panel.toggle(L("Sorun bildir"), at: { NSPoint(x: $0.midX - $1.width / 2, y: $0.maxY - 50) }) { ProblemView() }
    }
}

extension Session {
    var problemReport: ProblemReport {
        var report = ProblemReport()
        let system = ProcessInfo.processInfo.operatingSystemVersion
        report.version = AppInfo.version
        report.system = "\(system.majorVersion).\(system.minorVersion)" + (system.patchVersion > 0 ? ".\(system.patchVersion)" : "")
        report.machine = Self.machine
        report.memory = Int(ProcessInfo.processInfo.physicalMemory >> 30)
        report.language = Bundle.main.preferredLocalizations.first ?? "?"
        (report.project, report.plugins) = (project.counted, project.foreignPlugins(of: plugins))
        report.crash = .last(in: URL.libraryDirectory.appending(path: "Logs/DiagnosticReports"))
        return report
    }

    /// Such as "Mac14,2".
    private static var machine: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var name = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &name, &size, nil, 0) == 0 else { return "?" }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}
