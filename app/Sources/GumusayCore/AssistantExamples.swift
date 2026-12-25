// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Requests with the right answers. A small model does much better when it sees
/// how requests like the one at hand are to be understood, but not all of them
/// fit into what it reads: so it only gets the most similar ones.
enum AssistantExamples {
    struct Example {
        let request, answer: String
        /// How often each part of three letters is there, and what that is worth.
        let parts: [String: Double]
    }

    static let most = 8

    /// The ones to show for a request. Each of its clauses gets its own, so
    /// that "loop the verse and slow it down" finds both. What is done counts,
    /// and not with which instrument: so the names in the project do not.
    static func like(_ request: String, names: [String] = []) -> [Example] {
        let names = instruments + names.flatMap(words(of:))
        let clauses = clauses(of: request)
        let lists = clauses.prefix(4).map { clause -> [Example] in
            let wanted = weighted(parts(of: clause, without: names))
            return all.map { ($0, similarity(wanted, $0.parts)) }.filter { $0.1 > 0.08 }.sorted { $0.1 > $1.1 }.prefix(most).map(\.0)
        }
        var found: [Example] = []
        for place in 0..<most {
            for list in lists where list.indices.contains(place) && found.count < most && !found.contains(where: { $0.request == list[place].request }) { found.append(list[place]) }
        }
        return found
    }

