// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class DAWProjectTests: XCTestCase {
    private func read(_ xml: String, length: Double = 60) throws -> DAWProject.Imported {
        try DAWProject.read(Data(xml.utf8), plugins: [Plugin(identifier: "piano", name: "Piano", maker: "", isInstrument: true)],
                            instrument: { _ in Project.Effect(plugin: "piano", name: "Piano") }) { path, _ in
            path.contains("missing") ? nil : ("/in/" + path, length)
        }
    }

    private func project() -> Project {
        var project = Project()
        project.tempo = Tempo(bpm: 90, beats: 3, unit: 4)
        let file = project.addFile("/a.wav", length: 60)
        project.addTrack(name: "Davul & \"Bas\" <1>", file: file)
        let track = project.tracks[0].id, clip = project.tracks[0].clips[0].id
        project.splitClips([clip], at: 10)
        project.splitClips([], at: 20)
        project.removeClips([project.tracks[0].clips[1].id])
        project.fadeClip(project.tracks[0].clips[0].id, .leading, to: 0.5)
        project.fadeClip(project.tracks[0].clips[0].id, .trailing, to: 8.5)
        project.toggleMute(clips: [project.tracks[0].clips[1].id])
        let bus = project.addBus(name: "Yankı")
        project.setSend(from: track, to: bus, -12)
        project.update(track: track) {
            ($0.volume, $0.pan, $0.solo) = (-6, -0.5, true)
            $0.set(Automation(target: .volume, points: [.init(time: 0, value: 0.2), .init(time: 8, value: 0.8)]))
            $0.set(Automation(target: .pan, points: [.init(time: 1, value: 0), .init(time: 2, value: 1)]))
        }
        project.update(track: Project.masterID) { $0.volume = -3 }
        let piano = project.addTrack(name: "Piyano", instrument: Project.Effect(plugin: "piano", name: "Piano"))
        let notes = project.addClip(on: piano, start: 2, length: 4)!
        project.setNotes([Note(start: 0, length: 1, pitch: 60, velocity: 100), Note(start: 1.5, length: 0.5, pitch: 64, velocity: 1)], of: notes)
        project.trimClip(notes, .leading, to: 3)
        project.addSection("Giriş & <1>", at: 0)
        project.addSection("Nakarat", at: 4)
        return project
    }

    private func xml(_ project: Project) -> String {
        DAWProject.xml(project, version: "1", audio: Dictionary(uniqueKeysWithValues: DAWProject.uses(of: project).map {
            ($0, DAWProject.Audio(path: "audio/a.wav", channels: 2, rate: 48000, length: 60))
        }))
    }

    func testThereAndBack() throws {
        let project = project(), result = try read(xml(project)), new = result.project
        if let folder = ProcessInfo.processInfo.environment["DAWPROJECT_OUT"] { // for a check against the schema
            try xml(project).write(toFile: folder + "/project.xml", atomically: true, encoding: .utf8)
            try DAWProject.metadata(title: "Şarkı & <1>").write(toFile: folder + "/metadata.xml", atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(result.losses, [])
        XCTAssertEqual(new.tempo, project.tempo)
        XCTAssertEqual(new.sections.map(\.name), project.sections.map(\.name))
        XCTAssertEqual(new.sections.map(\.start), project.sections.map(\.start))
        XCTAssertEqual(new.files.map(\.path), ["/in/audio/a.wav"])
        XCTAssertEqual(new.strips.map(\.name), project.strips.map(\.name))
        for (strip, old) in zip(new.strips, project.strips) {
            XCTAssertEqual(strip.volume, old.volume, accuracy: 1e-6)
            XCTAssertEqual(strip.pan, old.pan, accuracy: 1e-6)
            XCTAssertEqual([strip.mute, strip.solo], [old.mute, old.solo])
            XCTAssertEqual(strip.instrument?.plugin, old.instrument?.plugin)
            XCTAssertEqual(strip.clips.count, old.clips.count)
            for (clip, old) in zip(strip.clips, old.clips) {
                for time in [\Project.Clip.start, \.offset, \.length, \.fadeIn, \.fadeOut] {
                    XCTAssertEqual(clip[keyPath: time], old[keyPath: time], accuracy: 1e-6)
                }
                XCTAssertEqual(clip.mute, old.mute)
                XCTAssertEqual(clip.hasNotes, old.hasNotes)
                XCTAssertEqual(clip.notes.map(\.pitch), old.notes.map(\.pitch))
                XCTAssertEqual(clip.notes.map(\.velocity), old.notes.map(\.velocity))
                XCTAssertEqual(clip.notes.map(\.start), old.notes.map(\.start))
            }
            for time in stride(from: 0, to: 10, by: 0.37) {
                for target in [Automation.Target.volume, .pan] {
                    guard let value = old.automation(of: target)?.value(at: time) else { continue }
                    XCTAssertEqual(try XCTUnwrap(strip.automation(of: target)?.value(at: time)), value, accuracy: 0.004)
                }
            }
        }
        XCTAssertEqual(try XCTUnwrap(new.tracks[0].send(to: new.buses[0].id)), -12, accuracy: 1e-6)
    }

    func testPedalsAndWheels() throws {
        var song = Project()
        let controls = [Control(.modulation, at: 0.5, 99), Control(.sustain, at: 1, 127), Control(.bend, at: 1.5, 5001), Control(.sustain, at: 3, 0), Control(.bend, at: 3.5, 8192)]
        let track = song.addTrack(name: "Piano", instrument: Project.Effect(plugin: "Gumusay:electric-piano", name: "Piano"))
        song.update(track: track) { $0.clips = [Project.Clip(notes: [Note(start: 0, length: 1, pitch: 60)], controls: controls, start: 2, length: 4)] }
        let back = try read(xml(song)).project
        XCTAssertEqual(back.clips.map(\.controls), [controls])
        XCTAssertEqual(back.clips[0].notes.map(\.pitch), [60])
    }

    func testAClipWithALevelHasItsOwnFile() {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 8))
        project.splitClips([], at: 4)
        XCTAssertEqual(DAWProject.uses(of: project).count, 1)
        project.setGain({ _ in 3 }, clips: [project.clips[0].id])
        XCTAssertEqual(DAWProject.uses(of: project).map(\.gain).sorted(), [0, 3])
    }

    /// The example of the format, from Bitwig Studio.
    func testBitwig() throws {
        let result = try read("""
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Project version="1.0"><Application name="Bitwig Studio" version="5.0"/>
              <Transport><Tempo max="666" min="20" unit="bpm" value="149.0" id="id0" name="Tempo"/><TimeSignature denominator="4" numerator="4" id="id1"/></Transport>
              <Structure>
                <Track contentType="notes" loaded="true" id="id2" name="Bass"><Channel audioChannels="2" destination="id15" role="regular" solo="false" id="id3">
                  <Devices><ClapPlugin deviceID="org.surge-synth-team.surge-xt" deviceName="Surge XT" deviceRole="instrument" id="id7"><Parameters/></ClapPlugin></Devices>
                  <Mute value="false" id="id6"/><Pan max="1" min="0" unit="normalized" value="0.5" id="id5"/><Volume max="2" min="0" unit="linear" value="0.659140" id="id4"/></Channel></Track>
                <Track contentType="audio" loaded="true" id="id9" name="Drumloop"><Channel audioChannels="2" destination="id15" role="regular" solo="false" id="id10">
                  <Mute value="false" id="id13"/><Pan max="1" min="0" unit="normalized" value="0.5" id="id12"/><Volume max="2" min="0" unit="linear" value="0.177125" id="id11"/></Channel></Track>
                <Track contentType="audio notes" loaded="true" id="id14" name="Master"><Channel audioChannels="2" role="master" solo="false" id="id15">
                  <Volume max="2" min="0" unit="linear" value="1" id="id16"/></Channel></Track>
              </Structure>
              <Arrangement id="id19"><Lanes timeUnit="beats" id="id20">
                <Lanes track="id2" id="id21"><Clips id="id22"><Clip time="0.0" duration="8.0" playStart="0.0"><Notes id="id23">
                  <Note time="0.0" duration="0.25" channel="0" key="65" vel="0.787402" rel="0.787402"/><Note time="6.0" duration="2.0" channel="0" key="53" vel="0.787402" rel="0.787402"/>
                </Notes></Clip></Clips></Lanes>
                <Lanes track="id9" id="id24"><Clips id="id25"><Clip time="0.0" duration="8.00003433227539" playStart="0.0" loopStart="0.0" loopEnd="8.00003433227539" fadeTimeUnit="beats" fadeInTime="0.0" fadeOutTime="0.0" name="Drumfunk3 170bpm">
                  <Clips id="id26"><Clip time="0.0" duration="8.00003433227539" contentTimeUnit="beats" playStart="0.0" fadeTimeUnit="beats" fadeInTime="0.0" fadeOutTime="0.0">
                    <Warps contentTimeUnit="seconds" timeUnit="beats" id="id28"><Audio algorithm="stretch" channels="2" duration="2.823541666666667" sampleRate="48000" id="id27"><File path="audio/Drumfunk3 170bpm.wav"/></Audio>
                      <Warp time="0.0" contentTime="0.0"/><Warp time="8.00003433227539" contentTime="2.823541666666667"/></Warps></Clip></Clips></Clip></Clips></Lanes>
                <Lanes track="id14" id="id29"><Clips id="id30"/></Lanes>
              </Lanes></Arrangement><Scenes/></Project>
            """, length: 2.8235)
        XCTAssertEqual(result.losses, [.effects])
        XCTAssertEqual(result.missing, ["Surge XT"])
        let tracks = result.project.tracks
        XCTAssertEqual(tracks.map(\.name), ["Bass", "Drumloop"])
        XCTAssertEqual(tracks[0].volume, -3.62, accuracy: 0.01)
        XCTAssertEqual(tracks[0].clips.map(\.length), [480.0 / 149])
        XCTAssertEqual(tracks[0].clips[0].notes.map(\.pitch), [65, 53])
        XCTAssertEqual(tracks[0].clips[0].notes.map(\.velocity), [100, 100])
        let loop = tracks[1].clips[0]
        XCTAssertEqual(loop.length, 480.0 / 149, accuracy: 0.001, "it is stretched to the tempo")
        XCTAssertEqual(try XCTUnwrap(loop.tempo), 170, accuracy: 0.01)
        XCTAssertEqual(loop.speed, 149.0 / 170, accuracy: 0.0001)
        XCTAssertEqual(loop.pitch, 0)
    }

    private func arrangement(_ lanes: String, structure: String = "<Track id=\"t\" name=\"T\" contentType=\"audio\"/>") -> String {
        """
        <Project version="1.0"><Application name="x" version="1"/><Transport><Tempo unit="bpm" value="60"/></Transport>
        <Structure>\(structure)</Structure><Arrangement><Lanes timeUnit="beats"><Lanes track="t">\(lanes)</Lanes></Lanes></Arrangement></Project>
        """
    }

    func testStretches() throws {
        let audio = "<Audio channels=\"2\" duration=\"60\" sampleRate=\"48000\"><File path=\"a.wav\"/></Audio>"
        // From 4 seconds of the file on, twice as fast.
        var result = try read(arrangement("""
            <Clips><Clip time="10" duration="5" contentTimeUnit="beats" playStart="2"><Warps timeUnit="beats" contentTimeUnit="seconds">\(audio)
              <Warp time="0" contentTime="0"/><Warp time="8" contentTime="16"/><Warp time="30" contentTime="60"/></Warps></Clip></Clips>
            """))
        XCTAssertEqual(result.losses, [])
        var clip = try XCTUnwrap(result.project.clips.first)
        XCTAssertEqual([clip.start, clip.length, clip.offset, clip.speed, clip.tempo], [10, 5, 2, 2, 30])
        // In seconds it does not follow the tempo, and a speed that changes is lost.
        result = try read(arrangement("""
            <Clips><Clip time="0" duration="40" contentTimeUnit="seconds"><Warps timeUnit="seconds" contentTimeUnit="seconds">\(audio)
              <Warp time="0" contentTime="0"/><Warp time="10" contentTime="30"/><Warp time="40" contentTime="60"/></Warps></Clip></Clips>
            """))
        XCTAssertEqual(result.losses, [.stretchedClips])
        clip = try XCTUnwrap(result.project.clips.first)
        XCTAssertEqual([clip.speed, clip.length], [1.5, 40])
        XCTAssertNil(clip.tempo)
    }

    private let preset = Data("VST3".utf8) + Data([1, 0, 0, 0]) + Data("ABCDEF019182FAEB476D73794761696E".utf8) + Data([0x70, 0, 0])

    func testDevices() throws {
        typealias Device = DAWProject.Device
        // A plug-in as the engine names it, and what it wrote.
        let gain = try XCTUnwrap(Device(plugin: "VST3:3c0a769f", preset: preset))
        XCTAssertEqual(gain.id, "ABCDEF019182FAEB476D73794761696E")
        XCTAssertTrue(gain.matches("VST3:3c0a769f"))
        XCTAssertFalse(gain.matches("VST3:3c0a769e"))
        XCTAssertNil(Device(plugin: "VST3:3c0a769f", preset: nil), "nobody could know which one it is")
        let dashes = try XCTUnwrap(Device(element: "Vst3Plugin", id: "{abcdef01-9182-faeb-476d-73794761696e}", preset: nil))
        XCTAssertTrue(dashes.matches("VST3:3c0a769f"))
        XCTAssertFalse(try XCTUnwrap(Device(element: "Vst3Plugin", id: "", preset: nil)).matches("VST3:0"))
        let delay = "AudioUnit:Effects/aufx,dely,appl"
        XCTAssertEqual(Device(plugin: delay, preset: nil)?.id, "aufx,dely,appl")
        let list = try PropertyListSerialization.data(fromPropertyList: ["type": 0x61756678, "subtype": 0x64656c79, "manufacturer": 0x6170706c, "name": "x"], format: .xml, options: 0)
        XCTAssertTrue(try XCTUnwrap(Device(element: "AuPlugin", id: "something else", preset: list)).matches(delay))
        XCTAssertNil(Device(element: "ClapPlugin", id: "org.x", preset: nil))
    }

    func testPlugInsThereAndBack() throws {
        var project = project()
        let effects = [Project.Effect(plugin: "VST3:3c0a769f", name: "Gain"), Project.Effect(plugin: "AudioUnit:Effects/aufx,dely,appl", name: "AUDelay"),
                       Project.Effect(plugin: "VST3:1", name: "Not here")]
        project.update(track: project.tracks[0].id) { $0.effects = effects }
        project.update(track: Project.masterID) { $0.effects = [Project.Effect(plugin: "VST3:3c0a769f", name: "Gain")] }
        project.update(track: project.tracks[0].id) { $0.effects[1].on = false }
        let piano = project.tracks[1].instrument!
        project.setInstrument(Project.Effect(plugin: "Gumusay:organ", name: "Organ"), of: project.tracks[1].id)
        let presets = [effects[0].id: preset, effects[1].id: Data([1, 2]), project.master.effects[0].id: preset]
        let text = DAWProject.xml(project, version: "1", audio: Dictionary(uniqueKeysWithValues: DAWProject.uses(of: project).map {
            ($0, DAWProject.Audio(path: "audio/a.wav", channels: 2, rate: 48000, length: 60))
        }), presets: presets)
        if let folder = ProcessInfo.processInfo.environment["DAWPROJECT_OUT"] {
            try text.write(toFile: folder + "/devices.xml", atomically: true, encoding: .utf8)
        }
        let plugins = [Plugin(identifier: "VST3:3c0a769f", name: "Gain", maker: "G"), Plugin(identifier: "AudioUnit:Effects/aufx,dely,appl", name: "AUDelay", maker: "Apple"),
                       Plugin(identifier: "Gumusay:organ", name: "Organ", maker: "", isInstrument: true)]
        func read(_ plugins: [Plugin]) throws -> DAWProject.Imported {
            try DAWProject.read(Data(text.utf8), plugins: plugins, instrument: { _ in piano }, preset: { path in
                presets.first { path == "plugins/\($0.key.uuidString).vstpreset" || path == "plugins/\($0.key.uuidString).aupreset" }?.value
            }, audio: { path, _ in ("/in/" + path, 60) })
        }
        var result = try read(plugins), new = result.project
        XCTAssertEqual(result.losses, [])
        XCTAssertEqual(new.tracks[0].effects.map(\.plugin), effects.prefix(2).map(\.plugin))
        XCTAssertEqual(new.tracks[0].effects.map(\.on), [true, false])
        XCTAssertEqual(new.tracks[0].effects[0].state, "preset:" + preset.base64EncodedString())
        XCTAssertEqual(new.master.effects.map(\.plugin), ["VST3:3c0a769f"])
        XCTAssertEqual(new.tracks[1].instrument?.plugin, "Gumusay:organ")
        XCTAssertEqual(new.tracks[1].effects, [])
        XCTAssertNotEqual(new.tracks[0].effects[0].id, new.master.effects[0].id)
        // On a Mac without them the rest still comes.
        result = try read([])
        new = result.project
        XCTAssertEqual(result.losses, [.effects])
        XCTAssertEqual(result.missing, ["Gain", "AUDelay", "Organ"])
        XCTAssertEqual(new.tracks[1].instrument, piano)
        XCTAssertEqual(new.effects.count, 1)
    }

    func testOwnEffectsKeepTheirSettings() throws {
        var project = project()
        var effect = Project.Effect(plugin: "Gumusay:delay", name: "Delay")
        effect.state = "note=5;mix=0.4"
        project.update(track: Project.masterID) { $0.effects = [effect] }
        let presets = [effect.id: Data(effect.state.utf8)], path = "plugins/\(effect.id.uuidString).txt"
        XCTAssertEqual(DAWProject.path(ofPreset: effect, presets), path)
        let text = DAWProject.xml(project, version: "1", audio: [:], presets: presets)
        let result = try DAWProject.read(Data(text.utf8), plugins: [Plugin(identifier: "Gumusay:delay", name: "Delay", maker: "")],
                                         instrument: { _ in effect }, preset: { $0 == path ? presets[effect.id] : nil }, audio: { path, _ in ("/in/" + path, 60) })
        XCTAssertEqual(result.project.master.effects.map(\.plugin), ["Gumusay:delay"])
        XCTAssertEqual(result.project.master.effects.map(\.state), ["note=5;mix=0.4"])
    }

    func testStandardEffects() throws {
        let own = ["Gumusay:eq", "Gumusay:compressor", "Gumusay:gate"].map { Plugin(identifier: $0, name: $0, maker: "") }
        func effects(_ xml: String, preset: String? = nil) throws -> (states: [String], result: DAWProject.Imported) {
            let result = try DAWProject.read(Data(xml.utf8), plugins: own + [Plugin(identifier: "piano", name: "Piano", maker: "", isInstrument: true)],
                                             instrument: { .init(plugin: $0, name: "") },
                                             preset: { _ in preset.map { Data($0.utf8) } }, audio: { path, _ in ("/in/" + path, 60) })
            return (result.project.master.effects.map(\.state), result)
        }
        var project = project()
        let states = ["lowCut=90.0;lowFrequency=200.0;lowGain=-3.0;secondFrequency=3500.0;secondGain=2.5;secondWidth=0.8",
                      "attack=6.0;gain=5.0;ratio=3.5;release=90.0;threshold=-24.0", "attack=1.0;range=-30.0;release=150.0;threshold=-50.0"]
        project.update(track: Project.masterID) { master in
            master.effects = zip(own, states).map { plugin, state in
                var effect = Project.Effect(plugin: plugin.identifier, name: plugin.name)
                effect.state = state
                return effect
            }
        }
        // Without the files with our own settings, as another program sees it.
        let text = xml(project)
        if let folder = ProcessInfo.processInfo.environment["DAWPROJECT_OUT"] {
            try text.write(toFile: folder + "/effects.xml", atomically: true, encoding: .utf8)
        }
        let back = try effects(text)
        XCTAssertEqual(back.states, states)
        XCTAssertEqual(back.result.losses, [])
        // Another program: other units, bands that we do not have, a state that says us nothing.
        func master(_ devices: String) -> String {
            text.replacingOccurrences(of: #"(?s)<Devices>.*?</Devices>"#, with: "<Devices>\(devices)</Devices>", options: .regularExpression)
        }
        let other = try effects(master("""
            <Equalizer deviceID="x" deviceName="EQ" deviceRole="audioFX"><State path="x"/>
              <Band type="bell"><Freq unit="semitones" value="93"/><Gain unit="linear" value="2"/><Q unit="linear" value="50"/></Band>
              <Band type="bell"><Freq unit="hertz" value="300"/><Gain unit="decibel" value="0"/></Band>
              <Band type="notch"><Freq unit="hertz" value="50"/><Enabled value="false"/></Band></Equalizer>
            <Compressor deviceName="C" deviceRole="audioFX"><Attack unit="seconds" value="0.02"/><Ratio unit="percent" value="75"/><Threshold unit="decibel" value="-90"/></Compressor>
            <NoiseGate deviceName="G" deviceRole="audioFX"><Range unit="decibel" value="20"/></NoiseGate>
            """), preset: "lowCut=500")
        XCTAssertEqual(other.result.losses, [])
        XCTAssertEqual(other.result.project.master.effects.map(\.plugin), own.map(\.identifier))
        let values = other.states.map(EffectSettings.init)
        guard values.count == 3 else { return }
        XCTAssertEqual(try XCTUnwrap(values[0]["secondFrequency"]), 1760, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(values[0]["secondGain"]), 6.02, accuracy: 0.01)
        XCTAssertEqual(values[0]["secondWidth"], 10)
        XCTAssertEqual(values[0].values.count, 3)
        XCTAssertEqual(other.states[1], "attack=20.0;ratio=4.0;threshold=-60.0")
        XCTAssertEqual(other.states[2], "range=-20.0")
        let three = [100, 1000, 5000].map { "<Band type=\"bell\"><Freq unit=\"hertz\" value=\"\($0)\"/><Gain unit=\"decibel\" value=\"3\"/></Band>" }.joined()
        XCTAssertEqual(try effects(master("<Equalizer deviceName=\"EQ\" deviceRole=\"audioFX\">\(three)</Equalizer>")).result.losses, [.effects])
    }

    func testLoops() throws {
        let audio = "<Audio channels=\"2\" duration=\"60\" sampleRate=\"48000\"><File path=\"a.wav\"/></Audio>"
        let clips = try read(arrangement("""
            <Clips><Clip time="2" duration="9" contentTimeUnit="seconds" playStart="1" loopStart="2" loopEnd="5" fadeTimeUnit="seconds" fadeInTime="0.5" fadeOutTime="0.25">\(audio)</Clip></Clips>
            """)).project.clips
        XCTAssertEqual(clips.map(\.start), [2, 6, 9])
        XCTAssertEqual(clips.map(\.offset), [1, 2, 2])
        XCTAssertEqual(clips.map(\.length), [4, 3, 2])
        XCTAssertEqual(clips.map(\.fadeIn), [0.5, 0, 0])
        XCTAssertEqual(clips.map(\.fadeOut), [0, 0, 0.25])
    }

    func testAClipInAClipShowsOnlyItsPart() throws {
        let clips = try read(arrangement("""
            <Clips><Clip time="4" duration="2" playStart="1"><Clips>
              <Clip time="0" duration="2"><Warps timeUnit="beats" contentTimeUnit="seconds"><Audio channels="1" duration="60" sampleRate="44100"><File path="a.wav"/></Audio>
                <Warp time="0" contentTime="10"/><Warp time="50" contentTime="60"/></Warps></Clip>
              <Clip time="2" duration="2" enable="false"><Audio channels="1" duration="60" sampleRate="44100"><File path="b.wav"/></Audio></Clip>
            </Clips></Clip></Clips>
            """))
        XCTAssertEqual(clips.losses, [])
        XCTAssertEqual(clips.project.clips.map(\.start), [4, 5])
        XCTAssertEqual(clips.project.clips.map(\.offset), [11, 0])
        XCTAssertEqual(clips.project.clips.map(\.length), [1, 1])
        XCTAssertEqual(clips.project.clips.map(\.mute), [false, true])
    }

    func testGroupsAndLosses() throws {
        let result = try read("""
            <Project version="1.0"><Application name="x" version="1"/><Structure>
              <Track name="Group" contentType="tracks"><Channel id="g" role="submix" destination="m"><Volume unit="decibel" value="-4"/></Channel>
                <Track id="t" name="Hybrid" contentType="audio notes"><Channel id="c" role="regular" destination="g"><Mute value="false"/><Pan unit="linear" value="-1"/><Volume id="v" unit="decibel" value="-2"/></Channel></Track>
              </Track>
              <Track name="M"><Channel id="m" role="master"/></Track></Structure>
              <Arrangement><Lanes timeUnit="seconds"><Lanes track="t">
                <Notes timeUnit="beats"><Note time="2" duration="1" channel="0" key="60"/></Notes>
                <Clips><Clip time="1" duration="2"><Audio channels="1" duration="60" sampleRate="44100"><File path="a.wav"/></Audio></Clip>
                  <Clip time="5" duration="2"><Audio channels="1" duration="60" sampleRate="44100"><File path="missing.wav"/></Audio></Clip></Clips>
                <Points unit="decibel"><Target parameter="v"/><RealPoint time="3" value="0"/><RealPoint time="4" value="-200"/></Points>
              </Lanes></Lanes>
              <TempoAutomation><Target/><RealPoint time="0" value="100"/><RealPoint time="8" value="110"/></TempoAutomation></Arrangement></Project>
            """)
        XCTAssertEqual(result.losses, [.files, .tempoChanges])
        XCTAssertEqual(result.project.tempo.bpm, 100)
        let tracks = result.project.tracks
        XCTAssertEqual(tracks.map(\.name), ["Hybrid", "Hybrid"])
        XCTAssertEqual(tracks.map { $0.instrument != nil }, [false, true])
        XCTAssertEqual(tracks.map(\.volume), [-6, -6])
        XCTAssertEqual(tracks.map(\.pan), [-1, -1])
        XCTAssertEqual(tracks.map(\.clips.count), [1, 1])
        XCTAssertEqual(tracks[1].clips[0].notes.map(\.start), [2])
        XCTAssertEqual(tracks[0].automation(of: .volume)?.points.map(\.time), [3, 4])
        XCTAssertEqual(tracks[0].automation(of: .volume)?.points.last?.value, 0)
    }

    func testWhatIsNoProject() {
        XCTAssertThrowsError(try read("no project"))
        XCTAssertThrowsError(try read("<Song/>"))
    }

    func testHugeNumbers() throws {
        for (tempo, beats, time, key, value) in [("1e300", "1e300", "1e300", "1e300", "1e300"), ("120", "4", "9e8", "60", "-1e300"), ("120", "-7", "-9e8", "9e8", "9e8")] {
            let result = try? read("""
                <?xml version="1.0"?><Project version="1.0"><Transport><Tempo value="\(tempo)" id="t"/><TimeSignature denominator="\(beats)" numerator="\(beats)" id="s"/></Transport>
                <Structure><Track contentType="notes" id="a" name="A"><Channel id="b"><Volume value="\(value)" id="v" unit="linear"/><Pan value="\(value)" id="p"/></Channel></Track></Structure>
                <Arrangement id="c"><TempoAutomation unit="bpm" id="d"><Target parameter="t"/><RealPoint time="\(time)" value="90"/><RealPoint time="4" value="\(tempo)"/></TempoAutomation>
                <TimeSignatureAutomation id="e"><Target parameter="s"/><TimeSignaturePoint time="\(time)" numerator="\(beats)" denominator="4"/></TimeSignatureAutomation>
                <Lanes timeUnit="beats" id="f"><Lanes track="a" id="g"><Clips id="h"><Clip time="\(time)" duration="\(time)" playStart="\(time)"><Lanes id="l">
                <Notes id="i"><Note time="0" duration="1" channel="0" key="\(key)" vel="\(value)"/></Notes>
                <Points id="q"><Target expression="channelController" channel="0" controller="\(key)"/><RealPoint time="0" value="\(value)"/></Points></Lanes></Clip></Clips></Lanes></Lanes></Arrangement></Project>
                """)
            if let project = result?.project { _ = (project.tempoMap.parts, project.length, project.midiFile.data.count) }
        }
    }
}
