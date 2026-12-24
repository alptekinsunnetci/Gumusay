// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

extension Key {
    /// How many sharps it has, or flats if it is less than 0: from -5 to 6.
    var fifths: Int {
        let sharps = (note + (minor ? 3 : 0)) * 7 % 12
        return sharps > 6 ? sharps - 12 : sharps
    }
}

/// A note as it is written: a letter with a sign, in an octave.
struct WrittenPitch: Hashable {
    /// 0 is C, 6 is B.
    let step: Int
    /// 1 is a sharp. In a makam it counts commas.
    let alter: Int
    let octave: Int
    static let steps = ["C", "D", "E", "F", "G", "A", "B"]
    var name: String { Self.steps[step] }

    init(step: Int, alter: Int, octave: Int) { (self.step, self.alter, self.octave) = (step, alter, octave) }

    /// The notes that are not in the key become what is usual there: in C
    /// major an F# and a C#, but a Bb and an Eb.
    init(_ pitch: Int, in key: Key?) {
        let fifths = key?.fifths ?? 0
        let last = max(4, min(12, fifths + (key?.minor ?? false ? 9 : 8)))
        // On the circle of fifths, on which C is 0, G is 1 and F is -1.
        var place = (pitch * 7 % 12 + 12) % 12
        while place > last { place -= 12 }
        while place <= last - 12 { place += 12 }
        let letters = [3, 0, 4, 1, 5, 2, 6], natural = [0, 2, 4, 5, 7, 9, 11] // F C G D A E B
        alter = Int((Double(place + 1) / 7).rounded(.down))
        step = letters[place + 1 - alter * 7]
        octave = (pitch - alter - natural[step]) / 12 - 1
    }

    /// The sign that the key gives this letter.
    static func alter(of step: Int, fifths: Int) -> Int {
        let place = [1, 3, 5, 0, 2, 4, 6][step] // in the order of the sharps: F C G D A E B
        return fifths > place ? 1 : fifths < 0 && 6 - place < -fifths ? -1 : 0
    }
}

