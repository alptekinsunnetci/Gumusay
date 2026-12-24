// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class EffectChainTests: XCTestCase {
    func testReadyOnes() {
        for kind in EffectChain.Kind.allCases {
            XCTAssertFalse(kind.chains.isEmpty)
            XCTAssertEqual(Set(kind.chains.map(\.name)).count, kind.chains.count, "the names are not different: \(kind)")
            for chain in kind.chains {
                XCTAssertFalse(chain.effects.isEmpty)
                for effect in chain.effects {
                    XCTAssertNotNil(Plugin.name(ofBuiltIn: effect.plugin), effect.plugin)
                    XCTAssertFalse(effect.name.isEmpty)
                    XCTAssertEqual(EffectSettings(effect.state).values.count, effect.state.split(separator: ";").count)
                }
            }
        }
    }

    func testKinds() {
        func kind(_ name: String) -> EffectChain.Kind? { EffectChain.Kind(of: Project.Track(name: name)) }
        XCTAssertEqual(kind("Lead Vocal"), .voice)
        XCTAssertEqual(kind("Geri vokal"), .voice)
        XCTAssertEqual(kind("Konuşmacı 1"), .voice)
        XCTAssertEqual(kind("Darbuka"), .drums)
        XCTAssertEqual(kind("Bas gitar"), .bass)
        XCTAssertEqual(kind("Akustik gitar"), .guitar)
        XCTAssertEqual(kind("Bağlama"), .guitar)
        XCTAssertEqual(kind("Yaylılar"), .keys)
        XCTAssertNil(kind("Kanal 3"))
        XCTAssertEqual(EffectChain.Kind(of: Project().master), .song)
    }

    func testPuttingItOn() throws {
        var project = Project()
        project.tracks = [Project.Track(name: "Vokal"), Project.Track(name: "Müzik")]
        let old = Project.Effect(plugin: "Gumusay:eq", name: "EQ")
        project.update(track: project.tracks[1].id) {
            $0.effects = [old]
            $0.set(Automation(target: .effect(old.id, parameter: "lowCut"), points: [.init(time: 0, value: 0.5)]))
            $0.set(Automation(target: .volume, points: [.init(time: 0, value: 0.5)]))
        }
        let duck = EffectChain(name: "x", effects: [Project.Effect(plugin: Plugin.ducker, name: "Ducker"), Project.Effect(plugin: "Gumusay:reverb", name: "Reverb")])
        project.setChain(duck, of: project.tracks[1].id)
        let track = project.tracks[1]
        XCTAssertEqual(track.effects.map(\.name), ["Ducker", "Reverb"])
        XCTAssertEqual(track.effects[0].key, project.tracks[0].id)
        XCTAssertEqual(track.automation.map(\.target), [.volume], "that of the old effects goes with them")
        XCTAssertTrue(Set(track.effects.map(\.id)).isDisjoint(with: duck.effects.map(\.id)))
        // As it is kept, it follows nothing.
        XCTAssertEqual(EffectChain(name: "y", of: track).effects.map(\.key), [nil, nil])
        project.setChain(EffectChain.Kind.song.chains[0], of: Project.masterID)
        XCTAssertEqual(project.master.effects.count, 3)
    }

    func testKeeping() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ChainStore(file: folder.appending(path: "a/Chains.json"))
        XCTAssertEqual(store.all, [])
        let one = EffectChain(name: "Benim", effects: EffectChain.Kind.voice.chains[0].effects)
        try store.save(one)
        try store.save(EffectChain(name: "Another", effects: []))
        XCTAssertEqual(store.all.map(\.name), ["Another", "Benim"])
        XCTAssertEqual(store.all[1], one)
        try store.save(EffectChain(name: "Benim", effects: []))
        XCTAssertEqual(store.all.map(\.effects.count), [0, 0])
        try store.remove("Another")
        XCTAssertEqual(store.all.map(\.name), ["Benim"])
        try Data("?".utf8).write(to: folder.appending(path: "a/Chains.json"))
        XCTAssertEqual(store.all, [])
        // Nothing is written over what a newer version may understand.
        XCTAssertThrowsError(try store.save(one))
    }
}
