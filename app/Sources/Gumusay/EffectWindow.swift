// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import GumusayEngine
import SwiftUI

/// The windows of the effects and instruments that come with the app. They float over the main
/// window, which keeps the keyboard.
@MainActor
enum EffectWindows {
    private static var windows: [UUID: NSPanel] = [:]

    static func show(_ effect: Project.Effect, session: Session) {
        if windows[effect.id] == nil {
            let host = Host(rootView: EffectPanel(id: effect.id).environmentObject(session).preferredColorScheme(.dark))
            let window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            window.contentView = host
            window.setContentSize(host.fittingSize)
            window.title = effect.name
            window.appearance = NSAppearance(named: .darkAqua)
            window.becomesKeyOnlyIfNeeded = true
            window.isReleasedWhenClosed = false
            // Beside the ones that are open.
            let main = NSApp.mainWindow?.frame ?? NSScreen.main?.visibleFrame ?? .zero
            let shift = Double(windows.values.count(where: \.isVisible) % 8) * 28
            window.setFrameTopLeftPoint(NSPoint(x: main.midX - window.frame.width / 2 + shift, y: main.midY + window.frame.height / 2 - shift))
            windows[effect.id] = window
        }
        windows[effect.id]?.orderFront(nil)
    }

    static func close(_ id: UUID) { windows.removeValue(forKey: id)?.close() }

    /// The first click already moves a slider.
    private final class Host<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

private struct EffectPanel: View {
    @EnvironmentObject private var session: Session
    let id: UUID

    var body: some View {
        let strip = session.project.strips.first { $0.chain.contains { $0.id == id } }
        Group {
            if let strip, let effect = strip.chain.first(where: { $0.id == id }) {
                content(effect, strip)
            } else {
                Color.clear
            }
        }
        .onChange(of: strip == nil) { if strip == nil { EffectWindows.close(id) } }
    }

    private func content(_ effect: Project.Effect, _ strip: Project.Track) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header(effect, strip)
            if effect.plugin == "Gumusay:eq" {
                EqualizerCurve(effect: effect)
                BandTable(effect: effect, strip: strip)
            } else {
                if effect.plugin == Plugin.ducker { FollowPicker(effect: effect, strip: strip) }
                if ["Gumusay:compressor", "Gumusay:gate", "Gumusay:de-esser", "Gumusay:limiter", Plugin.ducker].contains(effect.plugin) { ReductionMeter(id: id) }
                SettingsList(effect: effect, strip: strip)
            }
        }
        .controlSize(.small)
        .padding(14)
        .fixedSize()
        .background(Theme.panel)
    }

    private func header(_ effect: Project.Effect, _ strip: Project.Track) -> some View {
        HStack {
            if strip.instrument?.id != id { Toggle(L("Açık"), isOn: Binding(get: { effect.on }, set: { _ in session.toggleEffect(id, of: strip.id) })) }
            Text(strip.id == Project.masterID ? L("Ana çıkış") : strip.name).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 20)
            let presets = EffectSettings.presets(of: effect.plugin)
            if presets.isEmpty {
                // Drums play to the end from the beginning.
                Button(L("Sıfırla")) { session.setState(effect.sample?.pads == nil ? "" : "whole=1", of: id) }
            } else {
                Menu(L("Hazır ayarlar")) {
                    ForEach(presets, id: \.self) { preset in
                        Button(preset.name) { session.setState(preset.text, of: id) }
                    }
                    Divider()
                    Button(L("Sıfırla")) { session.setState("", of: id) }
                }
                .fixedSize()
            }
        }
    }
}

/// Which track an effect follows.
private struct FollowPicker: View {
    @EnvironmentObject private var session: Session
    let effect: Project.Effect
    let strip: Project.Track

