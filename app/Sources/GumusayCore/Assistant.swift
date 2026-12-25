// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Something that the assistant can do in a project. The model only chooses
/// among these; the app checks them, shows them and carries them out.
public enum ProjectCommand: Equatable, Sendable {
    case changeLevel([UUID], by: Double)
    case setLevel([UUID], to: Double)
    /// From -1 to 1.
    case pan([UUID], to: Double)
    case mute([UUID], Bool)
    case solo([UUID], Bool)
    case rename(UUID, String)
    case removeTracks([UUID])
    /// One of our effects.
    case addEffect([UUID], plugin: String)
    case duck([UUID], under: UUID)
    case removeEffect([UUID], plugin: String)
    case tempo(Double)
    case repeatSection(UUID)
    case cutSection(UUID)
    case moveSection(UUID, later: Bool)
    case loopSection(UUID)
    /// Counted from 1, as in the ruler; both bars are played.
    case loopBars(ClosedRange<Int>)
    case stopLoop
    /// In semitones.
    case transpose([UUID], by: Int)
    /// Of the tracks that have notes.
    case playNotes([UUID], NoteFeel)
    /// nil is the piano again.
    case tuneTo(Intonation?)
    case duplicate([UUID])
    /// These are not in the project: how fast it plays to practise, and the
    /// click.
    case practise(speed: Double)
    case metronome(Bool)
    /// Of the whole song, in bars.
    case fadeIn(Double)
    case fadeOut(Double)
    /// These open a window in which the user decides, or take a while.
    case play(PartInstrument, style: String)
    case balance
    /// Of what was sung or played on a track with audio.
    case correctPitch(UUID)
    case correctTiming([UUID])
    case addHarmony(UUID)
    case reduceNoise([UUID])
    case removeSilence([UUID])
    /// A track with its effects into one recording.
    case toAudio(UUID)
    /// Of the whole song, near to that of a file.
    case matchTone
    /// Saves it, which can need a name for the project.
    case keepVersion(String)
    /// Drums, bass and chords in a style; nil: the chords that the song has,
    /// or those that the window offers.
    case band(String, chords: String?)
    /// Lets recordings play in place of instruments and effects, or not.
    case freeze([UUID])
    case thaw([UUID])
    /// Into a new folder.
    case folder([UUID], name: String)
    /// Its tracks stay.
    case removeFolder(UUID)
    /// A ready chain of effects in place of theirs; what the model calls it.
    case sound([UUID], String)
    case open(Window)
    /// What the help says about this.
    case help(String)
    /// A whole song from the loop, in one of the forms.
    case song(String)
    /// The drums lead over to a section.
    case fill(into: UUID)
    /// A comment, at a bar counted from 1 or about the whole song.
    case remark(String, bar: Int?)
    /// What was just played becomes a clip.
    case capture
    /// The hits of a recording become drums.
    case beatbox(UUID)

    /// What somebody else than the assistant does best.
    public enum Window: String, CaseIterable, Sendable {
        case sheetMusic = "sheet_music", songSheet = "song_sheet", lyricVideo = "lyric_video", lyrics, compare, loudness, tuner, sounds, export
        case addVideo = "add_video", saveVideo = "save_video", cleanSpeech = "clean_speech"
        case otherProject = "other_project", remarks = "comments"

        public var name: String {
            switch self {
            case .sheetMusic: L("Nota kâğıdını aç")
            case .songSheet: L("Şarkı kâğıdını aç")
            case .lyricVideo: L("Söz videosu penceresini aç")
            case .lyrics: L("Sözleri dinleyip yazmayı aç")
            case .compare: L("Miksi bir referans şarkıyla karşılaştır")
            case .loudness: L("Ses ölçerini aç")
            case .tuner: L("Akort aletini aç")
            case .sounds: L("Ses tarayıcısını aç")
            case .export: L("Dışa aktarma penceresini aç")
            case .addVideo: L("Bir video dosyası seçip projeye ekle")
            case .saveVideo: L("Videoyu altyazı ve biçim seçerek dışa aktar")
            case .cleanSpeech: L("Konuşmayı temizleme penceresini aç")
            case .otherProject: L("Başka bir projeden kanal al")
            case .remarks: L("Şarkıdaki notları aç")
            }
        }
    }

    /// Otherwise there is nothing to undo.
    public var changesProject: Bool {
        switch self {
        case .practise, .metronome: false
        default: !asks
        }
    }

    /// Whether it needs a window, and so comes last.
    public var asks: Bool {
        switch self {
        case .play, .balance, .correctPitch, .correctTiming, .addHarmony, .reduceNoise, .removeSilence, .toAudio, .matchTone, .keepVersion, .band, .freeze, .open, .help, .song, .capture, .beatbox: true
        default: false
        }
    }
}

/// The language model that understands requests. It belongs neither to the
/// repository nor to the app.
public enum AssistantModel {
    public static let author = "Alibaba Cloud (Qwen3 4B)"
    public static let license = "Apache-2.0"
    /// In bytes; the service checks the SHA-256 of each file.
    public static let downloadSize: Int64 = 2_274_446_120
    public static let source = URL(string: "https://huggingface.co/mlx-community/Qwen3-4B-4bit")!
    public static let licenseSource = URL(string: "https://huggingface.co/Qwen/Qwen3-4B/blob/main/LICENSE")!
}

/// Turns a request in the user's own words into commands, with a language
/// model that runs on the Mac.
public enum Assistant {
    public static let effects = ["eq", "compressor", "gate", "reverb", "delay", "chorus", "drive", "de-esser", "amp", "limiter", "tremolo", "phaser", "width"]

    /// The karar as it is usually written, and no makam at all.
    private static let written = "as_written", piano = "none"

    // MARK: What the model may write

    /// What the model calls the tracks and sections of a project: by their
    /// names, because it mixes numbers up. All are different, and none has a
    /// letter with a meaning in JSON or in the forms.
    struct Names {
        static let master = "Master"
        var tracks: [(name: String, id: UUID)] = []
        var sections: [(name: String, id: UUID)] = []
        var folders: [(name: String, id: UUID)] = []

        init(_ project: Project) {
            func different(_ all: [(String, UUID)], besides: Set<String>, unnamed: String) -> [(name: String, id: UUID)] {
                var known = besides
                return all.map { text, id in
                    let kept = text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || "\"\\<>|".unicodeScalars.contains($0) ? " " : String($0) }.joined()
                    let plain = String(kept.prefix(60)).trimmingCharacters(in: .whitespaces), name = plain.isEmpty ? unnamed : plain
                    let free = known.contains(name) ? (2...).lazy.map { "\(name) (\($0))" }.first { !known.contains($0) }! : name
                    known.insert(free)
                    return (free, id)
                }
            }
            tracks = different(project.tracks.map { ($0.name, $0.id) }, besides: [Self.master], unnamed: "Track")
            sections = different(project.sections.map { ($0.name, $0.id) }, besides: [], unnamed: "Section")
            // They can stand among the tracks, so none is called like one.
            folders = different(project.folders.map { ($0.name, $0.id) }, besides: Set([Self.master] + tracks.map(\.name)), unnamed: "Folder")
        }

