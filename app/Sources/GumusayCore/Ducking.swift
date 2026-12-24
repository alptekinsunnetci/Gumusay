// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Plugin {
    /// The effect that makes a track quieter while another one is heard.
    public static let ducker = "Gumusay:ducker"
}

extension Project {
    /// Whether an effect on a strip can follow a track. Two tracks cannot wait
    /// for each other, also not by way of others.
    public func canFollow(_ track: UUID, from strip: UUID) -> Bool {
        guard track != strip, tracks.contains(where: { $0.id == track }) else { return false }
        var known: Set<UUID> = [track], next = [track]
        while let id = next.popLast() {
            for key in tracks.first(where: { $0.id == id })?.effects.compactMap(\.key) ?? [] {
                if key == strip { return false }
                if known.insert(key).inserted { next.append(key) }
            }
        }
        return true
    }

    /// The track that an effect follows; nil also if that track has gone.
    public func key(of effect: Effect, on strip: UUID) -> UUID? { effect.key.flatMap { canFollow($0, from: strip) ? $0 : nil } }

    public mutating func setKey(_ track: UUID?, ofEffect id: UUID) {
        guard let strip = strips.first(where: { $0.effects.contains { $0.id == id } }) else { return }
        guard track.map({ canFollow($0, from: strip.id) }) ?? true else { return }
        update(track: strip.id) { strip in
            for index in strip.effects.indices where strip.effects[index].id == id { strip.effects[index].key = track }
        }
    }

    /// What a strip most likely makes room for, by the names of the tracks:
    /// the bass for the kick, and other music for the singer.
    public func likelyKey(for strip: UUID) -> UUID? {
        let role = tracks.first { $0.id == strip }.flatMap(MixBalance.namedRole)
        let free = tracks.filter { canFollow($0.id, from: strip) }
        func first(_ role: MixBalance.Role) -> UUID? { free.first { MixBalance.namedRole(of: $0) == role }?.id }
        switch role {
        case .vocals: return nil
        case .bass: return (free.first { $0.name.lowercased().contains("kick") }?.id ?? first(.drums)) ?? first(.vocals)
        default: return first(.vocals)
        }
    }

    /// The settings for what is followed: a kick makes room for a moment, a
    /// voice as long as it sings.
    static func duckerState(under track: Track) -> String {
        EffectSettings.presets(of: Plugin.ducker)[MixBalance.namedRole(of: track) == .drums ? 1 : 0].text
    }

    /// Makes strips quieter while a track is heard. One that follows a track
    /// already now follows this one.
    public mutating func duck(_ ids: [UUID], under key: UUID) {
        guard let track = tracks.first(where: { $0.id == key }) else { return }
        for id in ids where canFollow(key, from: id) {
            update(track: id) { strip in
                if let index = strip.effects.firstIndex(where: { $0.plugin == Plugin.ducker }) {
                    strip.effects[index].key = key
                    strip.effects[index].on = true
                } else {
                    var effect = Effect(plugin: Plugin.ducker, name: Plugin.name(ofBuiltIn: Plugin.ducker) ?? "")
                    (effect.key, effect.state) = (key, Self.duckerState(under: track))
                    strip.effects.append(effect)
                }
            }
        }
    }
}
