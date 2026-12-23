// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

// With one of its options the program does that job and ends; otherwise it
// opens the app.
if let status = CommandLineTool.run(CommandLine.arguments) {
    exit(status)
}
GumusayApp.main()
