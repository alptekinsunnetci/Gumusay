// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// The window that tells whether a string is in tune. It floats over the main
/// window, which keeps the keyboard. The input is open only as long as it is.
@MainActor
enum TunerWindow {
    private static var window: NSPanel?
    private static var isOpening = false
    private static let closer = Closer()

    /// `example`: a tone in Hz to show instead of the input, for pictures.
    static func toggle(session: Session, example: Double? = nil) {
        if let window { return window.close() }
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            if example == nil { guard await session.startTuner() else { return } }
            open(session: session, example: example)
        }
    }

    private static func open(session: Session, example: Double?) {
        let host = NSHostingView(rootView: TunerPanel(hearing: TunerHearing(session: session, example: example)).preferredColorScheme(.dark))
        let new = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        new.contentView = host
        new.setContentSize(host.fittingSize)
        new.title = L("Akort aleti")
        new.appearance = NSAppearance(named: .darkAqua)
        new.becomesKeyOnlyIfNeeded = true
        new.isReleasedWhenClosed = false
        closer.session = session
        new.delegate = closer
        let main = NSApp.mainWindow?.frame ?? NSScreen.main?.visibleFrame ?? .zero
        new.setFrameTopLeftPoint(NSPoint(x: main.midX - new.frame.width / 2, y: main.maxY - 160))
        window = new
        new.orderFront(nil)
    }

    private final class Closer: NSObject, NSWindowDelegate {
        weak var session: Session?

        func windowWillClose(_ notification: Notification) {
            (notification.object as? NSWindow)?.contentView = nil
            TunerWindow.window = nil
            session?.stopTuner()
        }
    }
}

/// What the tuner hears, 20 times a second.
@MainActor
private final class TunerHearing: ObservableObject {
    @Published private(set) var reading: Tuner.Reading?
    let input: String
    var makam: String? { session.project.intonation?.makam?.name }
    private let session: Session
    private let example: Double?
    private var tuner = Tuner(rate: 48000)

    init(session: Session, example: Double?) {
        self.session = session
        self.example = example
        input = session.device(.input)
    }

    func run() async {
        var time = 0
        while !Task.isCancelled {
            var heard = session.engine.heardInput()
            if let example {
                heard = ((0..<2400).map { Float(0.2 * sin(2 * .pi * example * Double(time + $0) / 48000)) }, 48000)
                time += 2400
            }
            if heard.rate > 0, heard.rate != tuner.rate { tuner = Tuner(rate: heard.rate) }
            // An input that was taken away is silent.
            tuner.add(heard.samples.isEmpty ? [Float](repeating: 0, count: Int(tuner.rate / 50)) : heard.samples)
            let reference = UserDefaults.standard.object(forKey: TunerPanel.referenceKey) as? Double ?? Tuner.usualReference
            let next = tuner.read(reference: reference, intonation: session.project.intonation)
            if next != reading { reading = next }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

private struct TunerPanel: View {
    static let referenceKey = "tunerReference"
    @StateObject var hearing: TunerHearing
    @AppStorage(referenceKey) private var reference = Tuner.usualReference

    var body: some View {
        let reading = hearing.reading
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(verbatim: reading.map { Note.name(of: $0.key) } ?? "–")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .foregroundStyle(reading == nil ? Color.secondary : reading!.isInTune ? .green : Theme.silver)
                Text(reading.map(Self.solfege) ?? " ").font(.title3).foregroundStyle(.secondary)
            }
            CentScale(reading: reading)
            Text(Self.advice(reading)).font(.headline).foregroundStyle(reading?.isInTune == true ? Color.green : .secondary)
            if let makam = hearing.makam { Text(L("%@ makamının perdelerine göre", makam)).font(.caption).foregroundStyle(.secondary) }
            Divider()
            HStack {
                Stepper(value: $reference, in: Tuner.references, step: 1) {
                    Text(String(format: L("La = %d Hz"), Int(reference))).monospacedDigit()
                }
                .help(L("Birlikte çaldığınız enstrümanların akorduna göre ayarlayın."))
                Spacer()
                Text(hearing.input).font(.caption).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: 170, alignment: .trailing)
            }
        }
        .controlSize(.small)
        .padding(14)
        .frame(width: 340)
        .background(Theme.panel)
        .task { await hearing.run() }
    }

    /// The other name of the note, if the language has one.
    private static func solfege(_ reading: Tuner.Reading) -> String {
        let names = L("Do Do♯ Re Re♯ Mi Fa Fa♯ Sol Sol♯ La La♯ Si").split(separator: " ").map(String.init)
        let name = names.count == 12 ? names[reading.key % 12] : ""
        return Note.name(of: reading.key).hasPrefix(name) || name.isEmpty ? " " : name
    }

    private static func advice(_ reading: Tuner.Reading?) -> String {
        guard let reading else { return L("Bir tel çalın") }
        if reading.isInTune { return L("Akortlu") }
        return reading.cents < 0 ? L("Pes: teli gerin") : L("Tiz: teli gevşetin")
    }
}

/// From half a semitone too low to half a semitone too high.
private struct CentScale: View {
    let reading: Tuner.Reading?

    var body: some View {
        GeometryReader { area in
            let width = area.size.width - 12
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3).fill(.green.opacity(0.25)).frame(width: width * 0.06, height: 30).offset(x: 6 + width * 0.47)
                ForEach(-5...5, id: \.self) { mark in
                    Rectangle().fill(mark == 0 ? Theme.silver : Theme.line).frame(width: 1, height: mark % 5 == 0 ? 30 : 16)
                        .offset(x: 6 + width * (0.5 + Double(mark) / 10), y: mark % 5 == 0 ? 0 : 7)
                }
                if let reading {
                    Capsule().fill(reading.isInTune ? Color.green : Theme.loop).frame(width: 5, height: 36)
                        .offset(x: 6 + width * (0.5 + reading.cents / 100) - 2.5, y: -3)
                        .animation(.linear(duration: 0.08), value: reading.cents)
                }
            }
        }
        .frame(height: 30)
        .overlay(alignment: .bottom) {
            HStack {
                Text(verbatim: "−50")
                Spacer()
                Text(verbatim: reading.map { String(format: "%+.0f", $0.cents == 0 ? 0 : $0.cents).replacingOccurrences(of: "-", with: "−") } ?? "")
                Spacer()
                Text(verbatim: "+50")
            }
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).offset(y: 18)
        }
        .padding(.bottom, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Notadan uzaklık, yüzde bir yarım ses olarak"))
        .accessibilityValue(reading.map { String(Int($0.cents.rounded())) } ?? "")
    }
}
