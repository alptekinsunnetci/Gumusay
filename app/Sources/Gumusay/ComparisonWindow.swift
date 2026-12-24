// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI
import UniformTypeIdentifiers

/// Changes between the mix and a song that one likes, at the same loudness.
@MainActor
enum ComparisonWindow {
    private static let panel = SidePanel()

    static func toggle(session: Session) {
        if panel.isOpen { return close() }
        guard session.comparison != nil else { return session.chooseComparison() }
        open(session: session)
    }

    static func open(session: Session) {
        if panel.isOpen { return }
        panel.toggle(L("Referans şarkı"), at: { frame, _ in NSPoint(x: frame.minX + 270, y: frame.maxY - 130) }, closed: { session.comparison?.isHeard = false }) {
            ComparisonPanel(session: session, playback: session.playback)
        }
    }

    static func close() { if panel.isOpen { panel.toggle("", at: { _, _ in .zero }) { EmptyView() } } }
}

extension Session {
    func chooseComparison() {
        let open = NSOpenPanel()
        open.allowedContentTypes = [.audio]
        open.message = L("Miksinizi karşılaştırmak istediğiniz bir şarkı seçin")
        if open.runModal() == .OK, let file = open.url { compare(with: file) }
    }

    func compare(with file: URL) {
        guard let length = engine.length(of: file), length > 1 else { return errorMessage = L("“%@” okunamadı.", file.lastPathComponent) }
        comparison = Comparison(path: file.path, length: length)
        ComparisonWindow.open(session: self)
        measureComparison()
    }

    /// Changes from the mix to the song and back.
    func toggleComparison() {
        guard comparison != nil else { return chooseComparison() }
        guard !isRecording else { return NSSound.beep() }
        comparison?.isHeard.toggle()
        ComparisonWindow.open(session: self)
    }

    /// Finds out how loud the song and the mix are now.
    func measureComparison() {
        guard let wanted = comparison, !isRecording, exportProgress == nil, balanceProgress == nil, !isMeasuring else { return NSSound.beep() }
        isMeasuring = true
        let mix = FileManager.default.temporaryDirectory.appending(path: "gumusay-\(UUID().uuidString).wav")
        Task {
            defer {
                isMeasuring = false
                try? FileManager.default.removeItem(at: mix)
            }
            do {
                if wanted.loudness == nil {
                    let loudness = try await Task.detached { try SoundFile.loudness(of: wanted.file.url) }.value
                    if comparison?.file.id == wanted.file.id { comparison?.loudness = loudness }
                }
                guard !project.heardTracks.isEmpty else { return }
                try await finishStretching(slowed: true)
                guard !isRecording, exportProgress == nil, balanceProgress == nil else { return }
                try self.mix(to: mix)
                let loudness = try await Task.detached { try SoundFile.loudness(of: mix) }.value
                if comparison?.file.id == wanted.file.id { comparison?.mixLoudness = loudness }
            } catch {
                errorMessage = L("“%@” okunamadı.", wanted.file.url.lastPathComponent)
            }
        }
    }
}

private struct ComparisonPanel: View {
    @ObservedObject var session: Session
    @ObservedObject var playback: Session.Playback
    @State private var waveform: Waveform?

    var body: some View {
        if let comparison = session.comparison {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(verbatim: comparison.file.url.deletingPathExtension().lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L("Başka şarkı…")) { session.chooseComparison() }
                }
                Picker(L("Duyulan"), selection: heard) {
                    Text(L("Miksim")).tag(false)
                    Text(L("Referans")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)
                .disabled(session.isRecording)
                wave(comparison)
                Text(L("Oynatma çizgisinde şarkının neresinin duyulacağını seçmek için tıklayın.")).font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 0) {
                    level(L("Miksim"), comparison.mixLoudness)
                    level(L("Referans"), comparison.loudness)
                    if session.isMeasuring {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(L("Yeniden ölç")) { session.measureComparison() }.disabled(session.isRecording)
                            .help(L("Miksi değiştirdikten sonra. Çalma durur."))
                    }
                }
                Toggle(L("İkisi de eşit yükseklikte duyulsun"), isOn: levelled)
                Text(comparison.gain == 0 ? " " : L("Referans %@ dB ile çalınıyor.", Self.text(comparison.gain, signed: true))).font(.caption).foregroundStyle(.secondary)
            }
            .controlSize(.small)
            .padding(14)
            .frame(width: 420)
            .background(Theme.panel)
            .task(id: comparison.file.id) {
                let file = comparison.file.url
                waveform = nil
                waveform = await Task.detached(priority: .userInitiated) { try? Waveform(file: file, peaksPerSecond: 20) }.value
            }
        }
    }

    private var heard: Binding<Bool> { Binding(get: { session.comparison?.isHeard ?? false }, set: { session.comparison?.isHeard = $0 }) }
    private var levelled: Binding<Bool> { Binding(get: { session.comparison?.isLevelled ?? true }, set: { session.comparison?.isLevelled = $0 }) }

    private func wave(_ comparison: Comparison) -> some View {
        GeometryReader { area in
            let width = area.size.width
            Canvas { context, size in
                guard let peaks = waveform?.peaks, !peaks.isEmpty else { return }
                var bars = Path()
                for x in stride(from: 0.0, to: size.width, by: 2) {
                    let first = Int(x / size.width * Double(peaks.count)), last = max(first + 1, Int((x + 2) / size.width * Double(peaks.count)))
                    let height = max(1, Double(peaks[first..<min(last, peaks.count)].max() ?? 0) * size.height)
                    bars.addRect(CGRect(x: x, y: (size.height - height) / 2, width: 1.5, height: height))
                }
                context.fill(bars, with: .color(comparison.isHeard ? Theme.loop : Theme.selectedClip))
            }
            Color.white.frame(width: 1.5).offset(x: comparison.place(at: playback.position) / comparison.file.length * width)
        }
        .frame(height: 64)
        .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { value in
            session.comparison?.setPlace(value.location.x / 392 * comparison.file.length, at: playback.position)
        })
        .accessibilityLabel(L("Referans şarkı"))
        .accessibilityValue(Timecode.text(comparison.place(at: playback.position)))
    }

    private func level(_ name: String, _ loudness: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(loudness.map { $0 <= LoudnessMeter.silence ? "–" : Self.text($0) } ?? "–").font(.title2.monospacedDigit().weight(.medium)).foregroundStyle(Theme.silver)
                Text(verbatim: "LUFS").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private static func text(_ level: Double, signed: Bool = false) -> String {
        String(format: signed ? "%+.1f" : "%.1f", level).replacingOccurrences(of: "-", with: "−")
    }
}
