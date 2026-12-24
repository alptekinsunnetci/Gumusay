// Copyright 2026 Magic Unicorn Unconventional Technology & Stuff Inc.
// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: Apache-2.0 AND AGPL-3.0-only
//
// Adapted from Majik's Music Studio, StudioTimelineMath.swift
// (https://github.com/Majiks-Studio/majiks-music-studio, commit 5efc421),
// licensed under the Apache License 2.0. Changed for Gümüşay: seconds in
// place of ticks, snapping to given times as well as to a grid, and
// trimming that stops at the ends of the audio file.

import Foundation

public enum TimelineMath {
    /// Magnetic snap: pulls a time to the nearest target, but only when it is
    /// within `threshold` points of it. `grid` is the distance of lines that
    /// are targets too, or `line` gives the one that is nearest to a time.
    public static func snap(
        _ time: Double, to targets: [Double], grid: Double? = nil, line nearest: ((Double) -> Double)? = nil, pointsPerSecond: Double, threshold: Double = 8
    ) -> Double {
        let lines = (grid.map { [line(time, step: $0)] } ?? []) + (nearest.map { [$0(time)] } ?? [])
        guard let nearest = (targets + lines).min(by: { abs($0 - time) < abs($1 - time) }) else { return time }
        return abs(nearest - time) * pointsPerSecond <= threshold ? nearest : time
    }

    /// The nearest line of a grid that begins at 0.
    public static func line(_ time: Double, step: Double) -> Double { max(0, (time / step).rounded()) * step }

    /// Snaps a moving clip with whichever of its ends is nearer to a target.
    /// Returns how far to move it.
    public static func snapMove(
        from start: Double, length: Double, by distance: Double, to targets: [Double], grid: Double? = nil,
        line: ((Double) -> Double)? = nil, pointsPerSecond: Double
    ) -> Double {
        let snapped = [start, start + length].compactMap { edge -> Double? in
            let time = snap(edge + distance, to: targets, grid: grid, line: line, pointsPerSecond: pointsPerSecond)
            return time == edge + distance ? nil : time - edge
        }
        return snapped.min { abs($0 - distance) < abs($1 - distance) } ?? distance
    }

    public enum TrimEdge: Sendable { case leading, trailing }

    /// Trims one edge of a clip. The result keeps at least `minLength`, does
    /// not begin before 0 and has no more than the file has.
    public static func trimmed(
        start: Double, offset: Double, length: Double, fileLength: Double, edge: TrimEdge, to time: Double, minLength: Double
    ) -> (start: Double, offset: Double, length: Double) {
        switch edge {
        case .leading:
            let first = max(0, start - offset)
            let newStart = min(max(first, time), start + length - minLength)
            return (newStart, offset + newStart - start, start + length - newStart)
        case .trailing:
            let newEnd = min(max(time, start + minLength), start + fileLength - offset)
            return (start, offset, newEnd - start)
        }
    }
}
