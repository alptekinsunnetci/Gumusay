// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class BandTests: XCTestCase {
    private let c = Key(note: 0, minor: false)
    private func effect(_ role: BandRole, _ plugins: [String]) -> Project.Effect { Project.Effect(plugin: plugins[0], name: role.name) }
    private func style(_ id: String) throws -> BandStyle { try XCTUnwrap(BandStyle.all.first { $0.id == id }) }

    func testLinesOfChords() throws {
        XCTAssertEqual(ChordLine("Am F C G")?.bars.count, 4)
        let line = try XCTUnwrap(ChordLine("Am | F G | % | C\nDm7 G7"))
        XCTAssertEqual(line.bars.map(\.count), [1, 2, 2, 1, 2])
        XCTAssertEqual(line.text(in: c), "Am | F G | F G | C | Dm7 G7")
        XCTAssertEqual(ChordLine(line.text(in: nil)), line)
        XCTAssertEqual(line.transposed(by: 2).text(in: nil), "Bm | G A | G A | D | Em7 A7")
        for text in ["", " | ", "% | C", "Am | Q", String(repeating: "C ", count: 65)] { XCTAssertNil(ChordLine(text), text) }
        XCTAssertEqual(ChordLine.unknown(in: "Am | F Kebap"), "Kebap")
        XCTAssertNil(ChordLine.unknown(in: "Am | F"))
    }

    func testProgressions() throws {
        XCTAssertEqual(Set(ChordProgression.all.map(\.id)).count, ChordProgression.all.count)
        XCTAssertEqual(ChordProgression.all.first?.steps, "I – V – vi – IV")
        XCTAssertEqual(ChordProgression.all.first { $0.id == "minor-two-five" }?.steps, "iiø – V7 – i7 – i7")
        XCTAssertEqual(ChordProgression.all.first { $0.id == "minor-six" }?.steps, "i – VI – III – VII")
        XCTAssertEqual(ChordProgression.all.first?.line(in: Key(note: 7, minor: false)).text(in: Key(note: 7, minor: false)), "G | D | Em | C")
    }

    func testFadersFollowTheInstruments() throws {
        XCTAssertEqual(BandRole.pad.volume(for: TrackSound(loudness: -25)), -6)
        XCTAssertEqual(BandRole.bass.volume(for: TrackSound(loudness: -12.3)), -12.5)
        XCTAssertEqual(BandRole.arpeggio.volume(for: TrackSound(loudness: -50)), 6)
        XCTAssertEqual(BandRole.drums.volume(for: TrackSound(loudness: LoudnessMeter.silence)), BandRole.drums.volume)
        var project = Project()
        project.tracks = [Project.Track(name: "Song")]
        let line = try XCTUnwrap(ChordLine("Am F C G"))
        let band = project.addBand(.init(style: try style("pop"), line: line, start: 20), instrument: effect)
        let bass = try XCTUnwrap(band[.bass]), taste = project.tasting(bass.id, seconds: 3)
        XCTAssertEqual(taste.clips.count, 1)
        XCTAssertEqual(taste.clips.first?.start, 0)
        XCTAssertEqual(taste.length, 3)
        XCTAssertEqual(taste.tracks.first { $0.id == bass.id }?.volume, 0)
        XCTAssertEqual(taste.tracks.map(\.id), project.tracks.map(\.id))
    }

    func testStylesFitTheirBars() {
        // All of them are there: none had a rhythm that is not known.
        XCTAssertEqual(BandStyle.all.count, 24)
        XCTAssertEqual(Set(BandStyle.all.map(\.id)).count, 24)
        for style in BandStyle.all {
            let tempo = Tempo(beats: style.rhythm.beats, unit: style.rhythm.unit)
            let steps = Int((tempo.bar / tempo.quarter / style.rhythm.step.length).rounded())
            XCTAssertTrue(Tempo.range.contains(style.bpm))
            XCTAssertEqual(style.roles.count, style.parts.count + 1)
            for part in style.parts where part.role != .pad {
                XCTAssertFalse(part.plugins.isEmpty)
                let signs = part.role == .bass ? "13568a-." : part.role == .chords ? "Xxo-." : "1234-."
                for bar in part.bars {
                    XCTAssertEqual(bar.count, steps, "\(style.id) \(part.role)")
                    XCTAssertTrue(bar.allSatisfy(signs.contains), "\(style.id) \(part.role) \(bar)")
                }
            }
        }
    }

    func testEveryStylePlaysTheChords() throws {
        for style in BandStyle.all {
            var project = Project()
            let line = try XCTUnwrap(ChordLine("C | Am | Dm G7 | %"))
            let band = project.addBand(.init(style: style, line: line, repeats: 2, key: c), instrument: effect)
            XCTAssertEqual(Set(band.keys), Set(style.roles), style.id)
            XCTAssertEqual(project.tempo, Tempo(bpm: style.bpm, beats: style.rhythm.beats, unit: style.rhythm.unit))
            XCTAssertEqual(project.key, c)
            let bar = project.tempo.bar, quarter = project.tempo.quarter
            XCTAssertEqual(project.length, 8 * bar, accuracy: 1e-6)
            let spans = project.chordSpans
            // The two bars of Dm and G7 do not begin with the same chord as the one before.
            XCTAssertEqual(spans.count, 12, style.id)
            for (role, track) in band {
                let clip = try XCTUnwrap(track.clips.first)
                XCTAssertTrue(clip.notes.allSatisfy { $0.start >= 0 && $0.end * quarter <= 8 * bar + 1e-6 && $0.length > 0 }, "\(style.id) \(role)")
                guard role != .drums else { continue }
                for note in clip.notes {
                    let middle = (note.start + min(note.length, style.rhythm.step.length) / 2) * quarter
                    let span = try XCTUnwrap(spans.last { $0.start <= middle })
                    let tones = span.chord.kind.notes.map { ($0 + span.chord.root) % 12 }
                    if role != .bass { XCTAssertTrue(tones.contains(note.pitch % 12), "\(style.id) \(role) \(note.pitch) at \(note.start)") }
                    XCTAssertTrue((role == .bass ? 28...54 : 40...96).contains(note.pitch), "\(style.id) \(role) \(note.pitch)")
                    // Nothing sounds on into the next chord, apart from a step.
                    XCTAssertLessThanOrEqual(note.end * quarter, span.end + style.rhythm.step.length * quarter, "\(style.id) \(role)")
                }
                if role == .bass {
                    // The root is on the first beat of every bar.
                    for span in spans where abs(span.start / bar - (span.start / bar).rounded()) < 0.001 {
                        guard let first = clip.notes.first(where: { abs($0.start * quarter - span.start) < 0.01 }) else {
                            XCTAssertEqual(style.id, "house")
                            continue
                        }
                        XCTAssertEqual(first.pitch % 12, span.chord.root, "\(style.id) at \(span.start)")
                    }
                }
                if role == .pad { XCTAssertEqual(clip.notes.count, spans.reduce(0) { $0 + $1.chord.kind.notes.count }, style.id) }
            }
        }
    }

    func testTheBassLeadsToTheNextChord() throws {
        var project = Project()
        let band = project.addBand(.init(style: try style("jazz"), roles: [.bass], line: ChordLine("Dm7 | G7 | C | C"), repeats: 1, key: c), instrument: effect)
        let notes = try XCTUnwrap(band[.bass]?.clips.first).notes
        // D F A and one step to G, G D B and one to C; C and C, which stays.
        XCTAssertEqual(notes.map(\.pitch), [38, 41, 45, 33, 31, 38, 35, 35, 36, 40, 43, 43, 36, 43, 40, 43])
        XCTAssertEqual(notes.map(\.start), (0..<16).map(Double.init))
    }

    func testChordsThatAreThere() throws {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 16))
        project.setChord(Chord("C")!, at: 2)
        // A hair beside the beat, as they are when they were heard.
        project.setChord(Chord("F")!, at: 5.02)
        let before = project.chords
        let band = project.addBand(.init(style: try style("pop"), roles: [.bass, .pad]), instrument: effect)
        XCTAssertEqual(project.chords, before)
        XCTAssertEqual(project.tempo, Tempo())
        let pad = try XCTUnwrap(band[.pad]?.clips.first)
        XCTAssertEqual(pad.start, 2)
        XCTAssertEqual(pad.end, 16, accuracy: 1e-6)
        XCTAssertEqual(Set(pad.notes.map(\.start)), [0, 6])
        XCTAssertEqual(project.tracks.map(\.name), ["A", BandRole.bass.name, BandRole.pad.name])
        // Without chords there is nothing to play, and another signature has
        // other styles.
        project.removeChords()
        XCTAssertTrue(project.addBand(.init(style: try style("pop")), instrument: effect).isEmpty)
        project.setTempo(Tempo(bpm: 100, beats: 9, unit: 8))
        XCTAssertEqual(project.bandStyles(at: 0).map(\.id), ["aksak"])
        XCTAssertEqual(Project().bandStyles(at: 0).count, 24)
    }

    func testChordsInTheMiddleOfASong() throws {
        var project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 32))
        project.setChord(Chord("E")!, at: 0)
        project.setChord(Chord("A")!, at: 20)
        let band = project.addBand(.init(style: try style("rock"), line: ChordLine("C | G"), repeats: 2, start: 9, key: c), instrument: effect)
        XCTAssertEqual(project.chords.map { "\($0.chord?.name() ?? "-") \($0.start)" }, ["E 0.0", "C 8.0", "G 10.0", "C 12.0", "G 14.0", "E 16.0", "A 20.0"])
        XCTAssertTrue(band.values.allSatisfy { $0.clips[0].start == 8 && $0.clips[0].length == 8 })
        // The bars of a rhythm that does not fit have the root and the chord.
        project = Project()
        project.addTrack(name: "A", file: project.addFile("/a.wav", length: 32))
        project.setTempo(Tempo(bpm: 120, beats: 5, unit: 4))
        let other = project.addBand(.init(style: try style("rock"), line: ChordLine("C | G"), repeats: 1, key: c), instrument: effect)
        XCTAssertNil(other[.drums])
        XCTAssertEqual(other[.bass]?.clips[0].notes.map(\.start), [0, 5])
    }

    func testAnotherStyleKeepsTheTracks() throws {
        let base = Project()
        var first = base, second = base
        let line = ChordLine("C | G")
        let band = first.addBand(.init(style: try style("pop"), line: line), instrument: effect)
        let next = second.addBand(.init(style: try style("disco"), line: line), keeping: band, instrument: effect)
        // The electric bass and the strings are in both.
        XCTAssertEqual(next[.bass]?.id, band[.bass]?.id)
        XCTAssertEqual(next[.bass]?.instrument, band[.bass]?.instrument)
        XCTAssertNotEqual(next[.bass]?.clips[0].notes.count, band[.bass]?.clips[0].notes.count)
        XCTAssertNotEqual(next[.chords]?.id, band[.chords]?.id)
        XCTAssertEqual(Set(second.tracks.map(\.id)).count, second.tracks.count)
    }

    func testAGestureThatIsGivenUp() {
        var history = History()
        history.record(Project())
        history.record(Project(), gesture: "band")
        XCTAssertNil(history.cancel(gesture: "other"))
        XCTAssertNotNil(history.cancel(gesture: "band"))
        XCTAssertFalse(history.canRedo)
        XCTAssertNotNil(history.undo(from: Project()))
        XCTAssertFalse(history.canUndo)
    }
}
