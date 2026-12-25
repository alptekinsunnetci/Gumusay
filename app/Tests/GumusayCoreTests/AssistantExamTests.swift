// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

/// How many requests the language model understands. It runs in the AI service,
/// so this has two halves (scripts/test-assistant.sh): the first writes the
/// questions, the second reads the answers.
final class AssistantExamTests: XCTestCase {
    private struct Exam {
        let name: String
        let project: Project
        var selected: Int?
        /// A request, and after each | an answer that is right. With ~ the
        /// numbers may be others, but not the direction.
        let requests: String
    }

    func testQuestions() throws {
        guard let file = ProcessInfo.processInfo.environment["ASSISTANT_QUESTIONS"] else { throw XCTSkip("only for test-assistant.sh") }
        let questions = Self.exams.flatMap { exam in
            Self.cases(exam).map { Assistant.Question(prompt: Assistant.prompt($0.request, project: exam.project, selected: exam.selected.map { exam.project.tracks[$0].id }), forms: Assistant.forms(for: exam.project)) }
        }
        try JSONEncoder().encode(["questions": questions]).write(to: URL(fileURLWithPath: file))
    }

    func testAnswers() throws {
        guard let file = ProcessInfo.processInfo.environment["ASSISTANT_ANSWERS"] else { throw XCTSkip("only for test-assistant.sh") }
        var answers = try Assistant.answers(in: Data(contentsOf: URL(fileURLWithPath: file)))[...]
        for exam in Self.exams {
            var right = 0
            let cases = Self.cases(exam)
            for (request, loose, expected) in cases {
                let answer = answers.popFirst() ?? "", plan = Assistant.plan(answer, for: exam.project)
                if expected.contains(where: { Self.agree(plan, Assistant.plan($0, for: exam.project), loose: loose, exam.project) }) { right += 1 } else { print("  \(request)\n    \(answer)") }
            }
            print("RESULT \(exam.name): \(right) of \(cases.count)")
            XCTAssertGreaterThanOrEqual(Double(right), 0.75 * Double(cases.count), exam.name)
        }
        XCTAssertTrue(answers.isEmpty)
    }

