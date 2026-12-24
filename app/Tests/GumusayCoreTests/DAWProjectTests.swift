// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class DAWProjectTests: XCTestCase {
    private func read(_ xml: String, length: Double = 60) throws -> DAWProject.Imported {
        try DAWProject.read(Data(xml.utf8), instrument: { _ in Project.Effect(plugin: "piano", name: "Piano") }) { path, _ in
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
        XCTAssertEqual(result.losses, [.effects, .stretchedClips])
        let tracks = result.project.tracks
        XCTAssertEqual(tracks.map(\.name), ["Bass", "Drumloop"])
        XCTAssertEqual(tracks[0].volume, -3.62, accuracy: 0.01)
        XCTAssertEqual(tracks[0].clips.map(\.length), [480.0 / 149])
        XCTAssertEqual(tracks[0].clips[0].notes.map(\.pitch), [65, 53])
        XCTAssertEqual(tracks[0].clips[0].notes.map(\.velocity), [100, 100])
        XCTAssertEqual(tracks[1].clips.map(\.length), [2.8235], "it plays at its own speed")
    }

    private func arrangement(_ lanes: String, structure: String = "<Track id=\"t\" name=\"T\" contentType=\"audio\"/>") -> String {
        """
        <Project version="1.0"><Application name="x" version="1"/><Transport><Tempo unit="bpm" value="60"/></Transport>
        <Structure>\(structure)</Structure><Arrangement><Lanes timeUnit="beats"><Lanes track="t">\(lanes)</Lanes></Lanes></Arrangement></Project>
        """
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
}