        /// With the tracks of a folder in the place of its name.
        func opened(_ wanted: [String], in project: Project) -> [String] {
            wanted.flatMap { name -> [String] in
                guard let folder = folders.first(where: { $0.name == name }) else { return [name] }
                let inside = project.tracks(in: folder.id).map { tracks[$0].name }
                return inside.isEmpty ? [name] : inside
            }
        }
    }

    /// The only forms that a command can have in a project. The service lets
    /// the model write nothing else: a list of these, in which `<number>` is a
    /// number, `<text>` a text, `<=a|b>` one of these words and `<+a|b>` a
    /// list of them.
    public static func forms(for project: Project) -> [String] {
        let names = Names(project), tracks = names.tracks.map(\.name).joined(separator: "|"), sections = names.sections.map(\.name).joined(separator: "|")
        // Several tracks, which can be named by their folder.
        let several = (names.tracks + names.folders).map(\.name).joined(separator: "|")
        // With the whole song among them, or without it.
        let any = tracks.isEmpty ? #""tracks":<+\#(Names.master)>"# : #""tracks":<+\#(Names.master)|\#(several)>"#
        var forms = [any]
        if !tracks.isEmpty { forms.append(#""all_except":<+\#(several)>"#) }
        forms = forms.flatMap { which in [
            #"{"do":"<=louder|quieter|set_volume>",\#(which),"db":<number>}"#,
            #"{"do":"pan",\#(which),"to":<number>}"#,
            #"{"do":"transpose",\#(which),"semitones":<number>}"#,
            #"{"do":"<=add_effect|remove_effect>",\#(which),"effect":"<=\#(effects.joined(separator: "|"))>"}"#,
            #"{"do":"sound",\#(which),"like":"<=\#(EffectChain.Kind.allCases.flatMap(\.words).joined(separator: "|"))>"}"#,
        ] }
        if !tracks.isEmpty {
            forms += [
                #"{"do":"<=mute|unmute|solo|unsolo|delete|duplicate|fix_timing|reduce_noise|soften_s|remove_silence|freeze|unfreeze>","tracks":<+\#(several)>}"#,
                #"{"do":"<=mute|unmute|solo|unsolo|delete>","all_except":<+\#(several)>}"#,
                #"{"do":"rename","track":"<=\#(tracks)>","name":<text>}"#,
                #"{"do":"folder","tracks":<+\#(several)>,"name":<text>}"#,
                #"{"do":"play_notes","tracks":<+\#(several)>,"how":"<=\#(NoteFeel.allCases.map(\.rawValue).joined(separator: "|"))>"}"#,
                #"{"do":"<=tune|add_harmony|to_audio|beatbox>","track":"<=\#(tracks)>"}"#,
            ]
            if project.tracks.count > 1 {
                forms += [
                    #"{"do":"duck","tracks":<+\#(several)>,"under":"<=\#(tracks)>"}"#,
                    #"{"do":"duck","all_except":<+\#(several)>,"under":"<=\#(tracks)>"}"#,
                ]
            }
        }
        if !sections.isEmpty {
            forms += [
                #"{"do":"<=repeat_section|delete_section|loop_section|fill_into>","section":"<=\#(sections)>"}"#,
                #"{"do":"move_section","section":"<=\#(sections)>","direction":"<=earlier|later>"}"#,
            ]
        }
        if !names.folders.isEmpty { forms.append(#"{"do":"remove_folder","folder":"<=\#(names.folders.map(\.name).joined(separator: "|"))>"}"#) }
        return forms + [
            #"{"do":"tempo","bpm":<number>}"#,
            #"{"do":"loop_bars","from":<number>,"to":<number>}"#,
            #"{"do":"<=fade_in|fade_out>","bars":<number>}"#,
            #"{"do":"new_part","instrument":"<=\#(PartInstrument.allCases.map(\.rawValue).joined(separator: "|"))>","style":<text>}"#,
            #"{"do":"change_key","key":"<=\#(Key.all.map(\.text).joined(separator: "|"))>"}"#,
            #"{"do":"makam","makam":"<=\#(Makam.all.map(\.name).joined(separator: "|"))|\#(piano)>","last_note":"<=\#(written)|\#(Key.notes.joined(separator: "|"))>"}"#,
            #"{"do":"practice","percent":<number>}"#,
            #"{"do":"save_version","name":<text>}"#,
            #"{"do":"band","style":"<=\#(BandStyle.all.map(\.rhythm.id).joined(separator: "|"))>","chords":<text>}"#,
            #"{"do":"help","about":<text>}"#,
            #"{"do":"build_song","kind":"<=\#(SongForm.all.map(\.id).joined(separator: "|"))>"}"#,
            #"{"do":"comment","text":<text>,"bar":<number>}"#,
            #"{"do":"open","window":"<=\#(ProjectCommand.Window.allCases.map(\.rawValue).joined(separator: "|"))>"}"#,
            #"{"do":"<=stop_loop|balance|match_tone|metronome_on|metronome_off|capture|none>"}"#,
        ]
    }

    // MARK: What the model reads

    private static let rules = """
        You are the assistant of a music program. Turn the request of the user, in any language, into commands for the program. Answer only with a JSON array of commands in the order in which they are to happen.

        Commands. "tracks" is always a list of names of tracks, "section" the name of a section, exactly as they are in the project. "Master" is the whole song, the general level. Where the user means all tracks but some, write "all_except" with the names of those instead of "tracks".
        {"do":"louder","tracks":["A"],"db":4} and {"do":"quieter","tracks":["A"],"db":4} change the level: a little is 2, normally 4, a lot is 8
        {"do":"set_volume","tracks":["A"],"db":-6} sets the level itself
        {"do":"pan","tracks":["A"],"to":-50} from -100 (left) over 0 (center) to 100 (right); a little is 30
        {"do":"mute","tracks":["A"]} and {"do":"unmute","tracks":["A"]}
        {"do":"solo","tracks":["A"]} to hear only these tracks, and {"do":"unsolo","tracks":["A"]}
        {"do":"rename","track":"A","name":"New Name"}
        {"do":"delete","tracks":["A"]} deletes whole tracks
        {"do":"add_effect","tracks":["A"],"effect":"reverb"} with one of eq, compressor, gate, reverb, delay, chorus, drive, de-esser, amp, limiter, tremolo, phaser, width; an echo is delay, distortion is drive, a room or hall is reverb, a guitar amplifier is amp, wider or narrower stereo is width
        {"do":"remove_effect","tracks":["A"],"effect":"reverb"}
        {"do":"sound","tracks":["A"],"like":"warm_voice"} gives a track a whole ready sound in place of its effects, when the user describes how something is to sound: for voices clear_voice, warm_voice, rap_voice, dreamy_voice, podcast (speech), telephone; for drums big_drums, crushed_drums, lofi_tape, room_drums; for a bass solid_bass, dirty_bass, bass_amp; for guitar or bağlama acoustic, clean_electric, crunch, rock_solo, metal_rhythm; for keys electric_piano, wide_and_far, piano_under_voice; for "Master" light_polish, warm_and_loud, safety. An effect that the user names is add_effect
        {"do":"folder","tracks":["A","B"],"name":"Drums"} puts tracks together into a folder; {"do":"remove_folder","folder":"Drums"} takes the folder away, and the tracks stay. The name of a folder in "tracks" or "all_except" means all tracks that are in it, and no others
        {"do":"duck","tracks":["A"],"under":"B"} makes A quieter only while B is heard, such as music under a voice or a bass under the kick: A is to make room for B, or to step back when B comes in (ducking, sidechain). It is never pan, louder or quieter
        {"do":"tempo","bpm":120} sets the tempo; for faster or slower without a number change it by 10 percent
        {"do":"repeat_section","section":"B"} plays a section twice
        {"do":"delete_section","section":"B"} removes a section with its music
        {"do":"move_section","section":"B","direction":"later"} or "earlier" exchanges it with the next or the one before; one command is enough
        {"do":"loop_section","section":"B"} or {"do":"loop_bars","from":5,"to":8} plays a passage again and again; {"do":"stop_loop"} ends that
        {"do":"transpose","tracks":["A"],"semitones":2} plays notes or singing higher, -2 lower, as fast as before; "Master" is the whole song; an octave is 12, a whole tone 2, a semitone 1
        {"do":"change_key","key":"D minor"} brings the whole song into a key that the user names
        {"do":"play_notes","tracks":["A"],"how":"human"} changes how the notes of an instrument are played: on_grid (exactly on the beat), human (less like a machine), swing, softer, harder (the touch, not the volume), smooth (legato), short (staccato) or strummed (chords as on a guitar)
        {"do":"makam","makam":"Hicaz","last_note":"as_written"} tunes the instruments to a makam of Turkish music; last_note is the karar, if the user names one; "none" is the tuning of the piano again
        {"do":"practice","percent":70} only plays the song slower to practise it or to learn it by ear; it stays as it is. 100 is the normal speed again
        {"do":"metronome_on"} and {"do":"metronome_off"} for the click
        {"do":"duplicate","tracks":["A"]} makes a copy of a track
        {"do":"save_version","name":"Before the mix"} keeps the song as it is now, to come back to it
        {"do":"fade_out","bars":4} at the end of the song, {"do":"fade_in","bars":2} at its beginning
        {"do":"new_part","instrument":"guitar","style":"soft acoustic strumming"} adds an instrument that is not there yet: the AI plays it. One of drums, percussion, bass, guitar, keyboard, synth, strings, brass, woodwinds, vocals, backing_vocals; the style is in English
        {"do":"tune","track":"A"} corrects the pitch of singing that is out of tune (autotune)
        {"do":"fix_timing","tracks":["A"]} moves what was played too early or too late onto the beat (quantize)
        {"do":"add_harmony","track":"A"} lets a singer who is already there sing a second voice, a third or a double with himself
        {"do":"reduce_noise","tracks":["A"]} takes hiss, hum or background noise out of a recording
        {"do":"soften_s","tracks":["A"]} makes the s sounds of a voice softer when they are sharp, harsh or sibilant
        {"do":"remove_silence","tracks":["A"]} cuts out the pauses in which nothing is sung or played
        {"do":"to_audio","track":"A"} bounces a track with its instrument and effects into one audio recording
        {"do":"match_tone"} makes the whole mix sound like a reference song, which the user chooses afterwards
        {"do":"band","style":"pop","chords":"Am | F | C | G"} lets a whole backing band play: drums, bass and chords together; for one instrument it is new_part. "chords" are only those that the user names, otherwise "". A slow song is ballad, blues is shuffle, 9/8 is aksak, 7/8 devr-i-hindi, 5/8 turk-aksagi, 6/8 six-eight
        {"do":"freeze","tracks":["A"]} and {"do":"unfreeze","tracks":["A"]} give the computer less to do when the program stutters or the processor is too busy
        {"do":"open","window":"sheet_music"} opens a window: sheet_music (the notes on staves, to print), song_sheet (words with chords, to print), lyric_video (karaoke), lyrics (hears the words of the singer and writes them down), compare (the mix against a reference song), loudness (LUFS), tuner (for a guitar or another instrument in the room), sounds (loops and samples on the disk), export (WAV or MP3 of the finished song), add_video (to make music for a film), save_video (the film with this sound, or with subtitles), clean_speech (takes "um", repeated words and long pauses out of a talk or podcast)
        {"do":"help","about":"record"} when the user asks how something is done, where something is or what something means, instead of wanting it done: "about" is the one word that matters, in the language of the user
        {"do":"build_song","kind":"pop"} makes a whole song with intro, verses, choruses and an ending out of the loop or the few bars that are there; kind is pop (also rock), ballad, rap (also hip-hop), dance (also techno, house) or short (for a video)
        {"do":"fill_into","section":"B"} lets the drums play a fill just before a section begins
        {"do":"comment","text":"The bass is too loud here","bar":5} writes a comment into the song when the user wants to note or remember something; "bar" is where, 0 is the whole song. The text is what the user wants to note, in the same words
        {"do":"capture"} keeps what the user has just played on the keys without recording it
        {"do":"beatbox","track":"A"} turns a rhythm that was made with the mouth or tapped on a table into notes for drums
        {"do":"balance"} listens to all tracks and sets all levels for a good mix
        {"do":"none"} if none of the commands does what the user wants, or if the project has no such track or section

        Do only what the request says and nothing more. "This track" is the selected one. Drums may be several tracks, such as kick, snare and hats.
        Turkish words: "kıs", "azalt" and "düşür" mean quieter; "aç", "yükselt" and "artır" mean louder, but of a muted track "aç" means unmute; "sustur" means mute; "dursun" and "kalsın" mean that something stays as it is, which needs no command; "sadece" and "yalnız" with "dinle" or "çal" mean solo; "hariç" and "dışında" mean all_except; "ölçü" is a bar, so numbers with "ölçü" are for loop_bars or fades and never a section; "bölüm" is a section; "genel ses" and "tüm şarkı" mean only Master; "yankı" is delay; "döngü" is a loop; an instrument with "ekle" is new_part, an effect with "ekle" is add_effect: "yaylı" is strings, "vurmalı" is percussion, "üflemeli" is brass or woodwinds, "tuşlu" is keyboard, "koro" is backing_vocals. "Ortala" and "ortaya" mean pan to 0; "duyulmuyor" means louder. "Detone", "akort" and "yanlış perdeden" are about tune; "ritim kaçırmış", "zamanlama" and "vuruşa oturt" about fix_timing; "ikinci ses", "üçlü" and "çift ses" about add_harmony; "hışırtı", "cızırtı", "uğultu" and "gürültü" about reduce_noise; "s'leri", "s sesleri" and "ş harfleri" about soften_s; "sessiz yerler" and "boşluklar" about remove_silence; "yer açsın", and "B girince", "B başlayınca" or "B söylerken" with "A kısılsın" or "A geri çekilsin", about duck; "sese çevir" about to_audio; "orkestra", "grup" and "altyapı" about band; "dondur" about freeze and "çöz" about unfreeze; "nota kâğıdı" and "notaya dök" about sheet_music; "referans" and "gibi tınlasın" about match_tone. "Amfi" is amp; "yarım ses" is a semitone, "tam ses" a whole tone, "tizleştir" and "pesleştir" mean transpose; "makine gibi" and "robot gibi" ask for human; "prova", "çalışmak için" and "yavaş çal" about practice; "bu hâlini sakla" about save_version. When the song is to end or begin gradually, that is fade_out or fade_in, never quieter.
        """

    /// What a request is worth without knowing the project: for the model, a
    /// few to learn from.
    private static let examples: [(project: String, request: String, answer: String)] = [
        ("""
         Tracks:
         "Vokal", 0 dB
         "Davul", -3 dB
         "Bas", -2 dB, effects: compressor
         Sections:
         "Kıta", bars 1-8
         "Nakarat", bars 9-16
         Tempo: 100
         Selected track: "Bas"
         """, "nakaratı bir kez daha çal, bası da biraz kıs", #"[{"do":"repeat_section","section":"Nakarat"},{"do":"quieter","tracks":["Bas"],"db":2}]"#),
        ("""
         Tracks:
         "Lead Vox", -4 dB
         "Guitar L", -6 dB
         "Guitar R", -6 dB
         Sections: none
         Tempo: 128
         Selected track: none
         """, "Put the vocals in a big hall and mute both guitars", #"[{"do":"add_effect","tracks":["Lead Vox"],"effect":"reverb"},{"do":"mute","tracks":["Guitar L","Guitar R"]}]"#),
        ("""
         Tracks:
         "Kick", -2 dB
         "Hats", -9 dB
         "Bass", -4 dB
         "Rhodes", -7 dB, muted
         Sections:
         "Verse", bars 1-16
         "Hook", bars 17-24
         Tempo: 84
         Selected track: "Rhodes"
         """, "davullar dışında her şeyi kıs, rhodes'u geri aç, bir de üflemeli ekle", #"[{"do":"quieter","all_except":["Kick","Hats"],"db":4},{"do":"unmute","tracks":["Rhodes"]},{"do":"new_part","instrument":"brass","style":"warm brass section"}]"#),
        ("""
         Tracks:
         "Vokal", 0 dB
         "Klavye", -5 dB
         Sections: none
         Tempo: 100
         Selected track: "Vokal"
         """, "koro ekle, sıcak ve geniş olsun; klavyeyi 2 dB aç, şarkı da biraz yavaşlasın ve sonunda yavaş yavaş bitsin", #"[{"do":"new_part","instrument":"backing_vocals","style":"warm wide choir"},{"do":"louder","tracks":["Klavye"],"db":2},{"do":"tempo","bpm":90},{"do":"fade_out","bars":4}]"#),
        ("""
         Tracks:
         "Piyano", 0 dB
         Sections: none
         Tempo: 90
         Selected track: "Piyano"
         """, "3. ölçüden 6. ölçüye kadar döngüye al", #"[{"do":"loop_bars","from":3,"to":6}]"#),
        ("""
         Tracks:
         "Vokal", 0 dB
         "Gitar", -5 dB
         "Piyano", -6 dB
         Sections: none
         Tempo: 90
         Selected track: none
         """, "vokal girince gitar ve piyano kısılsın", #"[{"do":"duck","tracks":["Gitar","Piyano"],"under":"Vokal"}]"#),
        ("""
         Tracks:
         "Piyano", 0 dB
         Sections: none
         Tempo: 90
         Selected track: "Piyano"
         """, "bana kahve yap", #"[{"do":"none"}]"#),
    ]

    private static func turn(_ project: String, _ request: String) -> String { "Project:\n\(project)\n\nRequest: \(request)" }

    /// The project as the model sees it.
    static func summary(of project: Project, selected: UUID?) -> String {
        func number(_ value: Double) -> String { value == value.rounded() ? String(Int(value)) : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
        let names = Names(project)
        func effects(_ strip: Project.Track) -> String {
            let known = strip.effects.compactMap { effect in Self.effects.first { effect.plugin == "Gumusay:" + $0 } }
            return known.isEmpty ? "" : ", effects: " + known.joined(separator: " ")
        }
        var lines = [project.tracks.isEmpty ? "Tracks: none" : "Tracks:"]
        for (track, name) in zip(project.tracks, names.tracks.map(\.name)) {
            let place = track.pan == 0 ? "" : ", pan \(number((track.pan * 100).rounded()))"
            lines.append("\"\(name)\", \(number(track.volume)) dB\(place)\(track.mute ? ", muted" : "")\(track.solo ? ", solo" : "")\(track.instrument == nil ? "" : ", notes")\(effects(track))")
        }
        if !effects(project.master).isEmpty { lines.append("\"\(Names.master)\"\(effects(project.master))") }
        for (folder, name) in zip(project.folders, names.folders.map(\.name)) {
            lines.append("Folder \"\(name)\": " + project.tracks(in: folder.id).map { "\"\(names.tracks[$0].name)\"" }.joined(separator: ", "))
        }
        lines.append(project.sections.isEmpty ? "Sections: none" : "Sections:")
        let map = project.tempoMap
        for (section, name) in zip(project.sections, names.sections.map(\.name)) {
            guard let span = project.span(ofSection: section.id) else { continue }
            let first = map.bar(at: span.lowerBound), last = max(first, map.bar(at: span.upperBound - 0.01))
            lines.append("\"\(name)\", bars \(first + 1)-\(last + 1)")
        }
        lines.append("Tempo: \(number(project.tempo.bpm))")
        if let key = project.key { lines.append("Key: \(key.text)") }
        if let makam = project.intonation?.makam { lines.append("Makam: \(makam.name)") }
        lines.append("Selected track: \(names.tracks.first { $0.id == selected }.map { "\"\($0.name)\"" } ?? "none")")
        return lines.joined(separator: "\n")
    }

    /// The whole text for the model, in the form that Qwen3 has learned; it
    /// begins its answer without thinking aloud before.
    public static func prompt(_ request: String, project: Project, selected: UUID? = nil) -> String {
        func said(_ who: String, _ text: String) -> String { "<|im_start|>\(who)\n\(text)<|im_end|>\n" }
        let thought = "<think>\n\n</think>\n\n"
        // Nothing that is typed can end its part of the text.
        func plain(_ text: String) -> String { text.replacingOccurrences(of: "<|", with: "< |").replacingOccurrences(of: "<think>", with: "").replacingOccurrences(of: "</think>", with: "") }
        let known = examples.map { said("user", turn($0.project, $0.request)) + said("assistant", thought + $0.answer) }.joined()
        let request = String(request.prefix(1000)), similar = AssistantExamples.like(request, names: project.tracks.map(\.name)).map { "\($0.request) -> \($0.answer)" }
        let hints = similar.isEmpty ? "" : "\n\nWhat such requests mean, in other projects with other names:\n" + similar.joined(separator: "\n")
        return said("system", rules) + known + said("user", plain(turn(summary(of: project, selected: selected) + hints, request))) + "<|im_start|>assistant\n" + thought
    }

    /// What the service reads, for `ServiceJob(question:)`.
    public static func question(_ request: String, project: Project, selected: UUID? = nil) throws -> Data { try JSONEncoder().encode(["questions": [Question(prompt: prompt(request, project: project, selected: selected), forms: forms(for: project))]]) }

    struct Question: Encodable { let prompt: String, forms: [String] }

    // MARK: What it answers

    /// The answers in the file that the service writes.
    public static func answers(in data: Data) throws -> [String] { try JSONDecoder().decode([String: [String]].self, from: data)["answers"] ?? [] }

    public struct Plan: Equatable, Sendable {
        public var commands: [ProjectCommand] = []
        /// What cannot be done, in words for the user.
        public var problems: [String] = []

        public init(commands: [ProjectCommand] = [], problems: [String] = []) { (self.commands, self.problems) = (commands, problems) }

        /// What will happen, one line for each thing.
        public func lines(in project: Project) -> [String] {
            var project = project
            return commands.flatMap { command in
                defer { project.apply(command) }
                return command.lines(in: project)
            }
        }
    }

    private struct Answer: Decodable {
        let action: String
        var tracks: [String] = []
        /// Then the tracks are all the others.
        var except: [String]?
        var db, to, bpm, bars, bar, from, semitones, percent: Double?
        var section, name, effect, instrument, style, direction, under, how, key, makam, note, chords, window, like, folder, about, text, kind: String?

        enum CodingKeys: String, CodingKey {
            case action = "do", tracks, track, except = "all_except", section, db, to, bpm, bars, from, name, effect, instrument, style, direction, under, how, key, makam, chords, window, like, folder, about, text, kind, bar, note = "last_note", semitones, percent
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func one<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> T? { (try? values.decodeIfPresent(type, forKey: key)) ?? nil }
            /// Also where it is written as text.
            func number(_ key: CodingKeys) -> Double? {
                let value = one(Double.self, key) ?? one(String.self, key).flatMap(Double.init)
                return value.flatMap { $0.isFinite && abs($0) < 1e6 ? $0 : nil }
            }
            action = try values.decode(String.self, forKey: .action)
            tracks = one([String].self, .tracks) ?? one(String.self, .track).map { [$0] } ?? []
            except = one([String].self, .except)
            section = one(String.self, .section)
            (db, to, bpm, bars, from) = (number(.db), number(.to), number(.bpm), number(.bars), number(.from))
            (name, effect, instrument, style, direction) = (one(String.self, .name), one(String.self, .effect), one(String.self, .instrument), one(String.self, .style), one(String.self, .direction))
            (under, how, key, makam, note) = (one(String.self, .under), one(String.self, .how), one(String.self, .key), one(String.self, .makam), one(String.self, .note))
            (semitones, percent) = (number(.semitones), number(.percent))
            (chords, window) = (one(String.self, .chords), one(String.self, .window))
            (like, folder, about) = (one(String.self, .like), one(String.self, .folder), one(String.self, .about))
            (text, kind, bar) = (one(String.self, .text), one(String.self, .kind), number(.bar))
        }
    }

    /// What the model means, as far as it can be done in this project.
    public static func plan(_ text: String, for project: Project) -> Plan {
        let unknown = L("Bunu yapamadım. Başka türlü söylemeyi deneyin veya ne yapabildiğime bakın.")
        guard let first = text.firstIndex(of: "["), let last = text.lastIndex(of: "]"), first < last,
              var answers = try? JSONDecoder().decode([Answer].self, from: Data(text[first...last].utf8)) else { return Plan(problems: [unknown]) }
        var plan = Plan()
        let names = Names(project)
        // What is done with a folder is done with its tracks; a single track is never one.
        for place in answers.indices where !["rename", "tune", "add_harmony", "to_audio", "beatbox"].contains(answers[place].action) {
            answers[place].tracks = names.opened(answers[place].tracks, in: project)
            answers[place].except = answers[place].except.map { names.opened($0, in: project) }
        }
        let levels = answers.filter { ["louder", "quieter", "set_volume"].contains($0.action) }.flatMap(\.tracks)
        let mutes = answers.contains { ["mute", "solo"].contains($0.action) }
        for answer in answers.prefix(20) {
            // "Open it by 3 dB" is one thing. And where others are muted, what
            // is not muted should only stay so.
            if answer.action == "unmute", !answer.tracks.isEmpty, answer.tracks.allSatisfy({ name in
                (mutes || levels.contains(name)) && !(project.tracks.first { $0.id == names.tracks.first { $0.name == name }?.id }?.mute ?? true)
            }) { continue }
            guard let command = command(answer, project, names, &plan.problems) else { continue }
            // "Swap A and B" is one exchange, also if both are said to move.
            if case .moveSection(let id, let later) = command, let place = project.sections.firstIndex(where: { $0.id == id }) {
                let other = place + (later ? 1 : -1)
                if project.sections.indices.contains(other), plan.commands.contains(.moveSection(project.sections[other].id, later: !later)) { continue }
            }
            if !plan.commands.contains(command) || command.canRepeat { plan.commands.append(command) }
            // Recordings are heard in a window; notes go to the grid at once.
            if case .correctTiming = command, let notes = onGrid(answer, project, names) { plan.commands.append(notes) }
        }
        if plan.commands.isEmpty, plan.problems.isEmpty { plan.problems = [unknown] }
        // What opens a window comes last, and only one can.
        let asking = plan.commands.filter(\.asks)
        plan.commands = plan.commands.filter { !$0.asks } + asking.prefix(1)
        if asking.count > 1 { plan.problems.append(L("Pencere açan isteklerin yalnızca ilkini yapıyorum; öbürünü sonra isteyin.")) }
        return plan
    }

    /// The notes of the tracks whose timing is to be right.
    private static func onGrid(_ answer: Answer, _ project: Project, _ names: Names) -> ProjectCommand? {
        let ids = project.tracks(names.tracks.filter { answer.tracks.contains($0.name) }.map(\.id), thatCanPlay: .onGrid)
        return ids.isEmpty ? nil : .playNotes(ids, .onGrid)
    }

    /// How much louder something gets if nobody says it, in dB.
    private static let usual = 4.0

    private static func command(_ answer: Answer, _ project: Project, _ names: Names, _ problems: inout [String]) -> ProjectCommand? {
        func fail(_ text: String) -> ProjectCommand? {
            if !problems.contains(text) { problems.append(text) }
            return nil
        }
        func unclear() -> ProjectCommand? { fail(L("İsteğin bir bölümünü anlayamadım.")) }

        /// The tracks that are meant; with the master, if that is allowed.
        func strips(master: Bool = false) -> [Project.Track]? {
            let wanted = answer.except ?? answer.tracks, known = names.tracks.filter { wanted.contains($0.name) }.map(\.id), whole = wanted.contains(Names.master)
            // A wrong name in "all except" would touch a track that is to be spared.
            guard !wanted.isEmpty, known.count + (whole ? 1 : 0) == Set(wanted).count, !whole || answer.except == nil else { _ = unclear(); return nil }
            if whole, !master { _ = fail(L("Bu, şarkının tümü için yapılamaz.")); return nil }
            let found = project.tracks.filter { known.contains($0.id) == (answer.except == nil) }
            if found.isEmpty, !whole { _ = unclear(); return nil }
            return (whole ? [project.master] : []) + found
        }
        func ids(master: Bool = false) -> [UUID]? { strips(master: master)?.map(\.id) }
        /// Without those whose level or pan is drawn as a curve: it would come
        /// back at once.
        func free(_ target: Automation.Target) -> [UUID]? {
            guard let all = strips(master: true) else { return nil }
            for strip in all where strip.automation(of: target) != nil {
                _ = fail(L("“%@” kanalında bunun otomasyonu var, bu yüzden değiştirmiyorum.", strip.id == Project.masterID ? L("Ana çıkış") : strip.name))
            }
            let rest = all.filter { $0.automation(of: target) == nil }
            return rest.isEmpty ? nil : rest.map(\.id)
        }
        func section() -> UUID? {
            let id = answer.section.flatMap { name in names.sections.first { $0.name == name }?.id }
            if id == nil { _ = project.sections.isEmpty ? fail(L("Projede henüz bölüm yok. ⇧⌘M ile bölüm ekleyebilirsiniz.")) : unclear() }
            return id
        }

        switch answer.action {
        case "none": return fail(L("Bunu yapamadım. Başka türlü söylemeyi deneyin veya ne yapabildiğime bakın."))
        case "louder", "quieter":
            // The word says the direction, whatever the sign.
            guard let db = answer.db.map(abs), db > 0 else { return unclear() }
            return free(.volume).map { .changeLevel($0, by: min(db, 30) * (answer.action == "louder" ? 1 : -1)) }
        case "set_volume":
            guard let db = answer.db else { return unclear() }
            return free(.volume).map { .setLevel($0, to: min(max(Project.silence, db), Project.loudest)) }
        case "pan":
            guard let to = answer.to else { return unclear() }
            return free(.pan).map { .pan($0, to: min(max(-1, to / 100), 1)) }
        case "mute": return ids().map { .mute($0, true) }
        case "unmute":
            guard let all = strips() else { return nil }
            let muted = all.filter(\.mute)
            // In Turkish one word is for both: what is not muted gets louder.
            return muted.isEmpty ? free(.volume).map { .changeLevel($0, by: usual) } : .mute(muted.map(\.id), false)
        case "solo", "unsolo": return ids().map { .solo($0, answer.action == "solo") }
        case "rename":
            guard let name = answer.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, answer.tracks.count == 1 else { return unclear() }
            return ids().map { .rename($0[0], String(name.prefix(80))) }
        case "delete": return ids().map { .removeTracks($0) }
        case "add_effect", "remove_effect":
            guard let effect = answer.effect, effects.contains(effect) else { return unclear() }
            let plugin = "Gumusay:" + effect
            guard let all = strips(master: true) else { return nil }
            if answer.action == "add_effect" { return .addEffect(all.map(\.id), plugin: plugin) }
            let having = all.filter { $0.effects.contains { $0.plugin == plugin } }
            guard !having.isEmpty else { return fail(L("Orada böyle bir efekt yok.")) }
            return .removeEffect(having.map(\.id), plugin: plugin)
        case "sound":
            guard let word = answer.like, EffectChain.named(word) != nil else { return unclear() }
            return ids(master: true).map { .sound($0, word) }
        case "folder":
            guard let name = answer.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return unclear() }
            return ids().map { .folder($0, name: String(name.prefix(80))) }
        case "remove_folder":
            guard let folder = names.folders.first(where: { $0.name == answer.folder }) else { return unclear() }
            return .removeFolder(folder.id)
        case "help":
            guard let words = answer.about?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return unclear() }
            return .help(String(words.prefix(80)))
        case "build_song":
            guard let form = SongForm.all.first(where: { $0.id == answer.kind }) else { return unclear() }
            guard SongPlan(project, form: form) != nil else { return fail(project.clips.isEmpty ? L("Şarkı henüz boş.") : L("Önce en çok 64 ölçülük bir döngü seçin; içinde en az bir klip olsun.")) }
            return .song(form.id)
        case "fill_into":
            guard let id = section() else { return nil }
            return project.placesForFill(into: id).isEmpty ? fail(L("Bu bölümden önce notalı bir davul kanalı çalmıyor.")) : .fill(into: id)
        case "comment":
            guard let text = answer.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return unclear() }
            return .remark(String(text.prefix(300)), bar: answer.bar.flatMap { $0 >= 1 && $0 < 10_000 ? Int($0) : nil })
        case "capture": return .capture
        case "beatbox":
            guard let all = strips() else { return nil }
            guard let track = all.first(where: { $0.clips.contains { !$0.hasNotes && !$0.mute } }) else { return fail(L("Bu yalnızca üzerinde ses kaydı olan kanallarda yapılabilir.")) }
            return .beatbox(track.id)
        case "soften_s":
            guard let all = strips() else { return nil }
            return .addEffect(all.map(\.id), plugin: "Gumusay:de-esser")
        case "duck":
            guard let under = answer.under, let key = names.tracks.first(where: { $0.name == under })?.id else { return unclear() }
            guard let all = strips() else { return nil }
            let quieter = all.map(\.id).filter { $0 != key }
            guard !quieter.isEmpty else { return unclear() }
            guard quieter.contains(where: { project.canFollow(key, from: $0) }) else { return fail(L("Bu kanallardan biri zaten öbürüne yer açıyor.")) }
            return .duck(quieter.filter { project.canFollow(key, from: $0) }, under: key)
        case "tempo":
            guard let bpm = answer.bpm else { return unclear() }
            guard project.tempoChanges.isEmpty else { return fail(L("Bu şarkının içinde tempo değişiyor. Onu üstteki tempo penceresinden değiştirebilirsiniz.")) }
            guard Tempo.range.contains(bpm) else { return fail(L("Tempo %ld ile %ld arasında olabilir.", Int(Tempo.range.lowerBound), Int(Tempo.range.upperBound))) }
            return .tempo((bpm * 100).rounded() / 100)
        case "repeat_section": return section().map { .repeatSection($0) }
        case "delete_section": return section().map { .cutSection($0) }
        case "move_section":
            guard let direction = answer.direction, ["later", "earlier"].contains(direction) else { return unclear() }
            guard let id = section() else { return nil }
            guard project.canMoveSection(id, later: direction == "later") else { return fail(L("Bu bölüm o yöne taşınamaz.")) }
            return .moveSection(id, later: direction == "later")
        case "loop_section": return section().map { .loopSection($0) }
        case "loop_bars":
            guard let from = answer.from, let to = answer.to, from >= 1, to >= from, to < 10_000 else { return unclear() }
            return .loopBars(Int(from)...Int(to))
        case "stop_loop": return .stopLoop
        case "fade_out", "fade_in":
            guard project.length > 0 else { return fail(L("Şarkı henüz boş.")) }
            let bars = min(max(0.5, answer.bars ?? 4), 64)
            return answer.action == "fade_out" ? .fadeOut(bars) : .fadeIn(bars)
        case "new_part":
            guard let instrument = answer.instrument.flatMap(PartInstrument.init) else { return unclear() }
            guard project.length > 0 else { return fail(L("Şarkı henüz boş.")) }
            return .play(instrument, style: String((answer.style ?? "").prefix(300)))
        case "duplicate": return ids().map { .duplicate($0) }
        case "transpose", "change_key":
            var tracks = project.pitchedTracks, semitones = answer.semitones.map { $0.rounded() } ?? 0
            if answer.action == "change_key" {
                guard let new = Key.all.first(where: { $0.text == answer.key }) else { return unclear() }
                guard let old = project.key else { return fail(L("Şarkının tonunu bilmiyorum. Önce Çalma > Tempoyu ve tonu şarkıdan bul deyin.")) }
                semitones = Double(old.semitones(to: new))
                if semitones == 0 { return fail(L("Şarkı zaten bu tonda.")) }
            } else {
                guard let all = strips(master: true) else { return nil }
                // A song has drums too, but they stay as they are.
                if !all.contains(where: { $0.id == Project.masterID }) { tracks = all.filter { answer.except == nil ? !$0.playsDrumKeys : tracks.contains($0.id) }.map(\.id) }
            }
            guard semitones != 0, abs(semitones) <= 48 else { return unclear() }
            guard project.canTranspose(tracks, by: Int(semitones)) else { return fail(L("Bu kadar tizleştirilemez veya pesleştirilemez.")) }
            return .transpose(tracks, by: Int(semitones))
        case "play_notes":
            guard let how = answer.how.flatMap(NoteFeel.init) else { return unclear() }
            guard let all = ids() else { return nil }
            let playing = project.tracks(all, thatCanPlay: how)
            return playing.isEmpty ? fail(L("Bu yalnızca üzerinde nota olan kanallarda yapılabilir.")) : .playNotes(playing, how)
        case "makam":
            if answer.makam == piano { return .tuneTo(nil) }
            guard let makam = Makam.all.first(where: { $0.name == answer.makam }) else { return unclear() }
            return .tuneTo(Intonation(makam, tonic: answer.note.flatMap(Key.notes.firstIndex) ?? makam.written))
        case "practice":
            guard let percent = answer.percent, percent > 0 else { return unclear() }
            return .practise(speed: PracticeSpeed.nearest(to: percent / 100))
        case "metronome_on", "metronome_off": return .metronome(answer.action == "metronome_on")
        case "save_version":
            guard let name = answer.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return unclear() }
            return .keepVersion(String(name.prefix(80)))
        case "tune", "add_harmony", "fix_timing", "reduce_noise", "remove_silence":
            guard let all = strips() else { return nil }
            if answer.action == "fix_timing", !all.contains(where: { $0.clips.contains { !$0.hasNotes } }), let notes = onGrid(answer, project, names) { return notes }
            let sung = all.filter { $0.clips.contains { !$0.hasNotes } }.map(\.id)
            guard let first = sung.first else { return fail(L("Bu yalnızca üzerinde ses kaydı olan kanallarda yapılabilir.")) }
            switch answer.action {
            case "tune": return .correctPitch(first)
            case "add_harmony": return .addHarmony(first)
            case "reduce_noise": return .reduceNoise(sung)
            case "remove_silence": return .removeSilence(sung)
            default: return .correctTiming(sung)
            }
        case "to_audio":
            guard let track = strips()?.first else { return nil }
            return track.clips.isEmpty ? fail(L("Bu kanal henüz boş.")) : .toAudio(track.id)
        case "band":
            guard let style = BandStyle.all.first(where: { $0.rhythm.id == answer.style }) else { return unclear() }
            guard project.clips.isEmpty || style.rhythm.fits(project.tempo) else { return fail(L("“%@” tarzı %@ ölçüsünde çalınır, şarkınız ise %@.", style.name, style.rhythm.signature, "\(project.tempo.beats)/\(project.tempo.unit)")) }
            let chords = answer.chords.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
            if let chords, ChordLine(chords) == nil { return fail(L("“%@” bilinen bir akor değil.", ChordLine.unknown(in: chords) ?? chords)) }
            return .band(style.rhythm.id, chords: chords)
        case "freeze", "unfreeze":
            guard let all = strips() else { return nil }
            let freezes = answer.action == "freeze", wanted = all.filter { ($0.frozen == nil) == freezes && !$0.clips.isEmpty }.map(\.id)
            guard !wanted.isEmpty else { return fail(freezes ? L("Bu kanal zaten donmuş veya henüz boş.") : L("Bu kanal donmuş değil.")) }
            return freezes ? .freeze(wanted) : .thaw(wanted)
        case "open":
            guard let window = answer.window.flatMap(ProjectCommand.Window.init) else { return unclear() }
            switch window {
            case .sheetMusic where Score.tracks(of: project).isEmpty: return fail(L("Bu yalnızca üzerinde nota olan kanallarda yapılabilir."))
            case .songSheet where project.lyrics.isEmpty && project.chords.isEmpty: return fail(L("Şarkı kâğıdı için önce sözler veya akorlar gerekli."))
            case .lyricVideo where project.lyrics.isEmpty: return fail(L("Video için önce şarkının sözleri gerekli."))
            case .lyrics where !project.clips.contains(where: { !$0.hasNotes }): return fail(L("Bu yalnızca üzerinde ses kaydı olan kanallarda yapılabilir."))
            case .saveVideo where project.video == nil: return fail(L("Projede video yok. Önce bir video ekleyin."))
            case .cleanSpeech where project.lyrics.isEmpty: return fail(L("Önce konuşma yazıya dökülmeli: Kanal > Sözleri dinle ve yaz…"))
            case .export where project.length == 0, .compare where project.length == 0: return fail(L("Şarkı henüz boş."))
            default: return .open(window)
            }
        case "match_tone":
            guard !project.heardTracks.isEmpty else { return fail(L("Şarkı henüz boş.")) }
            return .matchTone
        case "balance":
            guard !project.heardTracks.isEmpty else { return fail(L("Şarkı henüz boş.")) }
            return .balance
        default: return unclear()
        }
    }
}

extension ProjectCommand {
    /// Whether saying it twice means doing it twice.
    var canRepeat: Bool {
        switch self {
        case .repeatSection, .moveSection, .duplicate, .remark: true
        default: false
        }
    }

    /// What it does in this project, a line for each thing.
    public func lines(in project: Project) -> [String] {
        func strip(_ id: UUID) -> Project.Track? { project.strips.first { $0.id == id } }
        func name(_ id: UUID) -> String { id == Project.masterID ? L("Ana çıkış") : strip(id)?.name ?? "" }
        func names(_ ids: [UUID]) -> String { ids.map(name).joined(separator: ", ") }
        func section(_ id: UUID) -> String { project.section(id)?.name ?? "" }
        func level(_ id: UUID, _ new: Double) -> String { "\(name(id)): \(FaderScale.text(strip(id)?.volume ?? 0)) → \(FaderScale.text(new)) dB" }
        func bars(_ count: Double) -> String { count == count.rounded() ? String(Int(count)) : String(format: "%.1f", count) }
        switch self {
        case .changeLevel(let tracks, let by): return tracks.map { level($0, Self.moved(strip($0)?.volume ?? 0, by: by)) }
        case .setLevel(let tracks, let to): return tracks.map { level($0, to) }
        case .pan(let tracks, let to):
            let percent = Int((to * 100).rounded())
            return ["\(names(tracks)): \(percent == 0 ? L("Orta") : percent < 0 ? L("Sol %ld", -percent) : L("Sağ %ld", percent))"]
        case .mute(let tracks, let on): return [on ? L("Sustur: %@", names(tracks)) : L("Sesini aç: %@", names(tracks))]
        case .solo(let tracks, let on): return [on ? L("Yalnız bunları çal: %@", names(tracks)) : L("Soloyu kapat: %@", names(tracks))]
        case .rename(let track, let new): return [L("“%@” kanalının adı “%@” olsun", name(track), new)]
        case .removeTracks(let tracks): return [L("Kanalı sil: %@", names(tracks))]
        case .duck(let tracks, let key): return [L("“%@” duyulunca kıs: %@", names([key]), names(tracks))]
        case .addEffect(let tracks, let plugin): return [L("%@ ekle: %@", Plugin.name(ofBuiltIn: plugin) ?? "", names(tracks))]
        case .removeEffect(let tracks, let plugin): return [L("%@ kaldır: %@", Plugin.name(ofBuiltIn: plugin) ?? "", names(tracks))]
        case .tempo(let bpm): return [L("Tempo: %@ → %@", String(format: "%g", project.tempo.bpm), String(format: "%g", bpm))]
        case .repeatSection(let id): return [L("“%@” bölümünü bir kez daha çal", section(id))]
        case .cutSection(let id): return [L("“%@” bölümünü müziğiyle birlikte sil", section(id))]
        case .moveSection(let id, let later): return [later ? L("“%@” bölümünü sonrakiyle değiştir", section(id)) : L("“%@” bölümünü öncekiyle değiştir", section(id))]
        case .loopSection(let id): return [L("“%@” bölümünü döngüye al", section(id))]
        case .loopBars(let range): return [L("Döngü: %ld. ölçüden %ld. ölçünün sonuna", range.lowerBound, range.upperBound)]
        case .stopLoop: return [L("Döngüyü kapat")]
        case .transpose(let tracks, let by):
            let size = L("%@ yarım ses", (by > 0 ? "+" : "−") + String(abs(by)))
            guard Set(project.pitchedTracks).isSubset(of: tracks) else { return ["\(names(tracks)): \(size)"] }
            return [L("Bütün şarkı: %@", project.key.map { "\(size), \($0.name) → \($0.transposed(by: by).name)" } ?? size)]
        case .playNotes(let tracks, let feel): return [L("Notaları %@ çal: %@", feel.name, names(tracks))]
        case .tuneTo(let intonation): return [intonation.map { L("Makam: %@, karar %@", $0.makam?.name ?? "", String(Note.name(of: $0.tonic + 24).dropLast())) } ?? L("Makamı kaldır, piyanonun perdelerine dön")]
        case .duplicate(let tracks): return [L("Kanalı çoğalt: %@", names(tracks))]
        case .practise(let speed): return [speed == 1 ? L("Çalışma hızını kapat") : L("Yüzde %ld hızda çal (proje değişmez)", Int((speed * 100).rounded()))]
        case .metronome(let on): return [on ? L("Metronomu aç") : L("Metronomu kapat")]
        case .keepVersion(let name): return [L("Projeyi kaydet ve bu hâlini “%@” adıyla sakla", name)]
        case .fadeIn(let count): return [L("Şarkı %@ ölçüde açılarak başlasın", bars(count))]
        case .fadeOut(let count): return [L("Şarkı son %@ ölçüde kısılarak bitsin", bars(count))]
        case .play(let instrument, _): return [L("Yapay zekâ çalsın: %@ (pencerede onaylarsınız)", instrument.name)]
        case .balance: return [L("Kanalları dinleyip dengele (pencerede onaylarsınız)")]
        case .correctPitch(let track): return [L("Perdeyi düzelt: %@ (pencerede onaylarsınız)", name(track))]
        case .correctTiming(let tracks): return [L("Zamanlamayı düzelt: %@ (pencerede onaylarsınız)", names(tracks))]
        case .addHarmony(let track): return [L("İkinci ses ekle: %@ (pencerede onaylarsınız)", name(track))]
        case .reduceNoise(let tracks): return [L("Gürültüyü azalt: %@ (pencerede onaylarsınız)", names(tracks))]
        case .removeSilence(let tracks): return [L("Sessizlikleri çıkar: %@ (pencerede onaylarsınız)", names(tracks))]
        case .toAudio(let track): return [L("Efektleriyle sese çevir: %@", name(track))]
        case .band(let style, let chords):
            let name = BandStyle.all.first { $0.rhythm.id == style }?.name ?? ""
            return [chords.map { L("Orkestra çalsın: %@, %@ (pencerede onaylarsınız)", name, $0) } ?? L("Orkestra çalsın: %@ (pencerede onaylarsınız)", name)]
        case .freeze(let tracks): return [L("Kanalı dondur: %@", names(tracks))]
        case .thaw(let tracks): return [L("Kanalı çöz: %@", names(tracks))]
        case .folder(let tracks, let name): return [L("“%@” klasörüne koy: %@", name, names(tracks))]
        case .removeFolder(let id): return [L("“%@” klasörünü kaldır, kanalları kalsın", project.folder(id)?.name ?? "")]
        case .sound(let tracks, let word): return [L("Efektlerin yerine “%@” zinciri: %@", EffectChain.named(word)?.name ?? "", names(tracks))]
        case .open(let window): return [window.name]
        case .help(let words): return [L("Yardımda “%@” için bak", words)]
        case .song(let form): return [L("Döngüden şarkı kur: %@ (pencerede onaylarsınız)", SongForm.all.first { $0.id == form }?.name ?? "")]
        case .fill(let id): return [L("Davullar “%@” bölümüne bir geçişle girsin", section(id))]
        case .remark(let text, let bar): return [bar.map { L("%ld. ölçüye not düş: %@", $0, text) } ?? L("Şarkıya not düş: %@", text)]
        case .capture: return [L("Az önce çaldığınızı klip yap")]
        case .beatbox(let track): return [L("Ağızla ritmi davula çevir: %@ (pencerede onaylarsınız)", name(track))]
        case .matchTone: return [L("Tınıyı seçeceğiniz bir şarkıya yaklaştır (pencerede onaylarsınız)")]
        }
    }

    static func moved(_ level: Double, by: Double) -> Double { min(max(Project.silence, level + by), Project.loudest) }
}

extension Project {
    /// Carries out what needs no window. Later commands see what earlier ones
    /// have done.
    public mutating func apply(_ command: ProjectCommand) {
        func each(_ tracks: [UUID], _ change: (inout Track) -> Void) { for id in tracks { update(track: id, change) } }
        switch command {
        case .changeLevel(let tracks, let by): each(tracks) { $0.volume = ProjectCommand.moved($0.volume, by: by) }
        case .setLevel(let tracks, let to): each(tracks) { $0.volume = to }
        case .pan(let tracks, let to): each(tracks) { $0.pan = to }
        case .mute(let tracks, let on): each(tracks) { $0.mute = on }
        case .solo(let tracks, let on): each(tracks) { $0.solo = on }
        case .rename(let track, let name): each([track]) { $0.name = name }
        case .removeTracks(let removed): tracks.removeAll { removed.contains($0.id) }
        case .duck(let ids, let key): duck(ids, under: key)
        case .addEffect(let tracks, let plugin): each(tracks) { $0.effects.append(Effect(plugin: plugin, name: Plugin.name(ofBuiltIn: plugin) ?? "")) }
        case .removeEffect(let tracks, let plugin):
            each(tracks) { track in
                for effect in track.effects where effect.plugin == plugin { track.removeEffect(effect.id) }
            }
        case .tempo(let bpm):
            var new = tempo
            new.bpm = bpm
            setTempo(new)
        case .repeatSection(let id): duplicateSection(id)
        case .cutSection(let id): cutSection(id)
        case .moveSection(let id, let later): moveSection(id, later: later)
        case .loopSection(let id): if let span = span(ofSection: id) { loop = Loop(start: span.lowerBound, end: span.upperBound) }
        case .loopBars(let range): loop = Loop(start: tempoMap.start(ofBar: range.lowerBound - 1), end: tempoMap.start(ofBar: range.upperBound))
        case .stopLoop: loop?.on = false
        case .transpose(let tracks, let by): transpose(tracks, by: by)
        case .playNotes(let tracks, let feel): play(tracks, feel)
        case .tuneTo(let new): intonation = new
        case .duplicate(let ids): for track in tracks where ids.contains(track.id) { duplicate(track, withClips: true) }
        case .fadeIn(let bars): fade(in: true, bars: bars)
        case .fadeOut(let bars): fade(in: false, bars: bars)
        case .thaw(let tracks): for track in tracks { thaw(track) }
        case .folder(let tracks, let name): addFolder(named: name, of: Set(tracks))
        case .removeFolder(let id): removeFolder(id)
        case .sound(let tracks, let word): if let chain = EffectChain.named(word) { for track in tracks { setChain(chain, of: track) } }
        case .fill(let id): fill(into: id)
        case .remark(let text, let bar): addRemark(text, at: bar.map { tempoMap.start(ofBar: $0 - 1) })
        case .song, .capture, .beatbox, .band, .freeze, .open, .help, .play, .balance, .correctPitch, .correctTiming, .addHarmony, .reduceNoise, .removeSilence, .toAudio, .matchTone, .practise, .metronome, .keepVersion: break
        }
    }

    /// Draws the beginning or the end of the song into the level of the master.
    private mutating func fade(in begins: Bool, bars: Double) {
        let end = length, long = bars * tempo(at: begins ? 0 : max(0, end - 0.01)).bar
        guard end > 0 else { return }
        update(track: Self.masterID) { master in
            let old = master.automation(of: .volume)
            func value(_ time: Double) -> Double { old?.value(at: time) ?? Automation.value(ofLevel: master.volume) }
            let edge = begins ? min(long, end) : max(0, end - long)
            let kept = (old?.points ?? []).filter { begins ? $0.time > edge : $0.time < edge }
            let new = begins ? [.init(time: 0, value: 0), .init(time: edge, value: value(edge))] : [Automation.Point(time: edge, value: value(edge)), .init(time: end, value: 0)]
            master.set(Automation(target: .volume, points: kept + new))
        }
    }
}
