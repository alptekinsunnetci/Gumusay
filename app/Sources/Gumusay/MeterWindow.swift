// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// The window that measures what the master plays. It floats over the main
/// window, which keeps the keyboard.
@MainActor
enum MeterWindow {
    private static var window: NSPanel?
    private static let closer = Closer()

    static func toggle(session: Session) {
        if let window { return window.close() }
        let host = NSHostingView(rootView: MeterPanel(meter: MixMeter(session: session), playback: session.playback).preferredColorScheme(.dark))
        let new = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        new.contentView = host
        new.setContentSize(host.fittingSize)
        new.title = L("Ses ölçeri")
        new.appearance = NSAppearance(named: .darkAqua)
        new.becomesKeyOnlyIfNeeded = true
        new.isReleasedWhenClosed = false
        new.delegate = closer
        // In the corner above the mixer, where few clips are.
        let main = NSApp.mainWindow?.frame ?? NSScreen.main?.visibleFrame ?? .zero
        new.setFrameTopLeftPoint(NSPoint(x: main.maxX - new.frame.width - 24, y: main.maxY - 130))
        window = new
        new.orderFront(nil)
    }

    /// Nothing is measured while nobody looks.
    private final class Closer: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            (notification.object as? NSWindow)?.contentView = nil
            MeterWindow.window = nil
        }
    }
}

/// What the window shows, a few times a second.
@MainActor
private final class MixMeter: ObservableObject {
    struct Numbers: Equatable {
        var momentary = LoudnessMeter.silence, shortTerm = LoudnessMeter.silence, integrated = LoudnessMeter.silence, truePeak = LoudnessMeter.silence
        var correlation: Double?
    }

    static let lowest = -78.0
    private static let fall = 1.2
    @Published private(set) var bands = [Double](repeating: lowest, count: MixAnalyzer.bands)
    @Published private(set) var numbers = Numbers()
    private let session: Session
    private var analyzer = MixAnalyzer(rate: 48000)

    init(session: Session) { self.session = session }

    func reset() {
        analyzer = MixAnalyzer(rate: analyzer.rate)
        numbers = Numbers()
    }

    func run() async {
        session.engine.listens = true
        defer { session.engine.listens = false }
        var turn = 0
        while !Task.isCancelled {
            let heard = session.engine.heard()
            if !heard.samples.isEmpty {
                if heard.rate != analyzer.rate { analyzer = MixAnalyzer(rate: heard.rate) }
                heard.samples.withUnsafeBufferPointer { analyzer.add($0) }
            }
            // Bars fall slowly enough to be seen, also when nothing comes.
            let now = heard.samples.isEmpty ? [] : analyzer.spectrum()
            let next = bands.indices.map { max(Self.lowest, bands[$0] - Self.fall, now.isEmpty ? Self.lowest : now[$0]) }
            if next != bands { bands = next }
            turn += 1
            if turn % 6 == 0, !heard.samples.isEmpty {
                numbers = Numbers(momentary: analyzer.momentary, shortTerm: analyzer.shortTerm, integrated: analyzer.integrated,
                                  truePeak: analyzer.truePeak, correlation: analyzer.correlation)
            }
            try? await Task.sleep(for: .milliseconds(33))
        }
    }
}

private struct MeterPanel: View {
    @StateObject var meter: MixMeter
    @ObservedObject var playback: Session.Playback

    var body: some View {
        let numbers = meter.numbers
        VStack(alignment: .leading, spacing: 12) {
            SpectrumView(bands: meter.bands)
            LoudnessBar(loudness: numbers.momentary)
            HStack(alignment: .top, spacing: 0) {
                value(L("Son 3 saniye"), Self.text(numbers.shortTerm), "LUFS")
                value(L("Baştan beri"), Self.text(numbers.integrated), "LUFS")
                    .help(L("Müzik platformları şarkıları genellikle −14 LUFS'a getirir."))
                value(L("En yüksek tepe"), Self.text(numbers.truePeak), "dBTP", warns: numbers.truePeak > -1)
                    .help(L("−1 dBTP'nin üstü, MP3 veya AAC'ye çevrilince bozulabilir."))
            }
            CorrelationBar(correlation: numbers.correlation)
            HStack {
                Text(L("Çalma her başladığında baştan ölçer.")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("Baştan ölç")) { meter.reset() }
            }
        }
        .controlSize(.small)
        .padding(14)
        .fixedSize()
        .background(Theme.panel)
        .task { await meter.run() }
        .onChange(of: playback.isPlaying) { if playback.isPlaying { meter.reset() } }
    }

