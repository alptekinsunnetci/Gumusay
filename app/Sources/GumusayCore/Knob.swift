// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A knob, a fader or a button of a MIDI keyboard or controller.
public struct Knob: Codable, Hashable, Sendable {
    /// From 1 to 16.
    public let channel: Int
    /// From 0 to 119.
    public let number: Int

    public init(channel: Int, number: Int) { (self.channel, self.number) = (channel, number) }

    /// "CC 21", and with the channel if that is not the first.
    public var name: String { channel == 1 ? "CC \(number)" : "CC \(number) (\(channel))" }

    /// Whether it can be linked. The sustain pedal and its neighbours belong
    /// to the notes.
    public var canBeLinked: Bool { (0..<120).contains(number) && !(64...69).contains(number) }

    /// Where a value up to 127 is from 0 to 1. The middle of a knob, 64, is
    /// exactly in the middle.
    public static func position(of value: Int) -> Double {
        let value = Double(min(max(0, value), 127))
        return value <= 64 ? value / 128 : 0.5 + (value - 64) / 126
    }
}

/// What a knob moves in one project.
public struct KnobLink: Codable, Equatable, Sendable {
    public enum Target: Codable, Hashable, Sendable {
        /// Of a track, a bus or the master.
        case volume(UUID)
        case pan(UUID)
        case send(UUID, to: UUID)
        /// These are for buttons.
        case mute(UUID)
        case solo(UUID)
        /// A setting of an effect or an instrument.
        case effect(UUID, parameter: String)
    }

    public var knob: Knob
    public let target: Target

    public init(knob: Knob, target: Target) { (self.knob, self.target) = (knob, target) }
}

/// What knobs do in every project. A link in the project goes before it.
public struct KnobMap: Codable, Equatable, Sendable {
    public enum Button: String, Codable, CaseIterable, Sendable {
        case play, record, start, loop, metronome
    }

    public enum Place: Hashable, Sendable {
        /// The levels and pans of the tracks: the first knob is for the first
        /// track.
        case levels, pans
        case master
        case button(Button)
    }

    private var levels: [Knob] = [], pans: [Knob] = []
    private var master: Knob?
    private var buttons: [String: Knob] = [:]

    public init() {}

    public func knobs(at place: Place) -> [Knob] {
        switch place {
        case .levels: levels
        case .pans: pans
        case .master: master.map { [$0] } ?? []
        case .button(let button): buttons[button.rawValue].map { [$0] } ?? []
        }
    }

    /// Where a knob is, and which one it is there.
    public func place(of knob: Knob) -> (place: Place, index: Int)? {
        for place in [.levels, .pans, .master] + Button.allCases.map(Place.button) {
            if let index = knobs(at: place).firstIndex(of: knob) { return (place, index) }
        }
        return nil
    }

    /// Of the levels and pans it is the next one, elsewhere the only one. It
    /// leaves the place where it was.
    public mutating func add(_ knob: Knob, to place: Place) {
        guard knob.canBeLinked, self.place(of: knob)?.place != place else { return }
        remove(knob)
        switch place {
        case .levels: levels.append(knob)
        case .pans: pans.append(knob)
        case .master: master = knob
        case .button(let button): buttons[button.rawValue] = knob
        }
    }

    public mutating func remove(_ knob: Knob) {
        levels.removeAll { $0 == knob }
        pans.removeAll { $0 == knob }
        if master == knob { master = nil }
        buttons = buttons.filter { $0.value != knob }
    }

    public mutating func clear(_ place: Place) { for knob in knobs(at: place) { remove(knob) } }
}

/// Keeps a setting from jumping: a knob that stands somewhere else moves it
/// only from the moment it comes past the value that the setting has.
public struct KnobPickup: Sendable {
    private var last: [Knob: Double] = [:]
    /// Whether the last step of a knob did something.
    public private(set) var waiting: Knob?
    private static let near = 0.02

    public init() {}

    /// Whether a knob, now at this position, moves a setting that is at `now`.
    public mutating func takes(_ knob: Knob, at position: Double, now: Double) -> Bool {
        let before = last.updateValue(position, forKey: knob)
        // It is there, was there, or came past.
        let takes = abs(position - now) <= Self.near || before.map { abs($0 - now) <= Self.near || ($0 < now) != (position < now) } ?? false
        waiting = takes ? nil : knob
        return takes
    }
}

extension Project {
    public func knob(for target: KnobLink.Target) -> Knob? { knobs.first { $0.target == target }?.knob }
    public func target(of knob: Knob) -> KnobLink.Target? { shownKnobs.first { $0.knob == knob }?.target }

    /// Those whose track or effect is still there.
    public var shownKnobs: [KnobLink] {
        knobs.filter { link in
            switch link.target {
            case .volume(let id), .pan(let id): strips.contains { $0.id == id }
            case .mute(let id), .solo(let id): (tracks + buses).contains { $0.id == id }
            case .send(let track, let bus): tracks.contains { $0.id == track } && buses.contains { $0.id == bus }
            case .effect(let id, _): effects.contains { $0.id == id }
            }
        }
    }

    /// Each knob moves one thing, and each thing has one knob. nil takes it
    /// away.
    public mutating func link(_ knob: Knob?, to target: KnobLink.Target) {
        knobs = shownKnobs.filter { $0.target != target && $0.knob != knob }
        if let knob, knob.canBeLinked { knobs.append(KnobLink(knob: knob, target: target)) }
    }

    /// Where a level or a pan is on its way from 0 to 1, as a knob sees it.
    public func position(of target: KnobLink.Target) -> Double? {
        switch target {
        case .volume(let id): strips.first { $0.id == id }.map { FaderScale.position(of: $0.volume) }
        case .pan(let id): strips.first { $0.id == id }.map { ($0.pan + 1) / 2 }
        case .send(let id, let bus): tracks.first { $0.id == id }.map { FaderScale.position(of: $0.send(to: bus) ?? Project.silence) }
        case .mute, .solo, .effect: nil
        }
    }
}