    /// The whole request first, and then its halves if it has any.
    private static func clauses(of request: String) -> [String] {
        var text = request
        for word in [" ve ", " and ", " sonra ", " then ", ";", "."] { text = text.replacingOccurrences(of: word, with: ",") }
        let halves = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 5 }
        return halves.count > 1 ? [request] + halves : [request]
    }

    private static func similarity(_ a: [String: Double], _ b: [String: Double]) -> Double {
        func length(_ x: [String: Double]) -> Double { x.values.reduce(0) { $0 + $1 * $1 }.squareRoot() }
        let common = a.reduce(0) { $0 + $1.value * (b[$1.key] ?? 0) }
        return common == 0 ? 0 : common / (length(a) * length(b))
    }

    /// Lower case and without the marks of the letters.
    private static func words(of text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "ı", with: "i").folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.map { $0.contains(where: \.isNumber) ? "0" : String($0) }
    }

    /// " la", "las", "ast", "st " for "last": the many endings of Turkish words
    /// then matter little.
    private static func parts(of text: String, without names: [String]) -> [String: Double] {
        var parts: [String: Double] = [:]
        for word in words(of: text) where !names.contains(where: { word.hasPrefix($0) && word.count <= $0.count + ($0.count > 4 ? 6 : 3) }) {
            let letters = Array(" \(word) ")
            for start in 0..<max(1, letters.count - 2) { parts[String(letters[start..<min(letters.count, start + 3)]), default: 0] += 1 }
        }
        return parts
    }

    /// With which the names in the examples begin, and other words for them.
    private static let instruments = [
        "gitar", "guitar", "flut", "piyano", "piano", "zil", "vokal", "vocal", "keman", "violin", "davul", "drum", "trampet", "snare", "kick", "bas", "bass", "singer", "sarkici", "solist",
        "choir", "koro", "hat", "hats", "trumpet", "tambourine", "telecaster", "toms", "klavye", "keyboard", "keys", "synth", "org", "organ", "lead", "ritim",
    ]

    /// What is in many requests says little.
    private static func weighted(_ parts: [String: Double]) -> [String: Double] {
        parts.reduce(into: [:]) { $0[$1.key] = $1.value * log(Double(texts.count + 1) / Double((frequencies[$1.key] ?? 0) + 1)) }
    }

    private static let texts: [(request: String, answer: String)] = lines.split(separator: "\n").map { line in
        let halves = line.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return (halves[0], "[\(halves[1])]")
    }

    private static let frequencies: [String: Int] = texts.reduce(into: [:]) { counts, text in
        for part in parts(of: text.request, without: instruments).keys { counts[part, default: 0] += 1 }
    }

    static let all: [Example] = texts.map { Example(request: $0.request, answer: $0.answer, parts: weighted(parts(of: $0.request, without: instruments))) }

    private static let lines = #"""
        gitarı biraz kıs | {"do":"quieter","tracks":["Gitar"],"db":2}
        flütü 5 dB azalt | {"do":"quieter","tracks":["Flüt"],"db":5}
        piyanonun sesi çok yüksek | {"do":"quieter","tracks":["Piyano"],"db":4}
        gitar çok yüksek | {"do":"quieter","tracks":["Gitar"],"db":4}
        vokal fazla önde, diğerlerini bastırıyor | {"do":"quieter","tracks":["Vokal"],"db":3}
        zilleri iyice düşür | {"do":"quieter","tracks":["Zil"],"db":8}
        vokal arkada kalmış, duyulmuyor | {"do":"louder","tracks":["Vokal"],"db":4}
        solo gitar biraz öne çıksın | {"do":"louder","tracks":["Solo Gitar"],"db":2}
        flütü öne al | {"do":"louder","tracks":["Flüt"],"db":3}
        bağlama geride duruyor, öne getir | {"do":"louder","tracks":["Bağlama"],"db":4}
        keman çok alçak | {"do":"louder","tracks":["Keman"],"db":4}
        bring the violin forward in the mix | {"do":"louder","tracks":["Violin"],"db":3}
        bütün davulları biraz yükselt | {"do":"louder","tracks":["Kick","Trampet","Zil"],"db":2}
        kemanın sesini 3 dB aç | {"do":"louder","tracks":["Keman"],"db":3}
        davulu -9 dB'ye getir | {"do":"set_volume","tracks":["Davul"],"db":-9}
        vokalin düzeyi -4 olsun | {"do":"set_volume","tracks":["Vokal"],"db":-4}
        genel sesi 2 dB kıs | {"do":"quieter","tracks":["Master"],"db":2}
        vokal dışında hepsini kıs | {"do":"quieter","all_except":["Vokal"],"db":4}
        the piano is much too loud | {"do":"quieter","tracks":["Piano"],"db":8}
        bring the flute up a little | {"do":"louder","tracks":["Flute"],"db":2}
        I can hardly hear the singer | {"do":"louder","tracks":["Vocals"],"db":4}
        set the drums to -8 dB | {"do":"set_volume","tracks":["Drums"],"db":-8}
        turn the whole mix down by 2 dB | {"do":"quieter","tracks":["Master"],"db":2}
        gitarı sola yasla | {"do":"pan","tracks":["Gitar"],"to":-50}
        zilleri biraz sağa kaydır | {"do":"pan","tracks":["Zil"],"to":30}
        flütü ortala | {"do":"pan","tracks":["Flüt"],"to":0}
        put the violin on the far right | {"do":"pan","tracks":["Violin"],"to":100}
        move the bass to the center | {"do":"pan","tracks":["Bass"],"to":0}
        flüt daha geniş gelsin | {"do":"add_effect","tracks":["Flüt"],"effect":"width"}
        geri vokallerin stereosunu aç, iki yana yayılsınlar | {"do":"add_effect","tracks":["Geri Vokal"],"effect":"width"}
        make the choir wider | {"do":"add_effect","tracks":["Choir"],"effect":"width"}
        the violins should fill more of the stereo field | {"do":"add_effect","tracks":["Violins"],"effect":"width"}
        ritim gitar bir amfiden çalınıyormuş gibi olsun | {"do":"add_effect","tracks":["Ritim Gitar"],"effect":"amp"}
        lead gitara amfi ver | {"do":"add_effect","tracks":["Lead Gitar"],"effect":"amp"}
        make the bass sound like it goes through an amplifier | {"do":"add_effect","tracks":["Bass"],"effect":"amp"}
        play the telecaster through a tube amp | {"do":"add_effect","tracks":["Telecaster"],"effect":"amp"}
        bütün şarkıya limiter ekle, tepeler taşmasın | {"do":"add_effect","tracks":["Master"],"effect":"limiter"}
        mikse kompresör koy | {"do":"add_effect","tracks":["Master"],"effect":"compressor"}
        a limiter on the whole mix | {"do":"add_effect","tracks":["Master"],"effect":"limiter"}
        put an eq on the master | {"do":"add_effect","tracks":["Master"],"effect":"eq"}
        vokale ekolayzer ve salon sesi ekle | {"do":"add_effect","tracks":["Vokal"],"effect":"eq"},{"do":"add_effect","tracks":["Vokal"],"effect":"reverb"}
        gitara yankı ver | {"do":"add_effect","tracks":["Gitar"],"effect":"delay"}
        flüte tremolo koy | {"do":"add_effect","tracks":["Flüt"],"effect":"tremolo"}
        solo gitara phaser ekle | {"do":"add_effect","tracks":["Solo Gitar"],"effect":"phaser"}
        bası distortion ile kirlet | {"do":"add_effect","tracks":["Bas"],"effect":"drive"}
        davulun reverb'ünü kaldır | {"do":"remove_effect","tracks":["Davul"],"effect":"reverb"}
        vokaldeki yankıyı sil | {"do":"remove_effect","tracks":["Vokal"],"effect":"delay"}
        add chorus to the electric piano | {"do":"add_effect","tracks":["Electric Piano"],"effect":"chorus"}
        make the violin wobble with a tremolo | {"do":"add_effect","tracks":["Violin"],"effect":"tremolo"}
        take the delay off the snare | {"do":"remove_effect","tracks":["Snare"],"effect":"delay"}
        a gate for the toms | {"do":"add_effect","tracks":["Toms"],"effect":"gate"}
        gitarı sustur | {"do":"mute","tracks":["Gitar"]}
        flütün susturmasını kaldır | {"do":"unmute","tracks":["Flüt"]}
        gitarı geri aç, yine çalsın | {"do":"unmute","tracks":["Gitar"]}
        davul hariç bütün kanalları sustur | {"do":"mute","all_except":["Davul"]}
        sadece vokal ile piyano duyulsun | {"do":"solo","tracks":["Vokal","Piyano"]}
        yalnızca bası dinlet | {"do":"solo","tracks":["Bas"]}
        soloyu kapat, hepsi çalsın | {"do":"unsolo","tracks":["Bas"]}
        I just want the flute and the piano | {"do":"solo","tracks":["Flute","Piano"]}
        let me hear nothing but the drums | {"do":"solo","tracks":["Drums"]}
        silence the tambourine | {"do":"mute","tracks":["Tambourine"]}
        mute all tracks but the bass | {"do":"mute","all_except":["Bass"]}
        turn the flute back on | {"do":"unmute","tracks":["Flute"]}
        flüt kanalını sil | {"do":"delete","tracks":["Flüt"]}
        delete the tambourine track | {"do":"delete","tracks":["Tambourine"]}
        flüt kanalının adı Ney olsun | {"do":"rename","track":"Flüt","name":"Ney"}
        rename the piano to Upright | {"do":"rename","track":"Piano","name":"Upright"}
        gitar kanalını kopyala | {"do":"duplicate","tracks":["Gitar"]}
        flütü çoğalt | {"do":"duplicate","tracks":["Flüt"]}
        keman kanalından bir tane daha olsun | {"do":"duplicate","tracks":["Keman"]}
        flütten bir kopya daha çıkar | {"do":"duplicate","tracks":["Flüt"]}
        make another copy of the violin track | {"do":"duplicate","tracks":["Violin"]}
        şarkıyı bir yarım ses indir | {"do":"transpose","tracks":["Master"],"semitones":-1}
        şarkı bana tiz geliyor, bir tam ses aşağıdan olsun | {"do":"transpose","tracks":["Master"],"semitones":-2}
        sesime göre dört yarım ses pes olsun parça | {"do":"transpose","tracks":["Master"],"semitones":-4}
        bütün parçayı üç yarım ses yükselt | {"do":"transpose","tracks":["Master"],"semitones":3}
        şarkıyı yarım ses tizleştir | {"do":"transpose","tracks":["Master"],"semitones":1}
        flütü bir oktav yukarıdan çal | {"do":"transpose","tracks":["Flüt"],"semitones":12}
        bası bir oktav aşağı al | {"do":"transpose","tracks":["Bas"],"semitones":-12}
        parça yarım ses daha kalın olsun | {"do":"transpose","tracks":["Master"],"semitones":-1}
        bütün kanalları bir tam ses pesleştir | {"do":"transpose","tracks":["Master"],"semitones":-2}
        take the strings down an octave | {"do":"transpose","tracks":["Strings"],"semitones":-12}
        gitarı iki yarım ses pesleştir | {"do":"transpose","tracks":["Gitar"],"semitones":-2}
        the song is too low for my voice, raise it by a whole tone | {"do":"transpose","tracks":["Master"],"semitones":2}
        take everything down a semitone | {"do":"transpose","tracks":["Master"],"semitones":-1}
        the flute one octave lower | {"do":"transpose","tracks":["Flute"],"semitones":-12}
        lift the violin by an octave | {"do":"transpose","tracks":["Violin"],"semitones":12}
        şarkıyı Sol majöre getir | {"do":"change_key","key":"G major"}
        Fa diyez minörden çalalım | {"do":"change_key","key":"F# minor"}
        parçayı Fa minörden söyleyeceğim | {"do":"change_key","key":"F minor"}
        bunu Re minörde istiyorum | {"do":"change_key","key":"D minor"}
        parçanın tonu Si minör olsun | {"do":"change_key","key":"B minor"}
        şarkının tonu Mi majör olsun | {"do":"change_key","key":"E major"}
        I want to sing this in C major | {"do":"change_key","key":"C major"}
        bring the song into B minor | {"do":"change_key","key":"B minor"}
        gitar çok robotik, daha doğal çalınsın | {"do":"play_notes","tracks":["Gitar"],"how":"human"}
        flüt makine çalıyor gibi, canlı dursun | {"do":"play_notes","tracks":["Flüt"],"how":"human"}
        trampet robot gibi vuruyor, insan çalmış gibi olsun | {"do":"play_notes","tracks":["Trampet"],"how":"human"}
        piyanonun tuşlarına daha hafif basılsın | {"do":"play_notes","tracks":["Piyano"],"how":"softer"}
        gitar daha yumuşak çalınsın | {"do":"play_notes","tracks":["Gitar"],"how":"softer"}
        davula daha sert vurulsun | {"do":"play_notes","tracks":["Davul"],"how":"harder"}
        piyanoyu daha güçlü çal | {"do":"play_notes","tracks":["Piyano"],"how":"harder"}
        bas notaları kısa ve kesik olsun | {"do":"play_notes","tracks":["Bas"],"how":"short"}
        flüt notaları bağlı çalsın, arada boşluk olmasın | {"do":"play_notes","tracks":["Flüt"],"how":"smooth"}
        gitar akorlarını tıngırdat | {"do":"play_notes","tracks":["Gitar"],"how":"strummed"}
        zillere swing ver | {"do":"play_notes","tracks":["Zil"],"how":"swing"}
        ritim biraz sallansın, swing olsun | {"do":"play_notes","tracks":["Davul"],"how":"swing"}
        flütün notalarını ızgaraya çek | {"do":"play_notes","tracks":["Flüt"],"how":"on_grid"}
        bas vuruşları tam ızgarada olsun | {"do":"play_notes","tracks":["Bas"],"how":"on_grid"}
        the piano sounds stiff, make it more alive | {"do":"play_notes","tracks":["Piano"],"how":"human"}
        the hi-hats are too mechanical | {"do":"play_notes","tracks":["Hats"],"how":"human"}
        the bass sounds programmed, humanize it | {"do":"play_notes","tracks":["Bass"],"how":"human"}
        play the flute gently, with a soft touch | {"do":"play_notes","tracks":["Flute"],"how":"softer"}
        hit the drums harder | {"do":"play_notes","tracks":["Drums"],"how":"harder"}
        short staccato notes for the violins | {"do":"play_notes","tracks":["Violins"],"how":"short"}
        connect the notes of the flute | {"do":"play_notes","tracks":["Flute"],"how":"smooth"}
        put the piano on the grid | {"do":"play_notes","tracks":["Piano"],"how":"on_grid"}
        let the hats swing a little | {"do":"play_notes","tracks":["Hats"],"how":"swing"}
        davul vuruşları kaymış, zamanına otursun | {"do":"fix_timing","tracks":["Davul"]}
        gitar ritmi tutturamamış, düzelt | {"do":"fix_timing","tracks":["Gitar"]}
        flüt geç kalıyor, vuruşun üstüne gelsin | {"do":"fix_timing","tracks":["Flüt"]}
        the guitar drags behind the beat | {"do":"fix_timing","tracks":["Guitar"]}
        vokal detone, akordunu düzelt | {"do":"tune","track":"Vokal"}
        şarkıcı bazı yerlerde notaları tutturamıyor | {"do":"tune","track":"Vokal"}
        the backing singer is off key, fix it | {"do":"tune","track":"Backing Vocals"}
        vokale üstten eşlik eden bir ses daha ekle | {"do":"add_harmony","track":"Vokal"}
        vokali çift ses yap | {"do":"add_harmony","track":"Vokal"}
        double the singer | {"do":"add_harmony","track":"Vocals"}
        gitar kaydındaki cızırtıyı temizle | {"do":"reduce_noise","tracks":["Gitar"]}
        vokalde oda uğultusu var, azalt | {"do":"reduce_noise","tracks":["Vokal"]}
        remove the hiss from the flute recording | {"do":"reduce_noise","tracks":["Flute"]}
        vokalin s harfleri kulağı tırmalıyor | {"do":"soften_s","tracks":["Vokal"]}
        the s sounds of the singer are too sharp | {"do":"soften_s","tracks":["Vocals"]}
        vokalin söylemediği yerleri kes | {"do":"remove_silence","tracks":["Vokal"]}
        gitarın sustuğu aralar çıksın | {"do":"remove_silence","tracks":["Gitar"]}
        remove the gaps where the trumpet does not play | {"do":"remove_silence","tracks":["Trumpet"]}
        flütü efektleriyle tek bir ses kaydına çevir | {"do":"to_audio","track":"Flüt"}
        bounce the piano to audio | {"do":"to_audio","track":"Piano"}
        vokal girince gitar kısılsın | {"do":"duck","tracks":["Gitar"],"under":"Vokal"}
        kick vurdukça bas geri çekilsin | {"do":"duck","tracks":["Bas"],"under":"Kick"}
        piyano ile flüt vokalin önüne geçmesin, vokal söylerken alçalsınlar | {"do":"duck","tracks":["Piyano","Flüt"],"under":"Vokal"}
        the piano should step back while the singer sings | {"do":"duck","tracks":["Piano"],"under":"Vocals"}
        let the bass dip with every kick | {"do":"duck","tracks":["Bass"],"under":"Kick"}
        tempoyu 124 yap | {"do":"tempo","bpm":124}
        şarkının temposunu 95'e düşür | {"do":"tempo","bpm":95}
        set the bpm to 108 | {"do":"tempo","bpm":108}
        slow the song down to 90 bpm | {"do":"tempo","bpm":90}
        parçayı çalışacağım, yüzde 60 hızda çal | {"do":"practice","percent":60}
        kulaktan çıkarmak için yarı hızda dinlet | {"do":"practice","percent":50}
        piyano partisini çıkarıyorum, yarı hızda dinleyeyim | {"do":"practice","percent":50}
        çalışırken biraz daha yavaş çalsın, tempoya dokunma | {"do":"practice","percent":80}
        prova için yavaş çal, yüzde 75 olsun | {"do":"practice","percent":75}
        normal hızına geri dön | {"do":"practice","percent":100}
        yavaşlatmayı bırak, gerçek hızında çalsın | {"do":"practice","percent":100}
        play it at half speed so that I can learn it | {"do":"practice","percent":50}
        slow playback to 80% for rehearsal | {"do":"practice","percent":80}
        play it at the normal speed again | {"do":"practice","percent":100}
        metronomu çalıştır | {"do":"metronome_on"}
        metronomu kapat | {"do":"metronome_off"}
        klik sussun | {"do":"metronome_off"}
        kayıtta klik sesi istiyorum | {"do":"metronome_on"}
        start the metronome | {"do":"metronome_on"}
        no more click please | {"do":"metronome_off"}
        nihavent makamında çalsın | {"do":"makam","makam":"Nihavent","last_note":"as_written"}
        hüseyni makamına geçelim | {"do":"makam","makam":"Hüseyni","last_note":"as_written"}
        segâh perdeleriyle akortla | {"do":"makam","makam":"Segâh","last_note":"as_written"}
        çalgıları hüzzam perdelerine göre akortla, karar la olsun | {"do":"makam","makam":"Hüzzam","last_note":"A"}
        sazları hicaz perdelerine göre akortla, karar mi olsun | {"do":"makam","makam":"Hicaz","last_note":"E"}
        kürdi makamı olsun, karar sol | {"do":"makam","makam":"Kürdi","last_note":"G"}
        makam istemiyorum, normal piyano akorduna dön | {"do":"makam","makam":"none","last_note":"as_written"}
        tune the instruments to the makam Kürdi | {"do":"makam","makam":"Kürdi","last_note":"as_written"}
        back to the normal tuning, no makam | {"do":"makam","makam":"none","last_note":"as_written"}
        bu hâli "ilk miks" adıyla kaydet | {"do":"save_version","name":"ilk miks"}
        şimdiki durumu sakla, adı "deneme 2" olsun | {"do":"save_version","name":"deneme 2"}
        save the song as it is under the name "demo" | {"do":"save_version","name":"demo"}
        nakaratı tekrar et | {"do":"repeat_section","section":"Nakarat"}
        ilk kıtayı iki kez çal | {"do":"repeat_section","section":"Kıta 1"}
        play the bridge twice | {"do":"repeat_section","section":"Bridge"}
        ara bölümünü çıkar | {"do":"delete_section","section":"Ara"}
        cut the second verse | {"do":"delete_section","section":"Verse 2"}
        köprüyü döngüye al | {"do":"loop_section","section":"Köprü"}
        keep playing the chorus over and over | {"do":"loop_section","section":"Chorus"}
        köprüyü döngüde ve yarı hızda çal | {"do":"loop_section","section":"Köprü"},{"do":"practice","percent":50}
        loop the bridge at 70 percent speed | {"do":"loop_section","section":"Bridge"},{"do":"practice","percent":70}
        2 ile 5. ölçü arasında dönsün | {"do":"loop_bars","from":2,"to":5}
        döngüyü bırak | {"do":"stop_loop"}
        girişi bir sonraki bölümle değiştir | {"do":"move_section","section":"Giriş","direction":"later"}
        put the bridge before the chorus | {"do":"move_section","section":"Bridge","direction":"earlier"}
        şarkı 4 ölçüde yavaş yavaş sönsün | {"do":"fade_out","bars":4}
        ilk 3 ölçü sessizlikten açılsın | {"do":"fade_in","bars":3}
        end with a fade of 6 bars | {"do":"fade_out","bars":6}
        şarkıya bir ney ekle | {"do":"new_part","instrument":"woodwinds","style":"breathy ney flute"}
        gitar da olsun, akustik ve sakin | {"do":"new_part","instrument":"guitar","style":"calm acoustic guitar"}
        parçaya piyano ekler misin | {"do":"new_part","instrument":"keyboard","style":"warm piano"}
        bir trompet ekler misin | {"do":"new_part","instrument":"brass","style":"bright trumpet"}
        keman da ekle, uzun notalar çalsın | {"do":"new_part","instrument":"strings","style":"long smooth violin notes"}
        add a cello line | {"do":"new_part","instrument":"strings","style":"slow cello line"}
        we need a tambourine | {"do":"new_part","instrument":"percussion","style":"light tambourine"}
        düzeyleri sen ayarla, dengeli olsun | {"do":"balance"}
        mix the levels for me | {"do":"balance"}
        bizim şarkı şu albümdeki gibi tınlasın | {"do":"match_tone"}
        match the sound of a song I like | {"do":"match_tone"}
        altına pop tarzı bir orkestra koy, akorlar C G Am F | {"do":"band","style":"pop","chords":"C | G | Am | F"}
        caz üçlüsü eşlik etsin | {"do":"band","style":"jazz","chords":""}
        dokuz sekizlik roman altyapısı istiyorum | {"do":"band","style":"aksak","chords":""}
        şarkıya bütün bir grup eşlik etsin, bossa nova olsun | {"do":"band","style":"bossa-nova","chords":""}
        Em Am D G akorlarıyla slow bir altyapı hazırla | {"do":"band","style":"ballad","chords":"Em | Am | D | G"}
        a backing band in reggae style | {"do":"band","style":"reggae","chords":""}
        make a funk backing track with E7 and A7 | {"do":"band","style":"funk","chords":"E7 | A7"}
        a blues band behind me, please | {"do":"band","style":"shuffle","chords":""}
        flütü dondur, bilgisayar zorlanıyor | {"do":"freeze","tracks":["Flüt"]}
        program takılıyor, orgu ve synthi dondur | {"do":"freeze","tracks":["Org","Synth"]}
        piyanoyu çöz | {"do":"unfreeze","tracks":["Piyano"]}
        freeze the strings to save CPU | {"do":"freeze","tracks":["Strings"]}
        unfreeze the synth | {"do":"unfreeze","tracks":["Synth"]}
        bunu notaya dök, yazdıracağım | {"do":"open","window":"sheet_music"}
        piyanistin çalması için partisyon lazım | {"do":"open","window":"sheet_music"}
        print the score for the players | {"do":"open","window":"sheet_music"}
        sözleri ve akorları kâğıda bas | {"do":"open","window":"song_sheet"}
        a lead sheet with chords and lyrics | {"do":"open","window":"song_sheet"}
        karaoke videosu yap | {"do":"open","window":"lyric_video"}
        make a video with the words | {"do":"open","window":"lyric_video"}
        vokalin ne söylediğini yazıya dök | {"do":"open","window":"lyrics"}
        şarkıcının okuduğu sözleri çıkar | {"do":"open","window":"lyrics"}
        write down the lyrics that she sings | {"do":"open","window":"lyrics"}
        miksimi profesyonel bir şarkıyla yan yana dinlemek istiyorum | {"do":"open","window":"compare"}
        A/B my mix with a reference track | {"do":"open","window":"compare"}
        şarkı kaç LUFS | {"do":"open","window":"loudness"}
        how loud is my mix in LUFS | {"do":"open","window":"loudness"}
        bağlamamı akort etmem lazım | {"do":"open","window":"tuner"}
        I need to tune my guitar strings | {"do":"open","window":"tuner"}
        diskimdeki döngülere bakmak istiyorum | {"do":"open","window":"sounds"}
        browse my samples | {"do":"open","window":"sounds"}
        şarkı bitti, dosya olarak ver | {"do":"open","window":"export"}
        export the finished song as WAV | {"do":"open","window":"export"}
        davul kanallarını bir klasöre topla | {"do":"folder","tracks":["Kick","Trampet","Zil"],"name":"Davullar"}
        gitarları "Gitarlar" diye bir klasöre koy | {"do":"folder","tracks":["Ritim Gitar","Solo Gitar"],"name":"Gitarlar"}
        davul klasörünü dağıt | {"do":"remove_folder","folder":"Davul"}
        vokal klasörünü kaldır, içindekiler dursun | {"do":"remove_folder","folder":"Vokal"}
        yaylılar klasöründeki her şeyi kıs | {"do":"quieter","tracks":["Yaylılar"],"db":4}
        gitar klasörünü sessize al | {"do":"mute","tracks":["Gitarlar"]}
        sadece vokal klasörünü dinlemek istiyorum | {"do":"solo","tracks":["Vokaller"]}
        klavye klasörü hariç hepsini sustur | {"do":"mute","all_except":["Klavyeler"]}
        geri vokal klasörüne biraz reverb ekle | {"do":"add_effect","tracks":["Geri Vokaller"],"effect":"reverb"}
        turn up all tracks in the guitar folder | {"do":"louder","tracks":["Guitars"],"db":4}
        mute the whole vocal folder | {"do":"mute","tracks":["Vocals"]}
        everything except the synth folder should be quieter | {"do":"quieter","all_except":["Synths"],"db":4}
        group the strings in a folder | {"do":"folder","tracks":["Violins","Cello"],"name":"Strings"}
        put the drum tracks together in a folder called Rhythm | {"do":"folder","tracks":["Kick","Snare","Hats"],"name":"Rhythm"}
        get rid of the strings folder but keep its tracks | {"do":"remove_folder","folder":"Strings"}
        vokal sıcak ve yakından gelsin | {"do":"sound","tracks":["Vokal"],"like":"warm_voice"}
        vokal telefondan geliyormuş gibi olsun | {"do":"sound","tracks":["Vokal"],"like":"telephone"}
        ses masalsı gelsin, bulutların üstünde gibi | {"do":"sound","tracks":["Vokal"],"like":"dreamy_voice"}
        vokal net ve parlak dursun | {"do":"sound","tracks":["Vokal"],"like":"clear_voice"}
        rap yapıyorum, sesim önde ve sıkı dursun | {"do":"sound","tracks":["Vokal"],"like":"rap_voice"}
        konuşma kaydı podcast gibi duyulsun | {"do":"sound","tracks":["Konuşma"],"like":"podcast"}
        davullar eski kasetten çalıyormuş gibi, lo-fi olsun | {"do":"sound","tracks":["Davul"],"like":"lofi_tape"}
        gitar metal gibi tınlasın | {"do":"sound","tracks":["Gitar"],"like":"metal_rhythm"}
        davul kocaman ve dolu çalsın | {"do":"sound","tracks":["Davul"],"like":"big_drums"}
        basın sesi telefonda bile çıksın, hafif bozuk olabilir | {"do":"sound","tracks":["Bas"],"like":"dirty_bass"}
        synth geniş ve uzakta dursun | {"do":"sound","tracks":["Synth"],"like":"wide_and_far"}
        bağlamanın sesini güzelleştir | {"do":"sound","tracks":["Bağlama"],"like":"acoustic"}
        şarkının tamamı daha sıcak ve yüksek dursun | {"do":"sound","tracks":["Master"],"like":"warm_and_loud"}
        bütün şarkıya hafif bir son cila | {"do":"sound","tracks":["Master"],"like":"light_polish"}
        a dreamy sound for the singer | {"do":"sound","tracks":["Vocals"],"like":"dreamy_voice"}
        make the voice clear and bright | {"do":"sound","tracks":["Vocals"],"like":"clear_voice"}
        the drums should sound big and full | {"do":"sound","tracks":["Drums"],"like":"big_drums"}
        give the guitar a crunchy rock tone | {"do":"sound","tracks":["Guitar"],"like":"crunch"}
        a dirty bass that small speakers can play | {"do":"sound","tracks":["Bass"],"like":"dirty_bass"}
        a wide and distant sound for the synth | {"do":"sound","tracks":["Synth"],"like":"wide_and_far"}
        a light polish on the whole song | {"do":"sound","tracks":["Master"],"like":"light_polish"}
        mikrofonla nasıl kayıt yaparım | {"do":"help","about":"kayıt"}
        makam ayarı nerede | {"do":"help","about":"makam"}
        klik sesi nasıl açılıyor | {"do":"help","about":"metronom"}
        mikrofonu ve hoparlörü nereden seçiyorum | {"do":"help","about":"ses kartı"}
        how do I turn on the click | {"do":"help","about":"metronome"}
        bir kanalı dondurmak ne demek | {"do":"help","about":"dondurma"}
        how do I add a plug-in | {"do":"help","about":"plug-ins"}
        where can I change the shortcuts | {"do":"help","about":"shortcuts"}
        what does ducking mean | {"do":"help","about":"ducking"}
        kısa filmime müzik yapacağım, videoyu aç | {"do":"open","window":"add_video"}
        I want to score a film | {"do":"open","window":"add_video"}
        videoyu altyazılı kaydet | {"do":"open","window":"save_video"}
        export the film with my music | {"do":"open","window":"save_video"}
        konuşmadaki ııı'ları ve uzun duraklamaları at | {"do":"open","window":"clean_speech"}
        remove the ums and repeated words from the podcast | {"do":"open","window":"clean_speech"}
        bu döngüden bir şarkı yap | {"do":"build_song","kind":"pop"}
        şu sekiz ölçüyü baştan sona bir rap parçasına çevir | {"do":"build_song","kind":"rap"}
        bundan kulüpte çalınacak bir parça kur | {"do":"build_song","kind":"dance"}
        turn this loop into a full song | {"do":"build_song","kind":"pop"}
        arrange these few bars as a slow love song | {"do":"build_song","kind":"ballad"}
        I need thirty seconds for a clip, make it from the loop | {"do":"build_song","kind":"short"}
        nakarattan önce davul geçişi olsun | {"do":"fill_into","section":"Nakarat"}
        davulcu köprüye bir atakla girsin | {"do":"fill_into","section":"Köprü"}
        a drum fill before the hook | {"do":"fill_into","section":"Hook"}
        12. ölçüye not yaz: gitar burada erken giriyor | {"do":"comment","text":"gitar burada erken giriyor","bar":12}
        not al, sözleri yarın bitireceğim | {"do":"comment","text":"sözleri yarın bitireceğim","bar":0}
        leave a note at bar 9: try a higher harmony | {"do":"comment","text":"try a higher harmony","bar":9}
        remember that the mix still needs work | {"do":"comment","text":"the mix still needs work","bar":0}
        demin çaldığımı kaydet | {"do":"capture"}
        kayıt kapalıydı ama az önce güzel bir şey çaldım, kalsın | {"do":"capture"}
        I forgot to press record, keep what I played | {"do":"capture"}
        ağzımla yaptığım ritmi davula dönüştür | {"do":"beatbox","track":"Ses"}
        make real drums out of my beatboxing | {"do":"beatbox","track":"Mouth"}
        arkadaşımın projesindeki kanalları buraya getir | {"do":"open","window":"other_project"}
        import a track from another project | {"do":"open","window":"other_project"}
        şarkıya yazdığım notları göster | {"do":"open","window":"comments"}
        bugün günlerden ne | {"do":"none"}
        bana bir hikâye anlat | {"do":"none"}
        book a table for tonight | {"do":"none"}
        write me an email | {"do":"none"}
        """#
}
