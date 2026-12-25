// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class EffectTests: XCTestCase {
    func testSettingsAreAText() {
        var settings = EffectSettings("threshold=-20;ratio=4; mix = 0.5;broken;gain=x;huge=inf")
        XCTAssertEqual(settings.values.map(\.name), ["threshold", "ratio", "mix"])
        XCTAssertEqual(settings["ratio"], 4)
        XCTAssertNil(settings["gain"])
        settings["ratio"] = 2.5
        settings["mix"] = nil
        settings["gain"] = 6
        XCTAssertEqual(settings.text, "threshold=-20.0;ratio=2.5;gain=6.0")
        XCTAssertEqual(EffectSettings(settings.text), settings)
        XCTAssertEqual(EffectSettings("").text, "")
    }

    func testEveryOwnEffectHasANameAndPresets() {
        for name in ["eq", "compressor", "reverb", "delay", "chorus", "drive", "gate", "de-esser", "ducker"] {
            let plugin = "Gumusay:" + name
            XCTAssertTrue(Plugin.isOwn(plugin))
            XCTAssertNotNil(Plugin.name(ofBuiltIn: plugin))
            XCTAssertGreaterThan(EffectSettings.presets(of: plugin).count, 2)
        }
        XCTAssertTrue(Plugin.isOwn("Gumusay:organ"))
        XCTAssertFalse(Plugin.isOwn("GM:3"))
        XCTAssertNil(EffectSettings.name(of: "lfoRate1", in: "Gumusay:organ"))
        XCTAssertNil(EffectSettings.name(of: "gain", in: "VST3:1a"))
    }

    func testAnInstrumentFromAClip() throws {
        var project = Project()
        let file = project.addFile("/a/Voice.wav", length: 20), other = project.addFile("/a/Other.wav", length: 5)
        project.addTrack(name: "Voice", file: file)
        project.addTrack(name: "Other", file: other)
        project.trimClip(project.clips[0].id, .trailing, to: 6)
        project.splitClips([], at: 4)
        let clip = try XCTUnwrap(project.tracks[0].clips.max { $0.start < $1.start })
        let track = try XCTUnwrap(project.addSampler(from: clip.id, name: "S", instrument: "Sampler", pitch: 57.2))
        XCTAssertEqual(project.tracks.map(\.name), ["Voice", "S", "Other"])
        let sampler = try XCTUnwrap(project.tracks[1].instrument)
        XCTAssertEqual(project.tracks[1].id, track)
        XCTAssertEqual(sampler.sample, Project.Sample(file: file.id, offset: 4, length: 2))
        XCTAssertEqual(sampler.state, "root=57;fine=20")
        // "Reset" does not put it out of tune.
        var turned = sampler
        turned.state = "root=57;fine=20;tone=40;level=-3"
        XCTAssertEqual(turned.normalState, sampler.state)
        turned.sample?.pads = [0, 1]
        XCTAssertEqual(turned.normalState, "whole=1")
        XCTAssertEqual(Project.Effect(plugin: "Gumusay:eq", name: "E").normalState, "")
        // It keeps its file when the clips are gone.
        project.removeClips(Set(project.clips.map(\.id)))
        XCTAssertEqual(project.usedFiles.map(\.id), [file.id])
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)
        // And takes it along to another project.
        let notes = try XCTUnwrap(project.addClip(on: track, start: 0, length: 2))
        var new = Project()
        _ = new.paste(try XCTUnwrap(project.copy(of: [notes])), at: 0)
        XCTAssertEqual(new.tracks[0].instrument?.sample, sampler.sample)
        XCTAssertEqual(new.usedFiles.map(\.path), ["/a/Voice.wav"])
    }

    func testPadsFromAClip() throws {
        var project = Project() // 120 beats a minute
        let file = project.addFile("/a/Loop.wav", length: 20)
        project.addTrack(name: "Loop", file: file)
        project.trimClip(project.clips[0].id, .leading, to: 4)
        project.trimClip(project.clips[0].id, .trailing, to: 6)
        project.update(track: project.tracks[0].id) { $0.volume = -3 }
        let clip = project.clips[0].id
        XCTAssertNil(project.addPads(from: clip, name: "P", instrument: "Sampler", hits: []))
        let track = try XCTUnwrap(project.addPads(from: clip, name: "P", instrument: "Sampler", hits: [0, 0.5, 1.25, 7]))
        XCTAssertEqual(project.tracks.map(\.id), [project.tracks[0].id, track])
        XCTAssertEqual(project.tracks[1].volume, -3)
        var sample = Project.Sample(file: file.id, offset: 4, length: 2)
        sample.pads = [0, 0.5, 1.25]
        XCTAssertEqual(project.tracks[1].instrument?.sample, sample)
        XCTAssertEqual(project.tracks[0].clips[0].mute, true, "or it would be heard twice")
        let new = project.tracks[1].clips[0]
        XCTAssertEqual([new.start, new.length], [4, 2])
        XCTAssertEqual(new.notes.map(\.start), [0, 1, 2.5])
        XCTAssertEqual(new.notes.map(\.length), [1, 1.5, 1.5])
        XCTAssertEqual(new.notes.map(\.pitch), [36, 37, 38])
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)
        // A clip that plays twice as fast has its hits twice as fast.
        project.update(track: project.tracks[0].id) { $0.clips[0].speed = 2; $0.clips[0].offset = 2; $0.clips[0].length = 1 }
        _ = project.addPads(from: clip, name: "Q", instrument: "Sampler", hits: [0, 0.5, 1.25])
        XCTAssertEqual(project.tracks[1].name, "Q")
        XCTAssertEqual(project.tracks[1].clips[0].notes.map(\.start), [0, 0.5, 1.25])
        XCTAssertEqual(project.tracks[1].clips[0].length, 1)
        XCTAssertEqual(project.tracks[1].instrument?.sample, sample)
    }

    func testTheProjectKeepsThem() throws {
        var project = Project()
        let track = project.addTrack(name: "A", instrument: Project.Effect(plugin: "Gumusay:organ", name: "")), bus = project.addBus(name: "B")
        let first = Project.Effect(plugin: "Gumusay:eq", name: "EQ"), second = Project.Effect(plugin: "Gumusay:reverb", name: "Reverb")
        project.update(track: track) { $0.effects = [first] }
        project.update(track: bus) { $0.effects = [second] }
        project.setState("lowCut=80", ofEffect: first.id)
        project.setState("mix=1", ofEffect: second.id)
        project.setState("mix=1", ofEffect: UUID())
        project.setState("ampAttack=1", ofEffect: project.tracks[0].instrument!.id)
        XCTAssertEqual(project.effects.map(\.state), ["ampAttack=1", "lowCut=80", "mix=1"])
        XCTAssertEqual(try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project)), project)
    }
}
