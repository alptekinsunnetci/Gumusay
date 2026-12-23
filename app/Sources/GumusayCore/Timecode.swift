// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Times in the form 1:02.345, and the marks of the ruler.
public enum Timecode {
    public static func text(_ seconds: Double) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%d:%02d.%03d", ms / 60_000, ms / 1000 % 60, ms % 1000)
    }

    /// The distance in seconds between two marks that are at least
    /// `spacing` points apart.
    public static func rulerStep(pointsPerSecond: Double, spacing: Double = 70) -> Double {
        let steps: [Double] = [0.1, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
        return steps.first { $0 * pointsPerSecond >= spacing } ?? 1800
    }

    public static func rulerText(_ seconds: Double, step: Double) -> String {
        let tenths = Int((seconds * 10).rounded())
        let text = String(format: "%d:%02d", tenths / 600, tenths / 10 % 60)
        return step < 1 ? text + ".\(tenths % 10)" : text
    }
}
