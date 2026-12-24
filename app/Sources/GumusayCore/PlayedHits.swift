// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Where something is hit, plucked or struck in a recording.
///
/// The same method as `hitsOf` in `engine/src/sampler.cpp`: where the spectrum
/// grows, after the "SuperFlux" of Böck and Widmer (2013), and within that,
/// where the loudness of a millisecond leaves what was there before.
public struct PlayedHit: Equatable, Sendable {
    /// In seconds.
    public var time: Double
    /// How much new sound it brings; only to compare hits with each other.
    public let strength: Double

    public init(time: Double, strength: Double) { (self.time, self.strength) = (time, strength) }

    /// Of samples of one channel.
    public static func all(in sound: [Float], rate: Double, progress: (Double) throws -> Void = { _ in }) throws -> [PlayedHit] {
        let size = 1 << max(8, Int(log2(rate * 0.021).rounded())), hop = max(1, Int((rate * 0.003).rounded())), count = sound.count
        guard count >= size else { return [] }
        // With silence before it, so that a hit at the very beginning grows as well.
        let mono = [Float](repeating: 0, count: size) + sound + [Float](repeating: 0, count: size + hop)
        let frames = (count + size) / hop, bandCount = 40
        let edges = (0...bandCount).map { index -> Int in
            let hertz = 40 * pow(min(16_000, rate * 0.45) / 40, Double(index) / Double(bandCount))
            return min(max(1, Int((hertz * Double(size) / rate).rounded())), size / 2 - 1)
        }
        var bands = [Float](repeating: 0, count: frames * bandCount), loudest: Float = 0
        let fft = FFT(size)
        try mono.withUnsafeBufferPointer { mono in
            for pair in stride(from: 0, to: frames, by: 2) {
                if pair % 1024 == 0 { try progress(0.95 * Double(pair) / Double(frames)) }
                let (first, second) = fft.magnitudes(mono, pair * hop, min(pair + 1, frames - 1) * hop)
                for (frame, strengths) in [(pair, first), (pair + 1, second)] where frame < frames {
                    for band in 0..<bandCount {
                        var most: Float = 0
                        for bin in edges[band]...max(edges[band], edges[band + 1] - 1) { most = max(most, strengths[bin]) }
                        bands[frame * bandCount + band] = most
                        loudest = max(loudest, most)
                    }
                }
            }
        }
        guard loudest > 2e-4 else { return [] }
        for index in bands.indices { bands[index] = log10(1 + 300 * bands[index] / loudest) }

        // A hit is a frame that has more new sound than those around it.
        let back = 3, near = Int((0.045 * rate / Double(hop)).rounded()), wide = Int((0.1 * rate / Double(hop)).rounded())
        var growth = [Double](repeating: 0, count: frames)
        for frame in back..<max(back, frames) {
            let now = frame * bandCount, before = (frame - back) * bandCount
            var sum: Float = 0
            for band in 0..<bandCount {
                let known = max(bands[before + band], bands[before + max(0, band - 1)], bands[before + min(bandCount - 1, band + 1)])
                sum += max(0, bands[now + band] - known)
            }
            growth[frame] = Double(sum) / Double(bandCount)
        }
        var sums = [0.0]
        for value in growth { sums.append(sums.last! + value) }
        let strongest = growth.max() ?? 0
        var hits: [PlayedHit] = []
        for frame in growth.indices where growth[frame] >= strongest * 0.015 && growth[frame] > 0 {
            let here = growth[frame], first = max(0, frame - wide), end = min(frames, frame + wide + 1)
            guard here >= 2 * (sums[end] - sums[first]) / Double(end - first),
                  !growth[max(0, frame - near)..<frame].contains(where: { $0 >= here }), !growth[frame..<min(frames, frame + near + 1)].contains(where: { $0 > here }),
                  let place = begin(near: frame * hop + size / 2, in: mono, rate: rate) else { continue }
            let time = max(0, Double(place - size) / rate)
            if time < Double(count) / rate - 0.03, time > (hits.last?.time ?? -1) + 0.045 { hits.append(PlayedHit(time: time, strength: here)) }
        }
        return hits
    }

    /// The frame says it to a few milliseconds. The hit begins where the
    /// loudness within a millisecond leaves what was there before: that of the
    /// whole sound or only of its treble, wherever it stands out most.
    private static func begin(near middle: Int, in x: [Float], rate: Double) -> Int? {
        let step = max(1, Int((rate * 0.0005).rounded())), start = max(2, middle - Int((0.02 * rate).rounded()))
        let steps = min(Int(0.032 * rate) / step, (x.count - start) / step - 2)
        guard steps > 0 else { return nil }
        var place = middle, contrast = 0.0
        for kind in 0..<3 {
            let loud = (0..<steps).map { index -> Double in
                var sum: Float = 0
                for at in start + index * step..<start + (index + 2) * step {
                    let value = kind == 0 ? x[at] : kind == 1 ? x[at] - x[at - 1] : x[at] - 2 * x[at - 1] + x[at - 2]
                    sum += value * value
                }
                return Double(sum).squareRoot()
            }
            guard let top = loud.indices.max(by: { loud[$0] < loud[$1] }), loud[top] > 0 else { continue }
            // As loud as it was before the hit, at most.
            let quiet = loud[...top].min() ?? 0
            let before = max(min(loud[..<min(12, top)].max() ?? 0, loud[top] * 0.9), quiet)
            let stands = loud[top] / (before + loud[top] * 0.001)
            guard stands > contrast else { continue }
            contrast = stands
            var index = top
            while index > 0, loud[index] > before + 0.1 * (loud[top] - before) { index -= 1 }
            place = start + index * step
        }
        // Noise that fades grows here and there, but is not louder.
        return contrast < 1.6 ? nil : place
    }
}
