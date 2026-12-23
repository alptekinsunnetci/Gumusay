// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Translates a text the user sees. The key is the Turkish text itself and
/// must be a literal, so that scripts/check-strings.py finds it; other
/// languages are in resources/<language>.lproj. Format specifiers: %@ for
/// strings, %ld for integers.
public func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, comment: "")
    return args.isEmpty ? format : String(format: format, locale: .current, arguments: args)
}