    private func value(_ name: String, _ text: String, _ unit: String, warns: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text).font(.title2.monospacedDigit().weight(.medium)).foregroundStyle(warns ? Color.red : Theme.silver)
                Text(verbatim: unit).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private static func text(_ level: Double) -> String {
        level <= LoudnessMeter.silence ? "–" : String(format: "%.1f", level).replacingOccurrences(of: "-", with: "−")
    }
}

/// How loud each sixth of an octave is.
private struct SpectrumView: View {
    let bands: [Double]
    private static let size = CGSize(width: 480, height: 150)
    private static let marks: [(frequency: Double, name: String)] = [
        (50, "50"), (100, "100"), (200, "200"), (500, "500"), (1000, "1k"), (2000, "2k"), (5000, "5k"), (10000, "10k"),
    ]

    var body: some View {
        Canvas { context, size in
            let foot = size.height - 14, step = size.width / Double(MixAnalyzer.bands)
            for mark in Self.marks {
                let x = log2(mark.frequency / MixAnalyzer.lowest) * 6 * step
                context.fill(Path(CGRect(x: x, y: 0, width: 1, height: foot)), with: .color(Theme.line))
                context.draw(Text(verbatim: mark.name).font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: x, y: size.height - 6))
            }
            for level in stride(from: -18.0, to: MixMeter.lowest, by: -18) {
                context.fill(Path(CGRect(x: 0, y: foot * level / MixMeter.lowest, width: size.width, height: 1)), with: .color(Theme.line))
            }
            var bars = Path()
            for (band, level) in bands.enumerated() where level > MixMeter.lowest {
                let top = foot * min(1, max(0, level / MixMeter.lowest))
                bars.addRect(CGRect(x: Double(band) * step + 0.5, y: top, width: step - 1, height: foot - top))
            }
            context.fill(bars, with: .linearGradient(Gradient(colors: [Theme.loop, Theme.selectedClip]), startPoint: .zero, endPoint: CGPoint(x: 0, y: foot)))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.background, in: .rect(cornerRadius: 6))
        .accessibilityLabel(L("Frekansların dağılımı, 20 Hz'den 20 kHz'e"))
    }
}

/// How loud it is just now, with a mark where the platforms play songs.
private struct LoudnessBar: View {
    let loudness: Double
    private static let lowest = -48.0
    private static let platforms = -14.0

    var body: some View {
        HStack(spacing: 8) {
            Text(L("Ses yüksekliği")).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.08)).frame(height: 8)
                    Capsule().fill(Theme.loop).frame(width: area.size.width * Self.position(of: loudness), height: 8)
                    Rectangle().fill(Theme.silver).frame(width: 2, height: 14).offset(x: area.size.width * Self.position(of: Self.platforms) - 1)
                }
                .frame(height: 14)
            }
            .frame(height: 14)
            Text(verbatim: "−14").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .help(L("Müzik platformları şarkıları genellikle −14 LUFS'a getirir."))
        .accessibilityHidden(true) // the numbers say the same
    }

    private static func position(of loudness: Double) -> Double { min(1, max(0, 1 - loudness / lowest)) }
}

/// Whether both sides go together: to the left they would take each other away.
private struct CorrelationBar: View {
    let correlation: Double?

    var body: some View {
        HStack(spacing: 8) {
            Text(L("Mono uyumu")).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    HStack(spacing: 1) {
                        Color.red.opacity(0.3)
                        Color.white.opacity(0.1)
                    }
                    .clipShape(.capsule)
                    .frame(height: 8)
                    if let correlation {
                        Circle().fill(correlation < 0 ? Color.red : Theme.silver).frame(width: 12, height: 12)
                            .offset(x: (area.size.width - 12) * (correlation + 1) / 2)
                    }
                }
                .frame(height: 14)
            }
            .frame(height: 14)
            Text(verbatim: correlation.map { String(format: "%+.1f", $0).replacingOccurrences(of: "-", with: "−") } ?? "–")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 26, alignment: .trailing)
        }
        .help(L("Kırmızıdayken sol ve sağ birbirini götürür: tek hoparlörlü bir telefonda sesler kaybolur."))
        .accessibilityElement(children: .combine)
    }
}
