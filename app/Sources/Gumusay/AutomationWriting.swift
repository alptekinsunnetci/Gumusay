// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import GumusayCore

/// A setting of a track, a bus or the master.
struct AutomationPlace: Hashable {
    let strip: UUID
    let target: Automation.Target
}

/// Automation from the hand: what a fader or a knob does while the song plays.
extension Session {
    /// All that is moved together is undone together.
    static let writing = "write automation"

    var canWrite: Bool { writesAutomation && playback.isPlaying }

    /// To be called before the setting changes. Meanwhile its automation is
    /// gone, so that the hand is heard. False if nothing is written.
    func write(_ target: Automation.Target, _ value: Double, on strip: UUID) -> Bool {
        guard canWrite, let track = project.strips.first(where: { $0.id == strip }) else { return false }
        let place = AutomationPlace(strip: strip, target: target), time = playback.position
        // The loop went back to its beginning.
        if let pass = passes[place], time < pass.end { finish(place) }
        if passes[place] == nil {
            let byHand: Double = switch target {
            case .volume: Automation.value(ofLevel: track.volume)
            case .pan: Automation.value(ofPan: track.pan)
            case .effect(let id, let parameter): engine.settings(of: id).first { $0.id == parameter }?.value ?? engine.value(of: parameter, in: id) ?? value
            }
            passes[place] = AutomationPass(target: target, before: project.strips.first { $0.id == strip }?.automation(of: target), value: byHand, at: time)
            show(target, of: strip)
        }
        passes[place]?.add(value, at: time)
        change(gesture: Self.writing, whileRecording: true) { $0.update(track: strip) { $0.set(Automation(target: target)) } }
        return true
    }

    /// A setting of an effect. Those of instruments move in another way than
    /// their automation.
    func write(_ value: Double, of parameter: String, in effect: UUID) -> Bool {
        guard canWrite, let strip = project.strips.first(where: { $0.effects.contains { $0.id == effect } }) else { return false }
        return write(.effect(effect, parameter: parameter), value, on: strip.id)
    }

    /// The hand lets go.
    func finishWriting() { for place in passes.keys { finish(place) } }

    private func finish(_ place: AutomationPlace) {
        guard let pass = passes.removeValue(forKey: place) else { return }
        let written = pass.finished(at: playback.isPlaying ? playback.position : pass.end)
        change(gesture: Self.writing, whileRecording: true) { $0.update(track: place.strip) { $0.set(written) } }
    }

    /// For the lane, as far as it is.
    func running(_ target: Automation.Target, on strip: UUID) -> Automation? {
        passes[AutomationPlace(strip: strip, target: target)].map { $0.finished(at: $0.end) }
    }

    /// For the pictures: a hand that moves the first two faders.
    func writeExample() async {
        writesAutomation = true
        for step in 0..<90 {
            try? await Task.sleep(for: .seconds(1 / 30))
            for (row, track) in project.tracks.prefix(2).enumerated() { setVolume(-8 + 7 * sin(Double(step) / 12 + 2 * Double(row)), of: track.id) }
        }
        endGesture()
    }
}