extension Score {
    /// For MuseScore, Sibelius, Finale, Dorico and others.
    public var musicXML: String {
        var out = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
            <score-partwise version="4.0">

            """
        if !title.isEmpty { out += "<work><work-title>\(Self.escaped(title))</work-title></work>\n" }
        out += "<identification><encoding><software>Gümüşay</software></encoding></identification>\n<part-list>\n"
        for (index, part) in parts.enumerated() {
            let id = "P\(index + 1)", name = Self.escaped(part.name)
            // Channel 10 is for drums.
            let channel = [1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16][parts[..<index].count { $0.staves[0].clef != .drums } % 15]
            let sound = part.staves[0].clef == .drums ? "<midi-channel>10</midi-channel>" : part.program.map { "<midi-channel>\(channel)</midi-channel><midi-program>\($0 + 1)</midi-program>" }
            let player = sound.map { "<score-instrument id=\"\(id)-I1\"><instrument-name>\(name)</instrument-name></score-instrument><midi-instrument id=\"\(id)-I1\">\($0)</midi-instrument>" }
            out += "<score-part id=\"\(id)\"><part-name>\(name)</part-name>\(player ?? "")</score-part>\n"
        }
        out += "</part-list>\n"
        for (index, part) in parts.enumerated() {
            out += "<part id=\"P\(index + 1)\">\n"
            for bar in bars.indices { out += measure(bar, of: part, isFirst: index == 0) }
            out += "</part>\n"
        }
        return out + "</score-partwise>\n"
    }

    private var fifths: Int { key?.fifths ?? 0 }

    private var signature: String {
        guard let makam else { return "<key><fifths>\(fifths)</fifths>\(key.map { "<mode>\($0.minor ? "minor" : "major")</mode>" } ?? "")</key>" }
        return "<key>" + MakamWriting(makam).signature.map {
            "<key-step>\(WrittenPitch.steps[$0.step])</key-step><key-alter>\(MakamWriting.alter($0.commas))</key-alter><key-accidental>\(MakamWriting.signs[$0.commas]!)</key-accidental>"
        }.joined() + "</key>"
    }

    private func measure(_ index: Int, of part: Part, isFirst: Bool) -> String {
        let bar = bars[index]
        var out = "<measure number=\"\(index + 1)\">\n"
        if bar.changesSignature {
            out += "<attributes>"
            if index == 0 { out += "<divisions>\(Self.quarter)</divisions>\(signature)" }
            out += "<time><beats>\(bar.tempo.beats)</beats><beat-type>\(bar.tempo.unit)</beat-type></time>"
            if index == 0 {
                if part.staves.count > 1 { out += "<staves>\(part.staves.count)</staves>" }
                for (staff, line) in part.staves.enumerated() { out += Self.clef(line.clef, number: part.staves.count > 1 ? staff + 1 : nil) }
                if up != 0, part.staves[0].clef != .drums { out += "<transpose><diatonic>\(-Int((Double(up) * 7 / 12).rounded()))</diatonic><chromatic>\(-up)</chromatic></transpose>" }
            }
            out += "</attributes>\n"
        }
        if isFirst {
            if index == 0, let makam { out += "<direction placement=\"above\"><direction-type><words font-weight=\"bold\">\(Self.escaped(makam.name))</words></direction-type></direction>\n" }
            if let section = bar.section { out += "<direction placement=\"above\"><direction-type><rehearsal>\(Self.escaped(section))</rehearsal></direction-type></direction>\n" }
            if bar.changesSpeed {
                let bpm = bar.tempo.bpm.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en")).grouping(.never))
                out += "<direction placement=\"above\"><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>\(bpm)</per-minute></metronome></direction-type><sound tempo=\"\(bpm)\"/></direction>\n"
            }
        }
        for (staff, line) in part.staves.enumerated() {
            if staff > 0 { out += "<backup><duration>\(bar.length)</duration></backup>\n" }
            var chords = isFirst && staff == 0 ? bar.chords : []
            out += notes(line.bars[index], in: bar, clef: line.clef, staff: part.staves.count > 1 ? staff + 1 : nil) { event in
                // Those that begin during a note say how much later.
                var signs = ""
                while let next = chords.first, next.start < event.end || event.end >= bar.length {
                    signs += harmony(next.chord, offset: next.start - event.start)
                    chords.removeFirst()
                }
                return signs
            }
        }
        if index == bars.count - 1 { out += "<barline location=\"right\"><bar-style>light-heavy</bar-style></barline>\n" }
        return out + "</measure>\n"
    }

    private static func clef(_ clef: Clef, number: Int?) -> String {
        let inside = switch clef {
        case .treble: "<sign>G</sign><line>2</line>"
        case .trebleLow: "<sign>G</sign><line>2</line><clef-octave-change>-1</clef-octave-change>"
        case .bass: "<sign>F</sign><line>4</line>"
        case .bassLow: "<sign>F</sign><line>4</line><clef-octave-change>-1</clef-octave-change>"
        case .drums: "<sign>percussion</sign>"
        }
        return "<clef\(number.map { " number=\"\($0)\"" } ?? "")>\(inside)</clef>"
    }

    private func harmony(_ chord: Chord, offset: Int) -> String {
        let root = WrittenPitch(60 + chord.root, in: key), text = chord.kind.rawValue
        let kind = switch chord.kind {
        case .major: "major"
        case .minor: "minor"
        case .seventh: "dominant"
        case .minorSeventh: "minor-seventh"
        case .majorSeventh: "major-seventh"
        case .suspended: "suspended-fourth"
        case .second: "suspended-second"
        case .diminished: "diminished"
        case .halfDiminished: "half-diminished"
        case .augmented: "augmented"
        }
        return "<harmony><root><root-step>\(root.name)</root-step>\(root.alter == 0 ? "" : "<root-alter>\(root.alter)</root-alter>")</root>"
            + "<kind text=\"\(text)\">\(kind)</kind>\(offset > 0 ? "<offset>\(offset)</offset>" : "")</harmony>\n"
    }

    private func notes(_ events: [Event], in bar: Bar, clef: Clef, staff: Int?, before: (Event) -> String) -> String {
        var out = "", signs: [Int: Int] = [:] // of each letter in its octave, since the beginning of the bar
        let beams = Self.beams(events, in: bar), writing = makam.map(MakamWriting.init)
        for (index, event) in events.enumerated() {
            out += before(event)
            let (type, dots) = Self.sign(event)
            let isWholeBar = event.isRest && event.length == bar.length
            var marks = ""
            if event.isTriplet {
                // The bracket goes around those of one quarter.
                func isIn(_ other: Int) -> Bool { events.indices.contains(other) && events[other].isTriplet && events[other].start / Self.quarter == event.start / Self.quarter }
                if !isIn(index - 1) { marks += "<tuplet type=\"start\" bracket=\"\(beams[index].isEmpty ? "yes" : "no")\"/>" }
                if !isIn(index + 1) { marks += "<tuplet type=\"stop\"/>" }
            }
            func note(_ sound: String, _ number: Int, accidental: String = "", head: String = "") -> String {
                var note = "<note>" + (number > 0 ? "<chord/>" : "") + sound + "<duration>\(event.length)</duration>"
                if event.isHeld { note += "<tie type=\"stop\"/>" }
                if event.goesOn { note += "<tie type=\"start\"/>" }
                note += "<voice>\(staff ?? 1)</voice>"
                if !isWholeBar { note += "<type>\(type)</type>" + String(repeating: "<dot/>", count: dots) }
                note += accidental
                if event.isTriplet { note += "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>" }
                note += head
                if let staff { note += "<staff>\(staff)</staff>" }
                if number == 0 { note += beams[index] }
                let ties = (event.isHeld ? "<tied type=\"stop\"/>" : "") + (event.goesOn ? "<tied type=\"start\"/>" : "") + (number == 0 ? marks : "")
                if !ties.isEmpty { note += "<notations>\(ties)</notations>" }
                if number == 0, let word = event.word { note += "<lyric><syllabic>single</syllabic><text>\(Self.escaped(word))</text></lyric>" }
                return note + "</note>\n"
            }
            if event.isRest {
                out += note(isWholeBar ? "<rest measure=\"yes\"/>" : "<rest/>", 0)
            } else if clef == .drums {
                for (number, drum) in Self.drums(event.pitches).enumerated() {
                    out += note("<unpitched><display-step>\(drum.step)</display-step><display-octave>\(drum.octave)</display-octave></unpitched>", number,
                                head: drum.head.map { "<notehead>\($0)</notehead>" } ?? "")
                }
            } else {
                for (number, pitch) in event.pitches.enumerated() {
                    let written = writing?.written(pitch) ?? WrittenPitch(pitch, in: key), letter = written.octave * 7 + written.step
                    let now = signs[letter] ?? writing?.usual(written.step) ?? WrittenPitch.alter(of: written.step, fifths: fifths)
                    var accidental = ""
                    if now != written.alter, !event.isHeld {
                        signs[letter] = written.alter
                        let sign = writing != nil ? MakamWriting.signs[written.alter] : [-2: "flat-flat", -1: "flat", 1: "sharp", 2: "double-sharp"][written.alter]
                        accidental = "<accidental>\(sign ?? "natural")</accidental>"
                    }
                    let alter = written.alter == 0 ? "" : "<alter>\(writing != nil ? MakamWriting.alter(written.alter) : String(written.alter))</alter>"
                    out += note("<pitch><step>\(written.name)</step>\(alter)<octave>\(written.octave)</octave></pitch>", number, accidental: accidental)
                }
            }
        }
        return out
    }

    private static func sign(_ event: Event) -> (type: String, dots: Int) {
        let length = event.isTriplet ? event.length * 3 / 2 : event.length
        for (sign, name) in [(48, "whole"), (24, "half"), (12, "quarter"), (6, "eighth"), (3, "16th")] {
            if length == sign { return (name, 0) }
            if length == sign * 3 / 2 { return (name, 1) }
        }
        return ("16th", 0)
    }

    /// How many bars of a beam a note needs.
    private static func flags(_ event: Event) -> Int { event.isRest ? 0 : ["eighth": 1, "16th": 2][sign(event).type] ?? 0 }

    /// Eighths and shorter ones of the same beat hang together; in 4/4 also
    /// those of two beats, if there are only eighths.
    private static func beams(_ events: [Event], in bar: Bar) -> [String] {
        var edges = [0]
        for beat in bar.beats { edges.append(edges.last! + beat) }
        func beat(_ event: Event) -> Int { edges.lastIndex { $0 <= event.start } ?? 0 }
        var groups: [[Int]] = [], last = -1
        for (index, event) in events.enumerated() {
            if flags(event) == 0 { last = -1 } else {
                if last == beat(event) { groups[groups.count - 1].append(index) } else { groups.append([index]) }
                last = beat(event)
            }
        }
        if bar.tempo.beats == 4, bar.tempo.unit == 4 {
            for index in groups.indices.dropLast().reversed() where index + 1 < groups.count {
                let (a, b) = (groups[index], groups[index + 1])
                let isEighths = (a + b).allSatisfy { events[$0].length == quarter / 2 && !events[$0].isTriplet }
                if isEighths, a.count == 2, b.count == 2, events[a[0]].start % 24 == 0, events[b[0]].start == events[a[0]].start + 12 {
                    groups[index] += b
                    groups.remove(at: index + 1)
                }
            }
        }
        var beams = Array(repeating: "", count: events.count)
        for group in groups where group.count > 1 {
            for (place, index) in group.enumerated() {
                for number in 1...flags(events[index]) {
                    let before = place > 0 && flags(events[group[place - 1]]) >= number, after = place + 1 < group.count && flags(events[group[place + 1]]) >= number
                    let kind = before && after ? "continue" : before ? "end" : after ? "begin" : place > 0 ? "backward hook" : "forward hook"
                    beams[index] += "<beam number=\"\(number)\">\(kind)</beam>"
                }
            }
        }
        return beams
    }

    /// Where the drums of a kit are written, from the lowest up.
    private static func drums(_ pitches: [Int]) -> [(step: String, octave: Int, head: String?)] {
        var known: Set<String> = []
        return pitches.map { pitch -> (step: String, octave: Int, head: String?) in
            switch pitch {
            case 35, 36: ("F", 4, nil)
            case 38, 40: ("C", 5, nil)
            case 37, 39: ("C", 5, "x")
            case 41, 43: ("A", 4, nil)
            case 45: ("B", 4, nil)
            case 47, 48: ("D", 5, nil)
            case 50: ("E", 5, nil)
            case 42: ("G", 5, "x")
            case 46: ("G", 5, "circle-x")
            case 44: ("D", 4, "x")
            case 49, 55, 57: ("A", 5, "x")
            case 51, 53, 59: ("F", 5, "x")
            case 54, 56, 70: ("B", 5, "x")
            default: ("E", 5, "triangle")
            }
        }
        .filter { known.insert("\($0.step)\($0.octave)").inserted }
        .sorted { ($0.octave, $0.step == "C" ? 0 : $0.step == "D" ? 1 : $0.step == "E" ? 2 : $0.step == "F" ? 3 : $0.step == "G" ? 4 : $0.step == "A" ? 5 : 6)
            < ($1.octave, $1.step == "C" ? 0 : $1.step == "D" ? 1 : $1.step == "E" ? 2 : $1.step == "F" ? 3 : $1.step == "G" ? 4 : $1.step == "A" ? 5 : 6) }
    }

    /// The way back.
    static func drum(step: String, octave: Int, head: String?) -> Int? {
        let known = [36, 38, 37, 43, 45, 47, 50, 42, 46, 44, 49, 51, 54, 56]
        func place(_ key: Int) -> (step: String, octave: Int, head: String?) { drums([key])[0] }
        let crossed = head == "x" || head == "circle-x" ? head : nil
        return known.first { place($0) == (step, octave, crossed) } ?? known.first { place($0).step == step && place($0).octave == octave }
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .filter { !$0.unicodeScalars.contains { $0.value < 32 } }
    }
}