    var body: some View {
        let key = session.project.key(of: effect, on: strip.id)
        VStack(alignment: .leading, spacing: 6) {
            Picker(L("Şu kanal duyulunca kısılsın:"), selection: Binding(get: { key }, set: { session.setKey($0, of: effect.id) })) {
                Text(L("Kanal seçin")).tag(UUID?.none)
                ForEach(session.project.tracks.filter { session.project.canFollow($0.id, from: strip.id) }) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            if key == nil {
                Text(L("Örneğin vokal girince müzik, kick vurunca bas kısılır.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// One setting under the other.
private struct SettingsList: View {
    @EnvironmentObject private var session: Session
    let effect: Project.Effect
    let strip: Project.Track

    var body: some View {
        // Every key of the pads plays its sound as it is.
        let settings = session.engine.settings(of: effect.id).filter { $0.id != "root" || effect.sample?.pads == nil }
        let hasNote = settings.contains { $0.id == "note" && $0.value > 0 }
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
            ForEach(settings) { setting in
                GridRow {
                    Text(setting.name)
                    SettingControl(setting: setting, effect: effect.id, strip: strip, width: 210)
                }
                // The note says how long it is.
                .disabled(["time", "speed"].contains(setting.id) && hasNote)
            }
        }
    }
}

/// The settings of the equalizer: the bands under each other.
private struct BandTable: View {
    @EnvironmentObject private var session: Session
    let effect: Project.Effect
    let strip: Project.Track

    var body: some View {
        let settings = Dictionary(uniqueKeysWithValues: session.engine.settings(of: effect.id).map { ($0.id, $0) })
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
            GridRow {
                Text(verbatim: "")
                Text(L("Frekans"))
                Text(L("Düzey"))
                Text(L("Darlık (Q)"))
            }
            .font(.caption).foregroundStyle(.secondary)
            row(L("Bas kesme"), [settings["lowCut"]])
            row(L("Bas"), [settings["lowFrequency"], settings["lowGain"]])
            row(L("Orta 1"), [settings["firstFrequency"], settings["firstGain"], settings["firstWidth"]])
            row(L("Orta 2"), [settings["secondFrequency"], settings["secondGain"], settings["secondWidth"]])
            row(L("Tiz"), [settings["highFrequency"], settings["highGain"]])
            row(L("Tiz kesme"), [settings["highCut"]])
        }
    }

    private func row(_ name: String, _ settings: [AudioEngine.Setting?]) -> some View {
        GridRow {
            Text(name)
            ForEach(settings.compactMap(\.self)) { SettingControl(setting: $0, effect: effect.id, strip: strip, width: 90) }
        }
    }
}

/// A slider, a menu or a switch, with the value beside it. While automation
/// changes the setting, it shows what that does.
private struct SettingControl: View {
    @EnvironmentObject private var session: Session
    let setting: AudioEngine.Setting
    let effect: UUID
    let strip: Project.Track
    let width: Double

    var body: some View {
        let automation = strip.automation(of: .effect(effect, parameter: setting.id))
        Group {
            if strip.instrument?.id == effect {
                // The automation of a synthesizer goes through its range in another way.
                control(setting.value).disabled(automation != nil)
            } else {
                Automated(automation: automation, playback: session.playback) { control($0 ?? setting.value) }
            }
        }
        .contextMenu { KnobItem(session: session, target: .effect(effect, parameter: setting.id)) }
    }

    @ViewBuilder private func control(_ value: Double) -> some View {
        if setting.choices.count == 2 {
            Toggle(setting.name, isOn: Binding(get: { value > 0.5 }, set: { set($0 ? 1 : 0, ends: true) })).labelsHidden()
        } else if setting.choices.count > 2 {
            let last = Double(setting.choices.count - 1)
            Picker(setting.name, selection: Binding(get: { Int((value * last).rounded()) }, set: { set(Double($0) / last, ends: true) })) {
                ForEach(setting.choices.indices, id: \.self) { index in
                    Text(setting.choices[index].isEmpty ? L("Serbest") : setting.choices[index]).tag(index)
                }
            }
            .labelsHidden().fixedSize()
        } else {
            HStack(spacing: 6) {
                Slider(value: Binding(get: { value }, set: { set($0, ends: false) }), in: 0...1) { if !$0 { session.endGesture() } }
                    .frame(width: width)
                    .accessibilityLabel(setting.name)
                    .accessibilityValue(text(value))
                Text(text(value)).font(.caption.monospacedDigit()).lineLimit(1).frame(width: 58, alignment: .trailing)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { set(setting.normal, ends: true) }
                    .help(L("Çift tıklayınca ilk değerine döner"))
            }
        }
    }

    private func text(_ value: Double) -> String {
        let text = session.engine.text(of: setting, value, in: effect)
        return text.isEmpty ? L("Kapalı") : text
    }

    private func set(_ value: Double, ends: Bool) {
        session.set(setting, to: value, of: effect)
        if ends { session.endGesture() }
    }
}

/// What the equalizer does to all frequencies, with a point for each band to
/// drag.
private struct EqualizerCurve: View {
    @EnvironmentObject private var session: Session
    let effect: Project.Effect
    @State private var dragged: String?

    private static let size = CGSize(width: 560, height: 170)
    private static let bands = ["low", "first", "second", "high"]
    private static let highest = 21.0

    var body: some View {
        let count = 200
        let levels = session.engine.response(of: effect.id, at: (0...count).map { Self.frequency(at: Self.size.width * Double($0) / Double(count)) })
        let points = levels.enumerated().map { CGPoint(x: Self.size.width * Double($0.offset) / Double(count), y: Self.y(of: $0.element)) }
        Canvas { context, _ in
            Self.drawGrid(in: context)
            Self.draw(points, in: context, on: effect.on)
            for band in Self.bands { Self.draw(place(of: band), in: context, chosen: band == dragged) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Theme.background, in: .rect(cornerRadius: 6))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { drag(from: $0.startLocation, to: $0.location) }
                .onEnded { _ in
                    dragged = nil
                    session.endGesture()
                }
        )
        .accessibilityHidden(true) // the sliders say the same
    }

    private static func frequency(at x: Double) -> Double { 20 * pow(1000, x / size.width) }
    private static func x(of frequency: Double) -> Double { size.width * log(frequency / 20) / log(1000) }
    private static func y(of level: Double) -> Double { size.height / 2 * (1 - level / highest) }

    private func place(of band: String) -> CGPoint {
        let settings = EffectSettings(session.engine.state(of: effect.id))
        return CGPoint(x: Self.x(of: settings[band + "Frequency"] ?? 1000), y: Self.y(of: settings[band + "Gain"] ?? 0))
    }

    private func drag(from start: CGPoint, to place: CGPoint) {
        if dragged == nil {
            func distance(_ band: String) -> Double {
                let point = self.place(of: band)
                return hypot(point.x - start.x, point.y - start.y)
            }
            guard let nearest = Self.bands.min(by: { distance($0) < distance($1) }), distance(nearest) < 24 else { return }
            dragged = nearest
        }
        guard let dragged else { return }
        var settings = EffectSettings(session.engine.state(of: effect.id))
        settings[dragged + "Frequency"] = Self.frequency(at: min(max(0, place.x), Self.size.width))
        settings[dragged + "Gain"] = (1 - place.y / (Self.size.height / 2)) * Self.highest
        session.setState(settings.text, of: effect.id, gesture: "curve")
    }

    private static func drawGrid(in context: GraphicsContext) {
        for frequency in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] {
            var line = Path()
            let x = x(of: frequency)
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(line, with: .color(Theme.line))
            let name = frequency < 1000 ? "\(Int(frequency))" : "\(Int(frequency / 1000))k"
            context.draw(Text(verbatim: name).font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: x + 3, y: size.height - 8), anchor: .leading)
        }
        for level in [-12.0, 0, 12] {
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y(of: level)))
            line.addLine(to: CGPoint(x: size.width, y: y(of: level)))
            context.stroke(line, with: .color(level == 0 ? .white.opacity(0.25) : Theme.line))
        }
    }

    private static func draw(_ curve: [CGPoint], in context: GraphicsContext, on: Bool) {
        guard let first = curve.first, let last = curve.last else { return }
        var line = Path()
        line.addLines(curve)
        var area = line
        area.addLine(to: CGPoint(x: last.x, y: y(of: 0)))
        area.addLine(to: CGPoint(x: first.x, y: y(of: 0)))
        area.closeSubpath()
        context.fill(area, with: .color(Theme.selectedClip.opacity(on ? 0.45 : 0.15)))
        context.stroke(line, with: .color(Theme.silver.opacity(on ? 1 : 0.4)), lineWidth: 2)
    }

    private static func draw(_ band: CGPoint, in context: GraphicsContext, chosen: Bool) {
        let radius = chosen ? 8.0 : 6
        let circle = Path(ellipseIn: CGRect(x: band.x - radius, y: band.y - radius, width: 2 * radius, height: 2 * radius))
        context.fill(circle, with: .color(Theme.loop))
        context.stroke(circle, with: .color(.black.opacity(0.6)))
    }
}

/// By how much a compressor or a gate makes the sound quieter now.
private struct ReductionMeter: View {
    @EnvironmentObject private var session: Session
    let id: UUID
    @State private var shown = 0.0
    private static let most = 30.0

    var body: some View {
        HStack(spacing: 8) {
            Text(L("Kıstığı")).font(.caption).foregroundStyle(.secondary)
            GeometryReader { area in
                ZStack(alignment: .trailing) {
                    Capsule().fill(.white.opacity(0.08))
                    Capsule().fill(Theme.loop).frame(width: area.size.width * min(1, shown / Self.most))
                }
            }
            .frame(height: 6)
            Text(verbatim: shown < 0.05 ? "0 dB" : String(format: "−%.1f dB", shown)).font(.caption.monospacedDigit()).frame(width: 58, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .task {
            // It falls slowly enough to be seen.
            while !Task.isCancelled {
                let now = session.engine.reduction(of: id)
                let next = max(now, shown * 0.8 < 0.05 ? 0 : shown * 0.8)
                if next != shown { shown = next }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }
}
