// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import GumusayCore
import SwiftUI

/// The window of the first versions: what Gümüşay is and what comes next.
struct WelcomeView: View {
    @EnvironmentObject private var updater: Updater

    private static let logo = Bundle.main.url(forResource: "Logo", withExtension: "png").flatMap(NSImage.init(contentsOf:))

    private var steps: [(version: String, text: String)] {
        [
            ("0.1", L("Çok kanallı kayıt, klip düzenleme, 6 stem ayrıştırma")),
            ("0.2", L("Mikser, otomasyon, AU ve VST3 eklentileri")),
            ("0.3", L("Piano roll, enstrümanlar, sesten MIDI'ye")),
            ("0.4", L("Projenin tonuna ve temposuna uyan parça üretimi")),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            if let logo = Self.logo {
                Image(nsImage: logo).resizable().scaledToFit().frame(width: 720)
            }
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Açık kaynaklı DAW. Yapay zekâ Mac'inizde çalışır, sesiniz Mac'inizden çıkmaz."))
                    .font(.title3)
                Text(L("Bu, kurulum ve güncelleme zincirini deneyen ilk ön sürüm; henüz ses düzenlemiyor. Sırada:"))
                    .foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    ForEach(steps, id: \.version) { step in
                        GridRow {
                            Text(step.version).monospacedDigit().bold()
                            Text(step.text)
                        }
                    }
                }
                HStack {
                    Text(L("Sürüm %@", AppInfo.version)).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Güncellemeleri denetle…")) { updater.checkNow() }
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(width: 720, alignment: .leading)
        }
        .background(Color(red: 0.01, green: 0.015, blue: 0.05))
    }
}
