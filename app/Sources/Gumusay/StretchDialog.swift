// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

/// Asks how fast and how high clips are to play.
struct StretchDialog: View {
    let question: Session.StretchQuestion
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var follows: Bool
    /// In percent.
    @State private var speed: Double
    @State private var own: Double
    @State private var pitch: Double
    @State private var listening = false
    @State private var heardNothing = false

    init(question: Session.StretchQuestion) {
        self.question = question
        let clip = question.first
        _follows = State(initialValue: clip.tempo != nil)
        _speed = State(initialValue: clip.speed * 100)
        // Without a word about it: as it plays now is right.
        _own = State(initialValue: clip.tempo ?? Session.shared.project.tempo(at: clip.start).bpm / clip.speed)
        _pitch = State(initialValue: clip.pitch)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Hız ve perde")).font(.headline)
            Form {
                Picker(L("Hız"), selection: $follows) {
                    Text(L("Sabit")).tag(false)
                    Text(L("Projenin temposuna uyar")).tag(true)
                }
                .pickerStyle(.radioGroup)
                if follows {
                    LabeledContent(L("Kendi temposu")) {
                        HStack(spacing: 6) {
                            number(L("Kendi temposu"), $own, digits: 2)
                            Button(L("Yarısı")) { own /= 2 }.disabled(own / 2 < Tempo.range.lowerBound)
                            Button(L("İki katı")) { own *= 2 }.disabled(own * 2 > Tempo.range.upperBound)
                            Button(L("Dinleyip bul")) { listen() }.disabled(listening)
                            if listening { ProgressView().controlSize(.small) }
                        }
                    }
                } else {
                    LabeledContent(L("Yüzde")) {
                        HStack(spacing: 6) {
                            number(L("Yüzde"), $speed, digits: 1)
                            Slider(value: $speed, in: 50...200).frame(width: 150)
                        }
                    }
                }
                LabeledContent(L("Perde")) {
                    HStack(spacing: 6) {
                        number(L("Perde"), $pitch, digits: 2)
                        Stepper(L("Perde"), value: $pitch, in: Stretch.pitches).labelsHidden()
                        Text(L("yarım ses")).foregroundStyle(.secondary)
                    }
                }
            }
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("Sıfırla")) { (follows, speed, pitch) = (false, 100, 0) }
                Spacer()
                Button(L("İptal")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Uygula")) {
                    dismiss()
                    session.stretch(question.clips, speed: speed / 100, pitch: pitch, following: follows ? own : nil)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isPossible || session.isRecording)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func number(_ name: String, _ value: Binding<Double>, digits: Int) -> some View {
        TextField(name, value: value, format: .number.precision(.fractionLength(0...digits)))
            .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
    }

    private var isPossible: Bool {
        guard Stretch.pitches.contains(pitch) else { return false }
        return follows ? Tempo.range.contains(own) : Stretch.speeds.contains(speed / 100)
    }

    private var note: String {
        if heardNothing { return L("Düzenli bir vuruş duyulmadı.") }
        guard isPossible else { return L("Hız yüzde 25 ile 400, perde −24 ile 24 yarım ses arasında olabilir.") }
        let clip = question.first
        let new = follows ? session.project.tempo(at: clip.start).bpm / own : speed / 100
        let length = Timecode.text(clip.length * clip.speed / new)
        return question.clips.count == 1
            ? L("Klip %@ yerine %@ sürecek. Hız perdeyi, perde de hızı değiştirmez.", Timecode.text(clip.length), length)
            : L("%ld klip değişecek ve birbirine göre yerlerini koruyacak.", question.clips.count)
    }

    private func listen() {
        listening = true
        heardNothing = false
        Task {
            let tempo = await session.hear(question.first)?.tempo
            listening = false
            // It sounds faster than it is if it is stretched already.
            if let tempo { own = tempo.bpm / question.first.speed } else { heardNothing = true }
        }
    }
}
