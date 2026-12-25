// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// A whole song to look at, listen to and take apart, for somebody who has just
/// installed the app. It is made here, by the same tools that everybody has:
/// a band, a melody, a form and fills.
public struct ExampleSong {
    public private(set) var project = Project()
    /// Whose faders still have to fit the instruments of this Mac.
    public private(set) var band: [BandRole: Project.Track] = [:]
    public private(set) var melody: UUID?

    /// Where each note begins, how long it is, and which one it is, in quarter
    /// notes: eight bars over A minor, F, C and G.
    static let tune: [(start: Double, length: Double, pitch: Int)] = [
        (0, 0.75, 76), (0.75, 0.75, 74), (1.5, 1, 72), (3, 0.5, 69), (3.5, 0.5, 72),
        (4, 1.5, 72), (5.5, 0.5, 69), (6, 1.5, 69),
        (8, 0.75, 76), (8.75, 0.75, 74), (9.5, 1, 76), (11, 0.5, 79), (11.5, 0.5, 76),
        (12, 2.5, 74), (15, 0.5, 71), (15.5, 0.5, 74),
        (16, 0.75, 76), (16.75, 0.75, 74), (17.5, 1, 72), (19, 0.5, 69), (19.5, 0.5, 72),
        (20, 1.5, 77), (21.5, 0.5, 76), (22, 1.5, 72),
        (24, 0.75, 79), (24.75, 0.75, 76), (25.5, 1, 74), (27, 0.5, 72), (27.5, 0.5, 74),
        (28, 1, 71), (29, 1, 74), (30, 1.5, 74),
    ]

    public init(instrument: (BandRole, [String]) -> Project.Effect) {
        let key = Key(note: 9, minor: true)
        guard let style = BandStyle.all.first(where: { $0.id == "pop" }), let line = ChordProgression.all.first(where: { $0.id == Self.chords })?.line(in: key) else { return }
        band = project.addBand(.init(style: style, line: line, repeats: 8 / line.bars.count, key: key), instrument: instrument)
        let end = project.tempoMap.start(ofBar: 8)
        let tune = project.player(L("Melodi"), "lead", volume: -10)
        if let clip = project.addClip(on: tune, start: 0, length: end) {
            project.setNotes(Self.tune.map { Note(start: $0.start, length: $0.length, pitch: $0.pitch, velocity: $0.start.truncatingRemainder(dividingBy: 4) == 0 ? 100 : 86) }, of: clip)
        }
        melody = tune
        var sends = [(track: tune, level: -12.0)]
        for (role, level) in [(BandRole.chords, -20.0), (.arpeggio, -14), (.pad, -16)] { if let track = band[role] { sends.append((track.id, level)) } }
        project.echo(sends)
        project.safeMaster()

        project.loop = Loop(start: 0, end: end, on: false)
        if let form = SongForm.all.first(where: { $0.id == "pop" }), let plan = SongPlan(project, form: form) { project.build(plan) }
        project.loop = nil
        var details = SongDetails()
        details.title = L("Örnek şarkı")
        project.setDetails(details)
        write()
    }

    static let chords = "minor-six"

    /// A walk through the app, at the places where there is something to see.
    private mutating func write() {
        project.addRemark(L("Boşluk tuşu çalar ve durdurur. Bu şarkıda her şeyi deneyebilirsiniz: ⌘Z geri alır, aslı da hep burada."), at: nil)
        project.addRemark(L("⌘J ile asistana isteğinizi yazın: “bası biraz kıs”, “nakaratı bir kez daha çal”. İlk kullanımda modeli indirmeyi sorar."), at: nil)
        let texts = [
            1: L("Bir klibe çift tıklayın: notaları altta açılır, sürükleyerek değiştirirsiniz."),
            2: L("Davul buraya bir geçişle giriyor. Başka bir geçiş için davul klibini açıp Geçiş'e tıklayın."),
            5: L("Köprü sizin: + ile bir ses kanalı ekleyin, R'ye, sonra kırmızı düğmeye basıp söyleyin."),
            7: L("Beğendiniz mi? Dosya > Dışa aktar… şarkıyı bir dosyaya yazar."),
        ]
        for (index, text) in texts.sorted(by: { $0.key < $1.key }) where project.sections.indices.contains(index) { project.addRemark(text, at: project.sections[index].start) }
    }
}