    func testTheExpectedAnswersCanBeDone() {
        for exam in Self.exams {
            for (request, _, expected) in Self.cases(exam) {
                for answer in expected where !answer.contains(#""none""#) { XCTAssertEqual(Assistant.plan(answer, for: exam.project).problems, [], request) }
            }
        }
    }

    private static func cases(_ exam: Exam) -> [(request: String, loose: Bool, expected: [String])] {
        exam.requests.split(separator: "\n").map { line in
            let parts = line.replacingOccurrences(of: "| {", with: "\n{").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            let loose = parts[0].hasPrefix("~")
            return (loose ? String(parts[0].dropFirst()) : parts[0], loose, parts.dropFirst().map { "[\($0)]" })
        }
    }

    /// The order does not matter, nor whether two tracks are in one command.
    private static func agree(_ a: Assistant.Plan, _ b: Assistant.Plan, loose: Bool, _ project: Project) -> Bool {
        func parts(_ plan: Assistant.Plan) -> [String] {
            plan.commands.flatMap { command -> [String] in
                func number(_ value: Double, from: Double = 0) -> String { loose ? (value > from ? "+" : value < from ? "-" : "0") : String(format: "%.2f", value) }
                func each(_ ids: [UUID], _ text: String) -> [String] { ids.map { "\(text) \($0)" } }
                switch command {
                case .changeLevel(let ids, let by): return each(ids, "level \(number(by))")
                case .pan(let ids, let to): return each(ids, "pan \(number(to))")
                case .mute(let ids, let on): return each(ids, "mute \(on)")
                case .solo(let ids, let on): return each(ids, "solo \(on)")
                case .removeTracks(let ids): return each(ids, "delete")
                case .addEffect(let ids, let plugin): return each(ids, "add \(plugin)")
                case .duck(let ids, let key): return each(ids, "duck \(key)")
                case .removeEffect(let ids, let plugin): return each(ids, "remove \(plugin)")
                case .tempo(let bpm): return ["tempo \(number(bpm, from: project.tempo.bpm))"]
                case .play(let instrument, _): return ["play \(instrument.rawValue)"]
                case .transpose(let ids, let by): return each(ids, "transpose \(by)")
                case .playNotes(let ids, let feel): return each(ids, "play \(feel)")
                case .duplicate(let ids): return each(ids, "duplicate")
                case .keepVersion: return ["keep"]
                case .freeze(let ids): return each(ids, "freeze")
                case .band(let style, let chords): return ["band \(style) \(chords.flatMap(ChordLine.init)?.text(in: nil) ?? "")"]
                case .loopSection, .loopBars:
                    // A section and its bars are the same loop.
                    var song = project
                    song.apply(command)
                    return ["loop \(song.loop.map { "\($0.start) \($0.end)" } ?? "")"]
                // The notes of a makam are a set, which has no order.
                case .tuneTo(let makam): return ["makam \(makam?.makam?.id ?? "") \(makam?.tonic ?? 0)"]
                case .folder(let ids, let name): return each(ids, "folder \(name.lowercased())")
                case .sound(let ids, let word): return each(ids, "sound \(word)")
                // "Record" and "recording" find the same.
                case .help(let words): return ["help \(words.lowercased().prefix(4))"]
                // Nobody writes a comment in the same words twice.
                case .remark(let text, let bar): return ["remark \(bar ?? 0) \(text.split(separator: " ").last.map { $0.lowercased().filter(\.isLetter) } ?? "")"]
                default: return ["\(command)"]
                }
            }.sorted()
        }
        return parts(a) == parts(b)
    }

    /// With instruments, whose notes can change, and a key.
    private static func band(bpm: Double, bars: Int, _ sung: [Project.Track], _ played: [(String, plugin: String)], _ sections: [(String, Int)], key: Key) -> Project {
        var project = AssistantTests.project(bpm: bpm, bars: bars, sung, sections, all: true)
        project.key = key
        for (name, plugin) in played {
            var track = AssistantTests.track(name, -6)
            track.instrument = Project.Effect(plugin: plugin, name: name)
            project.tracks.append(track)
            let clip = project.addClip(on: track.id, start: 0, length: project.length)!
            project.setNotes([Note(start: 0, length: 1, pitch: 50, velocity: 80), Note(start: 1.1, length: 1, pitch: 53, velocity: 80)], of: clip)
        }
        return project
    }

    /// With words, a video, and a folder of tracks.
    private static func spoken(_ song: Project, folder: String, of rows: [Int]) -> Project {
        var project = song
        project.setLyrics(text: "Bir ııı iki\nÜç")
        project.setVideo(path: "/v.mov", length: 30)
        project.addFolder(named: folder, of: Set(rows.map { song.tracks[$0].id }))
        return project
    }

    // Those that are "known" or "seen" were there while the text for the model
    // was written. The "new" ones were written without a look at its answers.
    private static let exams = [
        Exam(name: "Turkish, known", project: AssistantTests.project(bpm: 96, bars: 32, [
            AssistantTests.track("Vokal"), AssistantTests.track("Geri Vokal", -6), AssistantTests.track("Davul", -3), AssistantTests.track("Bas", -2, "compressor"), AssistantTests.track("Gitar", -5, pan: -0.3), AssistantTests.track("Piyano", -8, mute: true),
        ], [("Giriş", 1), ("Kıta", 5), ("Nakarat", 13), ("Köprü", 21), ("Bitiş", 25)], all: true), selected: 3, requests: #"""
            ~bası biraz kıs | {"do":"quieter","tracks":["Bas"],"db":2}
            vokali 3 dB aç | {"do":"louder","tracks":["Vokal"],"db":3}
            davulu -6 dB yap | {"do":"set_volume","tracks":["Davul"],"db":-6}
            nakaratı çoğalt | {"do":"repeat_section","section":"Nakarat"}
            köprüyü sil | {"do":"delete_section","section":"Köprü"}
            ~gitarı sağa al | {"do":"pan","tracks":["Gitar"],"to":50}
            vokale reverb ekle | {"do":"add_effect","tracks":["Vokal"],"effect":"reverb"}
            piyanonun sesini geri aç | {"do":"unmute","tracks":["Piyano"]}
            sadece davul ve bası dinlemek istiyorum | {"do":"solo","tracks":["Davul","Bas"]}
            tempoyu 100 yap | {"do":"tempo","bpm":100}
            bu kanalı sustur | {"do":"mute","tracks":["Bas"]}
            bastaki kompresörü kaldır | {"do":"remove_effect","tracks":["Bas"],"effect":"compressor"}
            kıtayı döngüye al | {"do":"loop_section","section":"Kıta"}
            5. ölçüden 8. ölçüye kadar döngü yap | {"do":"loop_bars","from":5,"to":8}
            şarkının sonunu 4 ölçüde yavaşça kısarak bitir | {"do":"fade_out","bars":4}
            yaylı ekle, uzun ve yumuşak notalar çalsın | {"do":"new_part","instrument":"strings"}
            kanalları dengele | {"do":"balance"}
            gitar kanalının adını Akustik yap | {"do":"rename","track":"Gitar","name":"Akustik"}
            piyano kanalını sil | {"do":"delete","tracks":["Piyano"]}
            bana bir fıkra anlat | {"do":"none"}
            nakaratı kıtadan önce çal | {"do":"move_section","section":"Nakarat","direction":"earlier"} | {"do":"move_section","section":"Kıta","direction":"later"}
            vokal hariç her şeyi sustur | {"do":"mute","all_except":["Vokal"]}
            ~vokali aç, gitarı kıs | {"do":"louder","tracks":["Vokal"],"db":4},{"do":"quieter","tracks":["Gitar"],"db":4}
            ~şarkıyı biraz hızlandır | {"do":"tempo","bpm":100}
            ~davullar çok bağırıyor, onları epey kısar mısın | {"do":"quieter","tracks":["Davul"],"db":8}
            ~geri vokaller duyulmuyor | {"do":"louder","tracks":["Geri Vokal"],"db":4}
            gitarı ortaya getir | {"do":"pan","tracks":["Gitar"],"to":0}
            vokale biraz yankı koy | {"do":"add_effect","tracks":["Vokal"],"effect":"delay"} | {"do":"add_effect","tracks":["Vokal"],"effect":"reverb"}
            girişi iki kere çalsın | {"do":"repeat_section","section":"Giriş"}
            bitişi kaldır | {"do":"delete_section","section":"Bitiş"}
            köprü nakarattan önce gelsin | {"do":"move_section","section":"Köprü","direction":"earlier"} | {"do":"move_section","section":"Nakarat","direction":"later"}
            şunu solo yap | {"do":"solo","tracks":["Bas"]}
            bas ve davulu 2 dB kıs | {"do":"quieter","tracks":["Bas","Davul"],"db":2}
            vokalleri sil | {"do":"delete","tracks":["Vokal","Geri Vokal"]}
            tempo 110 olsun ve nakaratı tekrar et | {"do":"tempo","bpm":110},{"do":"repeat_section","section":"Nakarat"}
            gitara distortion ekle | {"do":"add_effect","tracks":["Gitar"],"effect":"drive"}
            genel sesi 3 dB düşür | {"do":"quieter","tracks":["Master"],"db":3}
            tüm şarkıya ekolayzer koy | {"do":"add_effect","tracks":["Master"],"effect":"eq"}
            nakaratı sürekli çal ki üstüne çalışayım | {"do":"loop_section","section":"Nakarat"}
            döngüyü kapat | {"do":"stop_loop"}
            şarkıya saksafon ekler misin | {"do":"new_part","instrument":"woodwinds"}
            miks kötü geliyor, düzeyleri sen ayarla | {"do":"balance"}
            birinci kanalın ismi Ana Vokal olsun | {"do":"rename","track":"Vokal","name":"Ana Vokal"}
            yarın hava nasıl olacak | {"do":"none"}
            son 8 ölçüde ses yavaş yavaş azalsın | {"do":"fade_out","bars":8}
            ~gitarı sola, piyanoyu sağa yasla | {"do":"pan","tracks":["Gitar"],"to":-50},{"do":"pan","tracks":["Piyano"],"to":50}
            ~vokal dışındaki kanalları biraz kıs | {"do":"quieter","all_except":["Vokal"],"db":2}
            trompet kanalını sustur | {"do":"none"}
            vokal detone olmuş, düzelt | {"do":"tune","track":"Vokal"}
            davulun ritmi kaymış, vuruşlara oturt | {"do":"fix_timing","tracks":["Davul"]}
            vokale ikinci ses ekle | {"do":"add_harmony","track":"Vokal"}
            """#),
        Exam(name: "English, known", project: AssistantTests.project(bpm: 128, bars: 16, [
            AssistantTests.track("Kick", -4), AssistantTests.track("Snare", -6), AssistantTests.track("Lead Vox", -3, "reverb"), AssistantTests.track("Synth Pad", -9), AssistantTests.track("Strings", -10),
        ], [], all: true), requests: #"""
            ~make the lead vocal louder | {"do":"louder","tracks":["Lead Vox"],"db":4}
            add some echo to the synth pad | {"do":"add_effect","tracks":["Synth Pad"],"effect":"delay"}
            ~pan the strings slightly left | {"do":"pan","tracks":["Strings"],"to":-30}
            compress the kick and snare | {"do":"add_effect","tracks":["Kick","Snare"],"effect":"compressor"}
            slow it down to 120 | {"do":"tempo","bpm":120}
            add a funky bass line | {"do":"new_part","instrument":"bass"}
            repeat the chorus | {"do":"none"}
            stop looping | {"do":"stop_loop"}
            remove the reverb from the vocals and turn them up by 2 dB | {"do":"remove_effect","tracks":["Lead Vox"],"effect":"reverb"},{"do":"louder","tracks":["Lead Vox"],"db":2}
            mute everything except the drums | {"do":"mute","all_except":["Kick","Snare"]}
            fade in over the first two bars | {"do":"fade_in","bars":2}
            autotune the vocals | {"do":"tune","track":"Lead Vox"}
            tighten up the timing of the snare | {"do":"fix_timing","tracks":["Snare"]}
            """#),
        Exam(name: "Turkish, seen", project: AssistantTests.project(bpm: 84, bars: 40, [
            AssistantTests.track("Ana Ses", -1), AssistantTests.track("Koro 1", -7, pan: -0.4), AssistantTests.track("Koro 2", -7, pan: 0.4), AssistantTests.track("Kick", -4), AssistantTests.track("Trampet", -5), AssistantTests.track("Hi-hat", -12),
            AssistantTests.track("Bas Gitar", -5), AssistantTests.track("Ritim Gitar", -9), AssistantTests.track("Org", -11, pan: 0.6),
        ], [("Intro", 1), ("Verse 1", 5), ("Nakarat", 13), ("Verse 2", 21), ("Nakarat 2", 29), ("Outro", 37)], all: true), requests: #"""
            koroları 3 dB kıs | {"do":"quieter","tracks":["Koro 1","Koro 2"],"db":3}
            ~kick biraz daha duyulsun | {"do":"louder","tracks":["Kick"],"db":2}
            ~ritim gitarı sola yasla | {"do":"pan","tracks":["Ritim Gitar"],"to":-50}
            orgu sil | {"do":"delete","tracks":["Org"]}
            trampet ve hi-hat'i sustur | {"do":"mute","tracks":["Trampet","Hi-hat"]}
            sadece ana sesi duymak istiyorum | {"do":"solo","tracks":["Ana Ses"]}
            ana sese delay ekle | {"do":"add_effect","tracks":["Ana Ses"],"effect":"delay"}
            ikinci nakaratı sil | {"do":"delete_section","section":"Nakarat 2"}
            introyu döngüye al | {"do":"loop_section","section":"Intro"}
            tempoyu 90'a çıkar | {"do":"tempo","bpm":90}
            şarkı 2 ölçüde yavaşça açılarak başlasın | {"do":"fade_in","bars":2}
            ilk nakaratı iki kez çal | {"do":"repeat_section","section":"Nakarat"}
            bas gitarı -8 dB'ye getir | {"do":"set_volume","tracks":["Bas Gitar"],"db":-8}
            bas gitara kompresör, orga chorus ekle | {"do":"add_effect","tracks":["Bas Gitar"],"effect":"compressor"},{"do":"add_effect","tracks":["Org"],"effect":"chorus"}
            ritim gitarın adını Elektro yap | {"do":"rename","track":"Ritim Gitar","name":"Elektro"}
            outro bir önceki bölümle yer değiştirsin | {"do":"move_section","section":"Outro","direction":"earlier"} | {"do":"move_section","section":"Nakarat 2","direction":"later"}
            ~davulların hepsini biraz aç | {"do":"louder","tracks":["Kick","Trampet","Hi-hat"],"db":2}
            şarkıya keman ekle, hüzünlü olsun | {"do":"new_part","instrument":"strings"}
            miksi dengele | {"do":"balance"}
            org çok sağda kalmış, ortala | {"do":"pan","tracks":["Org"],"to":0}
            bana pizza söyle | {"do":"none"}
            9 ile 12. ölçüler arasını döngüye al | {"do":"loop_bars","from":9,"to":12}
            hepsini 2 dB kıs | {"do":"quieter","tracks":["Master"],"db":2} | {"do":"quieter","tracks":["Ana Ses","Koro 1","Koro 2","Kick","Trampet","Hi-hat","Bas Gitar","Ritim Gitar","Org"],"db":2}
            ana ses yer yer yanlış perdeden söylüyor, toparla | {"do":"tune","track":"Ana Ses"}
            bas gitar vuruşların gerisinde kalıyor, tam zamanında çalsın | {"do":"fix_timing","tracks":["Bas Gitar"]}
            ana sese bir üçlü üstten eşlik eden ses yap | {"do":"add_harmony","track":"Ana Ses"}
            ana sesi çiftle | {"do":"add_harmony","track":"Ana Ses"}
            ritim gitarı ızgaraya oturt ve biraz reverb ver | {"do":"fix_timing","tracks":["Ritim Gitar"]},{"do":"add_effect","tracks":["Ritim Gitar"],"effect":"reverb"}
            ana sesin s'leri çok keskin, yumuşat | {"do":"add_effect","tracks":["Ana Ses"],"effect":"de-esser"}
            korolara de-esser koy | {"do":"add_effect","tracks":["Koro 1","Koro 2"],"effect":"de-esser"}
            ana ses girince org kısılsın | {"do":"duck","tracks":["Org"],"under":"Ana Ses"}
            bas gitarı kick'e sidechain'le | {"do":"duck","tracks":["Bas Gitar"],"under":"Kick"}
            ana ses söylerken org geri çekilsin | {"do":"duck","tracks":["Org"],"under":"Ana Ses"}
            bas gitar kick'e yer açsın | {"do":"duck","tracks":["Bas Gitar"],"under":"Kick"}
            ana ses başlayınca ritim gitar ile org alçalsın | {"do":"duck","tracks":["Ritim Gitar","Org"],"under":"Ana Ses"}
            """#),
        Exam(name: "English, seen", project: AssistantTests.project(bpm: 140, bars: 32, [
            AssistantTests.track("Vocals", -2, "reverb"), AssistantTests.track("Drums", -3), AssistantTests.track("Bass", -5), AssistantTests.track("Keys", -8), AssistantTests.track("Guitar Solo", -6),
        ], [("Intro", 1), ("Verse", 5), ("Chorus", 13), ("Bridge", 21)], all: true), requests: #"""
            ~turn the drums down a lot | {"do":"quieter","tracks":["Drums"],"db":8}
            make the keys wider with a chorus effect | {"do":"add_effect","tracks":["Keys"],"effect":"chorus"}
            kill the bridge | {"do":"delete_section","section":"Bridge"}
            I only want to hear the bass and drums | {"do":"solo","tracks":["Bass","Drums"]}
            bring the guitar solo up 3 dB | {"do":"louder","tracks":["Guitar Solo"],"db":3}
            set the tempo to 132.5 | {"do":"tempo","bpm":132.5}
            loop the chorus | {"do":"loop_section","section":"Chorus"}
            swap the verse and the chorus | {"do":"move_section","section":"Verse","direction":"later"} | {"do":"move_section","section":"Chorus","direction":"earlier"}
            end the song with an 8 bar fade out | {"do":"fade_out","bars":8}
            take the reverb off the vocals | {"do":"remove_effect","tracks":["Vocals"],"effect":"reverb"}
            add some brass stabs | {"do":"new_part","instrument":"brass"}
            mute everything but the vocals | {"do":"mute","all_except":["Vocals"]}
            distort the bass a bit | {"do":"add_effect","tracks":["Bass"],"effect":"drive"}
            call the keys track Rhodes | {"do":"rename","track":"Keys","name":"Rhodes"}
            what time is it | {"do":"none"}
            make the whole song 1 dB quieter | {"do":"quieter","tracks":["Master"],"db":1} | {"do":"quieter","tracks":["Vocals","Drums","Bass","Keys","Guitar Solo"],"db":1}
            play the chorus twice and speed it up to 145 | {"do":"repeat_section","section":"Chorus"},{"do":"tempo","bpm":145}
            the singer is a bit flat, can you fix that | {"do":"tune","track":"Vocals"}
            quantize the drums | {"do":"fix_timing","tracks":["Drums"]}
            give the vocals a harmony a third above | {"do":"add_harmony","track":"Vocals"}
            the bass is rushing, put it on the beat | {"do":"fix_timing","tracks":["Bass"]}
            double the lead vocals | {"do":"add_harmony","track":"Vocals"}
            the vocals are too sibilant, tame them | {"do":"add_effect","tracks":["Vocals"],"effect":"de-esser"}
            duck the keys under the vocals | {"do":"duck","tracks":["Keys"],"under":"Vocals"}
            sidechain the bass to the drums | {"do":"duck","tracks":["Bass"],"under":"Drums"}
            the keys should make room when the vocals come in | {"do":"duck","tracks":["Keys"],"under":"Vocals"}
            """#),
        Exam(name: "Turkish, new", project: AssistantTests.project(bpm: 104, bars: 36, [
            AssistantTests.track("Solist", -2), AssistantTests.track("Geri Vokaller", -8), AssistantTests.track("Bağlama", -5, pan: 0.2), AssistantTests.track("Darbuka", -4), AssistantTests.track("Kontrbas", -6), AssistantTests.track("Akordeon", -9, "reverb"),
        ], [("Giriş", 1), ("Birinci Kıta", 5), ("Nakarat", 13), ("Ara", 21), ("Son Nakarat", 25)], all: true), selected: 2, requests: #"""
            bağlamada bir hışırtı var, temizle | {"do":"reduce_noise","tracks":["Bağlama"]}
            solistin kaydındaki klima uğultusunu al | {"do":"reduce_noise","tracks":["Solist"]}
            solistin sustuğu yerleri kes at | {"do":"remove_silence","tracks":["Solist"]}
            geri vokallerdeki boşlukları temizle | {"do":"remove_silence","tracks":["Geri Vokaller"]}
            akordeonu efektleriyle birlikte sese çevir | {"do":"to_audio","track":"Akordeon"}
            miksi sevdiğim bir şarkıya benzet | {"do":"match_tone"}
            ~darbuka çok geride kalmış, öne çıkar | {"do":"louder","tracks":["Darbuka"],"db":4}
            kontrbası 2 dB kıs | {"do":"quieter","tracks":["Kontrbas"],"db":2}
            ~bağlamayı biraz sola al | {"do":"pan","tracks":["Bağlama"],"to":-30}
            arayı sil | {"do":"delete_section","section":"Ara"}
            son nakaratı bir daha çal | {"do":"repeat_section","section":"Son Nakarat"}
            akordeonun reverb'ünü kaldır | {"do":"remove_effect","tracks":["Akordeon"],"effect":"reverb"}
            sadece solist ve bağlama çalsın | {"do":"solo","tracks":["Solist","Bağlama"]}
            darbuka tempoyu tutturamamış, düzelt | {"do":"fix_timing","tracks":["Darbuka"]}
            solist bazı notaları kaçırmış, akordunu düzelt | {"do":"tune","track":"Solist"}
            tempoyu 98'e indir | {"do":"tempo","bpm":98}
            birinci kıtada dönüp dursun | {"do":"loop_section","section":"Birinci Kıta"}
            kontrbasa kompresör koy, darbukayı da sustur | {"do":"add_effect","tracks":["Kontrbas"],"effect":"compressor"},{"do":"mute","tracks":["Darbuka"]}
            şarkıya bir piyano ekle | {"do":"new_part","instrument":"keyboard"}
            bana bir şiir yaz | {"do":"none"}
            solistin kulak tırmalayan s'lerini azalt | {"do":"add_effect","tracks":["Solist"],"effect":"de-esser"}
            geri vokallerde ş harfleri çok batıyor | {"do":"add_effect","tracks":["Geri Vokaller"],"effect":"de-esser"}
            solistin sesi varken akordeon arkada kalsın | {"do":"duck","tracks":["Akordeon"],"under":"Solist"}
            darbuka her vurduğunda kontrbas bir an insin | {"do":"duck","tracks":["Kontrbas"],"under":"Darbuka"}
            bağlama ile akordeon solisti ezmesin, o söyledikçe alçalsınlar | {"do":"duck","tracks":["Bağlama","Akordeon"],"under":"Solist"}
            """#),
        Exam(name: "English, new", project: AssistantTests.project(bpm: 118, bars: 24, [
            AssistantTests.track("Singer", -3), AssistantTests.track("Choir", -9), AssistantTests.track("Acoustic", -6, pan: -0.3), AssistantTests.track("Cajon", -5), AssistantTests.track("Upright Bass", -5, "compressor"),
        ], [("Verse", 1), ("Chorus", 9), ("Solo", 17)], all: true), requests: #"""
            there is a hum on the acoustic, get rid of it | {"do":"reduce_noise","tracks":["Acoustic"]}
            clean up the background noise on the singer | {"do":"reduce_noise","tracks":["Singer"]}
            strip the silence from the choir | {"do":"remove_silence","tracks":["Choir"]}
            bounce the upright bass in place | {"do":"to_audio","track":"Upright Bass"}
            make my mix sound like a reference track | {"do":"match_tone"}
            ~the cajon is too loud | {"do":"quieter","tracks":["Cajon"],"db":4}
            put the acoustic back in the center | {"do":"pan","tracks":["Acoustic"],"to":0}
            give the singer a gate | {"do":"add_effect","tracks":["Singer"],"effect":"gate"}
            drop the solo section | {"do":"delete_section","section":"Solo"}
            the choir is out of tune | {"do":"tune","track":"Choir"}
            play bars 9 to 12 in a loop | {"do":"loop_bars","from":9,"to":12}
            ~a bit faster please | {"do":"tempo","bpm":125}
            add a string section, very quiet and long | {"do":"new_part","instrument":"strings"}
            silence the cajon and raise the singer by 1 dB | {"do":"mute","tracks":["Cajon"]},{"do":"louder","tracks":["Singer"],"db":1}
            order me a taxi | {"do":"none"}
            the esses of the choir hurt my ears | {"do":"add_effect","tracks":["Choir"],"effect":"de-esser"}
            whenever the cajon hits, the upright bass should dip | {"do":"duck","tracks":["Upright Bass"],"under":"Cajon"}
            lower the choir whenever the singer sings | {"do":"duck","tracks":["Choir"],"under":"Singer"}
            """#),
        Exam(name: "Turkish band, seen", project: band(bpm: 92, bars: 32, [AssistantTests.track("Vokal", -2), AssistantTests.track("Elektro Gitar", -6)],
            [("Davul", "Gumusay:drums"), ("Bas", "Gumusay:synth-bass"), ("Piyano", "Gumusay:piano"), ("Yaylılar", "GM:48")], [("Kıta", 1), ("Nakarat", 9), ("Köprü", 17), ("Son", 25)], key: Key(note: 9, minor: true)), selected: 4, requests: #"""
            şarkıyı yarım ses pesleştir | {"do":"transpose","tracks":["Master"],"semitones":-1}
            şarkı bana çok tiz, iki yarım ses aşağı al | {"do":"transpose","tracks":["Master"],"semitones":-2}
            şarkıyı Do minöre taşı | {"do":"change_key","key":"C minor"}
            piyanoyu bir oktav yukarı al | {"do":"transpose","tracks":["Piyano"],"semitones":12}
            elektro gitarı amfiden geçir | {"do":"add_effect","tracks":["Elektro Gitar"],"effect":"amp"}
            tüm şarkıya limiter koy | {"do":"add_effect","tracks":["Master"],"effect":"limiter"}
            piyanoya tremolo ver | {"do":"add_effect","tracks":["Piyano"],"effect":"tremolo"}
            yaylılar daha geniş duyulsun | {"do":"add_effect","tracks":["Yaylılar"],"effect":"width"}
            piyano robot gibi çalıyor, insan çalmış gibi olsun | {"do":"play_notes","tracks":["Piyano"],"how":"human"}
            davula swing kat | {"do":"play_notes","tracks":["Davul"],"how":"swing"}
            piyanonun notalarını ızgaraya oturt | {"do":"play_notes","tracks":["Piyano"],"how":"on_grid"}
            yaylılar legato çalsın | {"do":"play_notes","tracks":["Yaylılar"],"how":"smooth"}
            şarkıyı çalışmak için yüzde 70 hızda çal | {"do":"practice","percent":70}
            gitar solosunu çıkaracağım, yarı hızda dinlet | {"do":"practice","percent":50}
            normal hıza dön | {"do":"practice","percent":100}
            tempoyu 80 yap | {"do":"tempo","bpm":80}
            şarkıyı biraz yavaşlat ama çalışmak için, proje değişmesin | {"do":"practice","percent":80} | {"do":"practice","percent":90}
            hicaz makamına geç | {"do":"makam","makam":"Hicaz","last_note":"as_written"}
            enstrümanları uşşak perdelerine göre akortla, karar re olsun | {"do":"makam","makam":"Uşşak","last_note":"D"}
            metronomu aç | {"do":"metronome_on"}
            klik sesini kapat | {"do":"metronome_off"}
            bası çoğalt | {"do":"duplicate","tracks":["Bas"]}
            bu hâlini "miks öncesi" diye sakla | {"do":"save_version","name":"miks öncesi"}
            elektro gitarı kopyala ve kopyasını sola al | {"do":"duplicate","tracks":["Elektro Gitar"]} | {"do":"none"}
            piyanoyu biraz daha yumuşak tuşeyle çal | {"do":"play_notes","tracks":["Piyano"],"how":"softer"}
            """#),
        Exam(name: "English band, seen", project: band(bpm: 124, bars: 32, [AssistantTests.track("Lead Vocal", -2), AssistantTests.track("Guitar", -6)],
            [("Drums", "GM:drums"), ("Bass", "GM:33"), ("Rhodes", "Gumusay:electric-piano"), ("Synth", "GM:81")], [("Verse", 1), ("Chorus", 9), ("Break", 25)], key: Key(note: 7, minor: false)), requests: #"""
            move the whole song up a semitone | {"do":"transpose","tracks":["Master"],"semitones":1}
            it is too high for me, take it down three semitones | {"do":"transpose","tracks":["Master"],"semitones":-3}
            put the song in E major | {"do":"change_key","key":"E major"}
            drop the synth an octave | {"do":"transpose","tracks":["Synth"],"semitones":-12}
            run the guitar through an amp | {"do":"add_effect","tracks":["Guitar"],"effect":"amp"}
            put a limiter on the master | {"do":"add_effect","tracks":["Master"],"effect":"limiter"}
            give the rhodes a phaser | {"do":"add_effect","tracks":["Rhodes"],"effect":"phaser"}
            the drums sound like a machine, humanize them | {"do":"play_notes","tracks":["Drums"],"how":"human"}
            quantize the rhodes | {"do":"play_notes","tracks":["Rhodes"],"how":"on_grid"}
            make the drums swing | {"do":"play_notes","tracks":["Drums"],"how":"swing"}
            play the synth staccato | {"do":"play_notes","tracks":["Synth"],"how":"short"}
            strum the rhodes chords | {"do":"play_notes","tracks":["Rhodes"],"how":"strummed"}
            play it at 60 percent so I can practice | {"do":"practice","percent":60}
            back to full speed | {"do":"practice","percent":100}
            turn on the click | {"do":"metronome_on"}
            duplicate the lead vocal | {"do":"duplicate","tracks":["Lead Vocal"]}
            save this version as rough mix | {"do":"save_version","name":"rough mix"}
            ~turn the synth down | {"do":"quieter","tracks":["Synth"],"db":4}
            """#),
        Exam(name: "Turkish band 2, seen", project: band(bpm: 76, bars: 24, [AssistantTests.track("Ayşe", -2), AssistantTests.track("Ud", -5)],
            [("Bendir", "Gumusay:hand-drums"), ("Kanun", "GM:15"), ("Org", "Gumusay:organ"), ("Kontrbas", "GM:32")], [("Giriş", 1), ("Söz", 5), ("Nakarat", 13)], key: Key(note: 2, minor: true)), selected: 1, requests: #"""
            bütün şarkıyı bir tam ses tizleştir | {"do":"transpose","tracks":["Master"],"semitones":2}
            Ayşe'nin sesine göre üç yarım ses indir şarkıyı | {"do":"transpose","tracks":["Master"],"semitones":-3}
            şarkının tonu Mi minör olsun | {"do":"change_key","key":"E minor"}
            orgu bir oktav aşağıdan çaldır | {"do":"transpose","tracks":["Org"],"semitones":-12}
            uda gitar amfisi ekle | {"do":"add_effect","tracks":["Ud"],"effect":"amp"}
            orga phaser koy | {"do":"add_effect","tracks":["Org"],"effect":"phaser"}
            org makine gibi duruyor, biraz canlandır | {"do":"play_notes","tracks":["Org"],"how":"human"}
            bendir vuruşlarını tam ızgaraya çek | {"do":"play_notes","tracks":["Bendir"],"how":"on_grid"}
            kanunu daha sert çalsın | {"do":"play_notes","tracks":["Kanun"],"how":"harder"}
            kontrbas notaları kısa kısa olsun | {"do":"play_notes","tracks":["Kontrbas"],"how":"short"}
            kulaktan çıkarmak istiyorum, yüzde 60 hızla çal | {"do":"practice","percent":60}
            saba makamında çalalım | {"do":"makam","makam":"Saba","last_note":"as_written"}
            makamı kaldır, piyano akordu olsun | {"do":"makam","makam":"none","last_note":"as_written"}
            metronom çalsın | {"do":"metronome_on"}
            kanun kanalının bir kopyasını çıkar | {"do":"duplicate","tracks":["Kanun"]}
            şu anki hâlini "ilk deneme" adıyla kaydet | {"do":"save_version","name":"ilk deneme"}
            ~udu biraz kıs | {"do":"quieter","tracks":["Ud"],"db":2}
            nakaratı döngüye al ve yarı hızda çal | {"do":"loop_section","section":"Nakarat"},{"do":"practice","percent":50}
            """#),
        Exam(name: "English band 2, seen", project: band(bpm: 100, bars: 24, [AssistantTests.track("Tom's Voice", -2), AssistantTests.track("Strat", -6)],
            [("Kit", "Gumusay:drums"), ("Sub", "Gumusay:synth-bass"), ("Grand", "Gumusay:piano"), ("Pads", "GM:89")], [("Intro", 1), ("Verse", 5), ("Hook", 13)], key: Key(note: 4, minor: true)), requests: #"""
            transpose everything two semitones up | {"do":"transpose","tracks":["Master"],"semitones":2}
            can we do this song in A minor | {"do":"change_key","key":"A minor"}
            play the grand one octave higher | {"do":"transpose","tracks":["Grand"],"semitones":12}
            I want the strat to sound like it is played through a tube amp | {"do":"add_effect","tracks":["Strat"],"effect":"amp"}
            make the pads wider | {"do":"add_effect","tracks":["Pads"],"effect":"width"}
            add tremolo to the strat | {"do":"add_effect","tracks":["Strat"],"effect":"tremolo"}
            the grand is too robotic | {"do":"play_notes","tracks":["Grand"],"how":"human"}
            snap the sub to the grid | {"do":"play_notes","tracks":["Sub"],"how":"on_grid"}
            the pads should be legato | {"do":"play_notes","tracks":["Pads"],"how":"smooth"}
            give the kit a swing feel | {"do":"play_notes","tracks":["Kit"],"how":"swing"}
            slow it to 75% while I learn the solo | {"do":"practice","percent":75}
            switch the metronome off | {"do":"metronome_off"}
            make a copy of the strat track | {"do":"duplicate","tracks":["Strat"]}
            keep this state as "before vocals" | {"do":"save_version","name":"before vocals"}
            ~set the song a little faster | {"do":"tempo","bpm":110}
            loop the hook at half speed | {"do":"loop_section","section":"Hook"},{"do":"practice","percent":50}
            """#),
        Exam(name: "Turkish mix, new", project: band(bpm: 110, bars: 40, [AssistantTests.track("Kerem", -3), AssistantTests.track("Bas Gitar", -5), AssistantTests.track("Keman", -8, pan: 0.5)],
            [("Synth", "GM:81"), ("Ritim", "Gumusay:drums"), ("Klavye", "Gumusay:electric-piano")], [("Giriş", 1), ("Kıta 1", 5), ("Nakarat", 13), ("Kıta 2", 21), ("Final", 33)], key: Key(note: 5, minor: false)), selected: 5, requests: #"""
            parça benim sesime alçak kalıyor, iki yarım ses yükselt | {"do":"transpose","tracks":["Master"],"semitones":2}
            bunu La minörden söyleyelim | {"do":"change_key","key":"A minor"}
            klavyeyi bir oktav indir | {"do":"transpose","tracks":["Klavye"],"semitones":-12}
            kemanın sesi stereoda daha yayılsın | {"do":"add_effect","tracks":["Keman"],"effect":"width"}
            bas gitara amfi tak | {"do":"add_effect","tracks":["Bas Gitar"],"effect":"amp"}
            synth çok mekanik, biraz insansı olsun | {"do":"play_notes","tracks":["Synth"],"how":"human"}
            klavye notaları birbirine bağlı çalınsın | {"do":"play_notes","tracks":["Klavye"],"how":"smooth"}
            ritmi biraz swingli yap | {"do":"play_notes","tracks":["Ritim"],"how":"swing"}
            klavyeye daha nazik basılsın | {"do":"play_notes","tracks":["Klavye"],"how":"softer"}
            provada kullanacağım, yüzde 80 hızda çalsın | {"do":"practice","percent":80}
            yavaş çalma bitsin, asıl hızına dönelim | {"do":"practice","percent":100}
            metronomu sustur | {"do":"metronome_off"}
            rast makamına göre ayarla | {"do":"makam","makam":"Rast","last_note":"as_written"}
            synth kanalından bir tane daha yap | {"do":"duplicate","tracks":["Synth"]}
            Kerem'in nefes aralarını temizle, sessizlik kalmasın | {"do":"remove_silence","tracks":["Kerem"]}
            Kerem konuşurken klavye geriye çekilsin | {"do":"duck","tracks":["Klavye"],"under":"Kerem"}
            finali iki kere çal | {"do":"repeat_section","section":"Final"}
            ikinci kıtayı at | {"do":"delete_section","section":"Kıta 2"}
            ~kemanı biraz öne al | {"do":"louder","tracks":["Keman"],"db":2}
            kemanı tam ortaya koy ve reverb ver | {"do":"pan","tracks":["Keman"],"to":0},{"do":"add_effect","tracks":["Keman"],"effect":"reverb"}
            Kerem dışında herkesi sustur | {"do":"mute","all_except":["Kerem"]}
            şarkının bu hâlini "akşam" ismiyle sakla | {"do":"save_version","name":"akşam"}
            araba fiyatları ne kadar | {"do":"none"}
            şarkı 6 ölçüde sönerek bitsin | {"do":"fade_out","bars":6}
            """#),
        Exam(name: "English mix, new", project: band(bpm: 96, bars: 32, [AssistantTests.track("Maria", -3), AssistantTests.track("Banjo", -7, pan: -0.4)],
            [("Organ", "Gumusay:organ"), ("Beat", "Gumusay:drums"), ("Low End", "Gumusay:synth-bass")], [("Intro", 1), ("Verse", 5), ("Refrain", 13), ("Outro", 29)], key: Key(note: 2, minor: false)), requests: #"""
            Maria can't reach the high notes, lower the song by two semitones | {"do":"transpose","tracks":["Master"],"semitones":-2}
            change the key to F major | {"do":"change_key","key":"F major"}
            the organ should sound wider | {"do":"add_effect","tracks":["Organ"],"effect":"width"}
            put the banjo through a guitar amp | {"do":"add_effect","tracks":["Banjo"],"effect":"amp"}
            play the organ softer, I mean the touch | {"do":"play_notes","tracks":["Organ"],"how":"softer"}
            make the low end notes short | {"do":"play_notes","tracks":["Low End"],"how":"short"}
            the beat feels stiff, loosen it up | {"do":"play_notes","tracks":["Beat"],"how":"human"}
            let me rehearse at 70 percent speed | {"do":"practice","percent":70}
            normal speed again please | {"do":"practice","percent":100}
            give me a click | {"do":"metronome_on"}
            copy the banjo track | {"do":"duplicate","tracks":["Banjo"]}
            cut out the pauses in Maria's track | {"do":"remove_silence","tracks":["Maria"]}
            the organ should get out of the way when Maria sings | {"do":"duck","tracks":["Organ"],"under":"Maria"}
            repeat the refrain | {"do":"repeat_section","section":"Refrain"}
            ~bring the banjo down a little and pan it right | {"do":"quieter","tracks":["Banjo"],"db":2},{"do":"pan","tracks":["Banjo"],"to":50}
            only the beat and the low end, please | {"do":"solo","tracks":["Beat","Low End"]}
            who won the match yesterday | {"do":"none"}
            keep a copy of the song as "take one" | {"do":"save_version","name":"take one"}
            """#),
        Exam(name: "Turkish windows, new", project: band(bpm: 92, bars: 24, [AssistantTests.track("Deniz", -2), AssistantTests.track("Akustik", -6)],
            [("Piyano", "Gumusay:electric-piano"), ("Yaylı", "Gumusay:strings"), ("Vurmalı", "Gumusay:drums")], [("Kıta", 1), ("Nakarat", 9)], key: Key(note: 9, minor: true)), requests: #"""
            arkaya rock grubu ekle | {"do":"band","style":"rock","chords":""}
            Am Dm G C akorlarıyla pop bir altyapı yap | {"do":"band","style":"pop","chords":"Am | Dm | G | C"}
            bana lo-fi tarzında bir eşlik orkestrası kur | {"do":"band","style":"lofi","chords":""}
            disko grubu çalsın | {"do":"band","style":"disco","chords":""}
            yaylıyı dondur | {"do":"freeze","tracks":["Yaylı"]}
            mac'im zorlanıyor, piyanoyla yaylıyı dondurur musun | {"do":"freeze","tracks":["Piyano","Yaylı"]}
            bu şarkının notalarını görmek istiyorum | {"do":"open","window":"sheet_music"}
            arkadaşıma vermek için partisini nota olarak yazdır | {"do":"open","window":"sheet_music"}
            Deniz'in söylediği sözleri çıkar | {"do":"open","window":"lyrics"}
            gitarımı akort edeceğim | {"do":"open","window":"tuner"}
            şarkımı sevdiğim bir parçayla karşılaştırarak dinlet | {"do":"open","window":"compare"}
            ses yüksekliğini ölç, LUFS değerini merak ediyorum | {"do":"open","window":"loudness"}
            şarkıyı dosyaya aktar | {"do":"open","window":"export"}
            sadece bir keman ekle, uzun notalar çalsın | {"do":"new_part","instrument":"strings"}
            ~yaylıyı biraz kıs | {"do":"quieter","tracks":["Yaylı"],"db":2}
            Deniz detone olmuş, düzelt | {"do":"tune","track":"Deniz"}
            """#),
        Exam(name: "English windows, new", project: band(bpm: 118, bars: 24, [AssistantTests.track("Nora", -2), AssistantTests.track("Acoustic", -6)],
            [("Wurli", "Gumusay:electric-piano"), ("Lead", "Gumusay:lead"), ("Kit", "Gumusay:drums")], [("Verse", 1), ("Chorus", 9)], key: Key(note: 0, minor: false)), requests: #"""
            give me a rock band to play along with | {"do":"band","style":"rock","chords":""}
            add a disco backing track with Am, F, C and G | {"do":"band","style":"disco","chords":"Am | F | C | G"}
            I'd like a bossa nova group behind Nora | {"do":"band","style":"bossa-nova","chords":""}
            freeze the lead, my Mac is struggling | {"do":"freeze","tracks":["Lead"]}
            freeze the wurli and the kit | {"do":"freeze","tracks":["Wurli","Kit"]}
            show me the sheet music | {"do":"open","window":"sheet_music"}
            I want to print the notes for the pianist | {"do":"open","window":"sheet_music"}
            transcribe what Nora is singing | {"do":"open","window":"lyrics"}
            open the tuner | {"do":"open","window":"tuner"}
            compare my mix with a commercial song | {"do":"open","window":"compare"}
            what is the loudness of this song | {"do":"open","window":"loudness"}
            save the song as a WAV file | {"do":"open","window":"export"}
            let me look through my loops | {"do":"open","window":"sounds"}
            only add a bass, funky and simple | {"do":"new_part","instrument":"bass"}
            ~the kit is too loud | {"do":"quieter","tracks":["Kit"],"db":4}
            Nora is out of tune | {"do":"tune","track":"Nora"}
            """#),
        Exam(name: "Turkish sounds, new", project: spoken(band(bpm: 104, bars: 24, [AssistantTests.track("Zeynep", -2), AssistantTests.track("Saz", -6)],
            [("Kick", "Gumusay:drums"), ("Trampet", "Gumusay:drums"), ("Bas", "Gumusay:synth-bass"), ("Rhodes", "Gumusay:electric-piano")], [("Kıta", 1), ("Nakarat", 9)], key: Key(note: 9, minor: true)), folder: "Ritim", of: [2, 3]), requests: #"""
            Zeynep'in sesi daha sıcak duyulsun | {"do":"sound","tracks":["Zeynep"],"like":"warm_voice"}
            Zeynep eski bir telefondan konuşuyormuş gibi olsun | {"do":"sound","tracks":["Zeynep"],"like":"telephone"}
            Zeynep'e rüya gibi, uçuk bir ses ver | {"do":"sound","tracks":["Zeynep"],"like":"dreamy_voice"}
            saz güzel bir akustik tınıya kavuşsun | {"do":"sound","tracks":["Saz"],"like":"acoustic"}
            bas küçük hoparlörlerde de duyulsun, biraz kirli olsun | {"do":"sound","tracks":["Bas"],"like":"dirty_bass"}
            şarkının geneline hafif bir cila çek | {"do":"sound","tracks":["Master"],"like":"light_polish"}
            sazla rhodes'u "Melodi" klasörüne koy | {"do":"folder","tracks":["Saz","Rhodes"],"name":"Melodi"}
            ritim klasörünü kaldır, kanallar dursun | {"do":"remove_folder","folder":"Ritim"}
            ritim klasöründekileri sustur | {"do":"mute","tracks":["Kick","Trampet"]}
            metronom nasıl açılır | {"do":"help","about":"metronom"}
            ses kartı ayarını nereden yapıyorum | {"do":"help","about":"ses kartı"} | {"do":"help","about":"kart"} | {"do":"help","about":"ayar"}
            projeye bir video eklemek istiyorum | {"do":"open","window":"add_video"}
            filmi altyazıyla birlikte dışa aktar | {"do":"open","window":"save_video"}
            Zeynep'in konuşmasındaki ıı'ları ve tekrarları temizle | {"do":"open","window":"clean_speech"}
            Zeynep'e reverb ekle | {"do":"add_effect","tracks":["Zeynep"],"effect":"reverb"}
            ~bas çok yüksek | {"do":"quieter","tracks":["Bas"],"db":4}
            """#),
        Exam(name: "English sounds, new", project: spoken(band(bpm: 124, bars: 24, [AssistantTests.track("Ella", -2), AssistantTests.track("Les Paul", -6)],
            [("Kick", "Gumusay:drums"), ("Clap", "Gumusay:drums"), ("Bassline", "Gumusay:synth-bass"), ("Wurli", "Gumusay:electric-piano")], [("Verse", 1), ("Chorus", 9)], key: Key(note: 0, minor: false)), folder: "Beat", of: [2, 3]), requests: #"""
            I want Ella to sound warm and close | {"do":"sound","tracks":["Ella"],"like":"warm_voice"}
            make Ella sound like she is on the phone | {"do":"sound","tracks":["Ella"],"like":"telephone"}
            the Les Paul needs a heavy metal sound | {"do":"sound","tracks":["Les Paul"],"like":"metal_rhythm"}
            give the Les Paul a rock lead tone | {"do":"sound","tracks":["Les Paul"],"like":"rock_solo"}
            a solid tight sound for the bassline | {"do":"sound","tracks":["Bassline"],"like":"solid_bass"}
            make the whole song warmer and louder | {"do":"sound","tracks":["Master"],"like":"warm_and_loud"}
            put the Les Paul and the wurli in a folder called Harmony | {"do":"folder","tracks":["Les Paul","Wurli"],"name":"Harmony"}
            remove the beat folder but not the tracks | {"do":"remove_folder","folder":"Beat"}
            ~turn down everything in the beat folder | {"do":"quieter","tracks":["Kick","Clap"],"db":4}
            how do I record with a microphone | {"do":"help","about":"record"} | {"do":"help","about":"microphone"}
            where do I find the metronome | {"do":"help","about":"metronome"}
            I'd like to load a video and write music to it | {"do":"open","window":"add_video"}
            save the film with subtitles | {"do":"open","window":"save_video"}
            take out all the ums and long pauses when Ella talks | {"do":"open","window":"clean_speech"}
            add a compressor to Ella | {"do":"add_effect","tracks":["Ella"],"effect":"compressor"}
            pan the wurli a bit to the left | {"do":"pan","tracks":["Wurli"],"to":-30}
            """#),
        Exam(name: "Turkish songs, new", project: band(bpm: 92, bars: 16, [AssistantTests.track("Emre", -2), AssistantTests.track("Ağız ritmi", -6)],
            [("Davul", "Gumusay:drums"), ("Bas", "Gumusay:synth-bass"), ("Piyano", "Gumusay:electric-piano")], [("Kıta", 1), ("Nakarat", 9)], key: Key(note: 9, minor: true)), requests: #"""
            bu birkaç ölçüden komple bir şarkı kur | {"do":"build_song","kind":"pop"}
            döngümü balada dönüştür, girişi ve nakaratı olsun | {"do":"build_song","kind":"ballad"}
            instagram videosu için kısa bir şarkı yap bundan | {"do":"build_song","kind":"short"}
            nakarata girerken davul atak yapsın | {"do":"fill_into","section":"Nakarat"}
            6. ölçüye "piyano çok yoğun" diye not düş | {"do":"comment","text":"piyano çok yoğun","bar":6}
            not et: Emre'nin sözleri değişecek | {"do":"comment","text":"Emre'nin sözleri değişecek","bar":0}
            az önce çaldığım melodiyi yakala | {"do":"capture"}
            kayıt tuşuna basmayı unuttum, çaldığım kaybolmasın | {"do":"capture"}
            ağız ritmini davula çevir | {"do":"beatbox","track":"Ağız ritmi"}
            başka bir projemden kanal almak istiyorum | {"do":"open","window":"other_project"}
            nakaratı bir kez daha çal | {"do":"repeat_section","section":"Nakarat"}
            rock grubu eşlik etsin | {"do":"band","style":"rock","chords":""}
            projenin bu hâlini "Taslak" diye sakla | {"do":"save_version","name":"Taslak"}
            ~piyanoyu biraz kıs | {"do":"quieter","tracks":["Piyano"],"db":2}
            """#),
        Exam(name: "English songs, new", project: band(bpm: 126, bars: 16, [AssistantTests.track("Maya", -2), AssistantTests.track("Mouth beat", -6)],
            [("Kit", "Gumusay:drums"), ("Sub", "Gumusay:synth-bass"), ("Stabs", "Gumusay:electric-piano")], [("Verse", 1), ("Chorus", 9)], key: Key(note: 0, minor: false)), requests: #"""
            build a complete song from these bars | {"do":"build_song","kind":"pop"}
            make a techno track with a drop out of this loop | {"do":"build_song","kind":"dance"}
            turn what I have into a hip-hop song with two verses | {"do":"build_song","kind":"rap"}
            put a fill in front of the chorus | {"do":"fill_into","section":"Chorus"}
            add a comment at bar 7 saying the stabs are too long | {"do":"comment","text":"the stabs are too long","bar":7}
            write down that Maya has to sing the second verse again | {"do":"comment","text":"Maya has to sing the second verse again","bar":0}
            capture what I just played | {"do":"capture"}
            that was nice, but I wasn't recording. can you keep it? | {"do":"capture"}
            convert the mouth beat into drums | {"do":"beatbox","track":"Mouth beat"}
            my friend sent me a project, take the tracks from it | {"do":"open","window":"other_project"}
            show me the comments | {"do":"open","window":"comments"}
            add a string part, long and soft | {"do":"new_part","instrument":"strings"}
            loop the chorus | {"do":"loop_section","section":"Chorus"}
            end with a fade over 4 bars | {"do":"fade_out","bars":4}
            """#),
        Exam(name: "Turkish folders, new", project: spoken(band(bpm: 98, bars: 16, [AssistantTests.track("Deniz", -2), AssistantTests.track("Kemençe", -6)],
            [("Tef", "Gumusay:drums"), ("Bendir", "Gumusay:drums"), ("Bas", "Gumusay:synth-bass"), ("Org", "Gumusay:electric-piano")], [("Kıta", 1), ("Nakarat", 9)], key: Key(note: 9, minor: true)), folder: "Vurmalılar", of: [2, 3]), requests: #"""
            ~vurmalılar klasörü çok yüksek, biraz al | {"do":"quieter","tracks":["Tef","Bendir"],"db":2}
            yalnız vurmalılar klasörü çalsın | {"do":"solo","tracks":["Tef","Bendir"]}
            vurmalılar klasörünü sil ama içindeki kanallar kalsın | {"do":"remove_folder","folder":"Vurmalılar"}
            vurmalılar klasörünün tamamına kompresör koy | {"do":"add_effect","tracks":["Tef","Bendir"],"effect":"compressor"}
            Deniz'le kemençeyi "Solistler" klasöründe birleştir | {"do":"folder","tracks":["Deniz","Kemençe"],"name":"Solistler"}
            klasördeki tefi sustur | {"do":"mute","tracks":["Tef"]}
            ~orgu biraz aç | {"do":"louder","tracks":["Org"],"db":2}
            basa dokunma, vurmalılar klasörünü sağa al | {"do":"pan","tracks":["Tef","Bendir"],"to":50} | {"do":"pan","tracks":["Tef","Bendir"],"to":30} | {"do":"pan","tracks":["Tef","Bendir"],"to":100}
            """#),
        Exam(name: "English folders, new", project: spoken(band(bpm: 118, bars: 16, [AssistantTests.track("Lead", -2), AssistantTests.track("Double", -6)],
            [("Kit", "Gumusay:drums"), ("Bass", "Gumusay:synth-bass"), ("Pad", "Gumusay:electric-piano"), ("Pluck", "Gumusay:electric-piano")], [("Verse", 1), ("Chorus", 9)], key: Key(note: 0, minor: false)), folder: "Voices", of: [0, 1]), requests: #"""
            mute everything in the voices folder | {"do":"mute","tracks":["Lead","Double"]}
            ~bring the voices folder up a bit | {"do":"louder","tracks":["Lead","Double"],"db":2}
            I only want to hear the voices folder | {"do":"solo","tracks":["Lead","Double"]}
            dissolve the voices folder | {"do":"remove_folder","folder":"Voices"}
            put some reverb on the voices folder | {"do":"add_effect","tracks":["Lead","Double"],"effect":"reverb"}
            make a folder named Keys with the pad and the pluck | {"do":"folder","tracks":["Pad","Pluck"],"name":"Keys"}
            ~the double is too loud | {"do":"quieter","tracks":["Double"],"db":4}
            mute all but the voices folder | {"do":"mute","all_except":["Lead","Double"]}
            """#),
    ]
}
