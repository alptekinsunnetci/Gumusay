// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import GumusayCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        Form {
            Toggle(L("Yeni sürümleri günde bir kez denetle"), isOn: $updater.automaticChecks)
            LabeledContent(L("Sürüm"), value: "\(AppInfo.version) (\(AppInfo.build))")
            Button(L("Güncellemeleri denetle…")) { updater.checkNow() }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 190)
    }
}
