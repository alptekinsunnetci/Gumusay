// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// The noise that is all through a recording, such as the hiss of a
/// preamplifier, a fan or the hum of the mains, and how to take it away.
///
/// It is learned from the quietest moments. Then every frequency of every
/// moment is made as quiet as it is likely to be noise, after Ephraim and
/// Malah (1985), with the second step of Plapous, Marro and Scalart (2006)
/// that keeps attacks sharp.
public struct NoiseReduction: Equatable, Sendable {
    /// How strong the noise is at each frequency of the transform.
    let profile: [Float]
    let size: Int
    /// Of the noise, in dB; nil if there is none to speak of.
    public let level: Double?
    /// By how much it gets quieter at most, in dB.
    public var amount = 15.0

    private static func size(for rate: Double) -> Int { 1 << max(8, Int(log2(rate * 0.046).rounded())) }
    /// Its square adds up to 2 with four windows in a length.
    private static func window(_ size: Int) -> [Float] { (0..<size).map { Float(sin(.pi * (Double($0) + 0.5) / Double(size))) } }

    // MARK: Learning

    /// All channels count alike.
    public init(_ channels: [[Float]], rate: Double, progress: (Double) throws -> Void = { _ in }) throws {
        let size = Self.size(for: rate), half = size / 2 + 1, count = channels.first?.count ?? 0, fft = FFT(size), window = Self.window(size)
        // Pieces of four windows, a fifth of a second.
        let long = 2 * size + size / 2, pieces = count / long
        var powers: [[Float]] = []
        for piece in 0..<pieces {
            if piece % 32 == 0 { try progress(Double(piece) / Double(pieces)) }
            var sum = [Float](repeating: 0, count: half)
            for part in 0..<4 {
                for pair in stride(from: 0, to: channels.count, by: 2) {
                    var re = Self.piece(channels[pair], piece * long + part * size / 2, window)
                    var im = pair + 1 < channels.count ? Self.piece(channels[pair + 1], piece * long + part * size / 2, window) : [Float](repeating: 0, count: size)
                    fft.transform(&re, &im)
                    // The sum of both channels.
                    for bin in 0..<half {
                        let other = (size - bin) % size
                        sum[bin] += (re[bin] * re[bin] + im[bin] * im[bin] + re[other] * re[other] + im[other] * im[other]) / 2
                    }
                }
            }
            let scale = 1 / Float(4 * channels.count)
            // What was cut out or never recorded is no noise.
            if sum.reduce(0, +) * scale > Float(size) * 1e-9 { powers.append(sum.map { $0 * scale }) }
        }
        self.size = size
        guard powers.count >= 5 else {
            (profile, level) = ([Float](repeating: 0, count: half), nil)
            return
        }
        // The moments that are quietest as a whole, such as before the singer
        // begins; and at each frequency the quietest ones, for music without a
        // pause. The lower of both is the noise.
        let some = max(2, powers.count / 12)
        let quiet = powers.sorted { $0.reduce(0, +) < $1.reduce(0, +) }.prefix(some)
        profile = (0..<half).map { bin in
            let whole = quiet.reduce(0) { $0 + $1[bin] } / Float(some)
            let least = powers.map { $0[bin] }.sorted().prefix(some).reduce(0, +) / Float(some)
            return min(whole, least * 3)
        }
        let power = profile.reduce(0) { $0 + Double($1) } * 2 / Double(size) / Double(size) * 2
        level = power > 1e-10 ? 10 * log10(power) : nil
    }

    private static func piece(_ x: [Float], _ start: Int, _ window: [Float]) -> [Float] {
        window.indices.map { start + $0 >= 0 && start + $0 < x.count ? x[start + $0] * window[$0] : 0 }
    }

    // MARK: Taking away

    /// The channels are as long as each other and keep their balance.
    func reduced(_ channels: [[Float]], progress: (Double) throws -> Void = { _ in }) throws -> [[Float]] {
        guard let count = channels.first?.count, count > 0, level != nil, amount > 0 else { return channels }
        let hop = size / 4, half = size / 2 + 1, fft = FFT(size), window = Self.window(size), least = Float(pow(10, -amount / 20))
        var output = channels.map { _ in [Float](repeating: 0, count: count) }
        // What the last moment had, compared with the noise.
        var known = [Float](repeating: 0, count: half), gains = [Float](repeating: 1, count: half)
        for (number, start) in stride(from: hop - size, to: count, by: hop).enumerated() {
            if number % 256 == 0 { try progress(Double(max(0, start)) / Double(count)) }
            var spectra: [(re: [Float], im: [Float])] = [], powers = [Float](repeating: 0, count: half)
            for pair in stride(from: 0, to: channels.count, by: 2) {
                var re = Self.piece(channels[pair], start, window)
                var im = pair + 1 < channels.count ? Self.piece(channels[pair + 1], start, window) : [Float](repeating: 0, count: size)
                fft.transform(&re, &im)
                for bin in 0..<half {
                    let other = (size - bin) % size
                    powers[bin] += (re[bin] * re[bin] + im[bin] * im[bin] + re[other] * re[other] + im[other] * im[other]) / Float(2 * channels.count)
                }
                spectra.append((re, im))
            }
            for bin in 0..<half {
                // Somewhat more than was heard: what gets through now and then
                // is more annoying than noise that stays.
                let noise = 1.5 * profile[bin]
                guard noise > 0 else { gains[bin] = 1; continue }
                let here = min(powers[bin] / noise, 1e6)
                // How much of it is likely to be sound: first with what was
                // there before, then with what that lets through.
                let first = 0.97 * known[bin] + 0.03 * max(0, here - 1), some = first / (1 + first)
                let sound = some * some * here, gain = Self.gain(sound, here)
                known[bin] = gain * gain * here
                gains[bin] = max(least, min(1, gain))
            }
            for pair in spectra.indices {
                var (re, im) = spectra[pair]
                for bin in 0..<size {
                    let gain = gains[min(bin, size - bin)]
                    re[bin] *= gain
                    im[bin] *= gain
                }
                fft.transform(&im, &re)
                for index in max(0, -start)..<min(size, count - start) {
                    let share = window[index] / Float(2 * size)
                    output[2 * pair][start + index] += re[index] * share
                    if 2 * pair + 1 < channels.count { output[2 * pair + 1][start + index] += im[index] * share }
                }
            }
        }
        return output
    }

    /// Of the amplitude, for a sound that is `sound` times as strong as the
    /// noise where both together are `here` times as strong.
    static func gain(_ sound: Float, _ here: Float) -> Float {
        let share = sound / (1 + sound), v = max(share * here, 1e-6)
        // The exponential integral, after Abramowitz and Stegun 5.1.53 and 56.
        let integral: Float
        if v < 1 {
            integral = -log(v) - 0.57721566 + v * (0.99999193 + v * (-0.24991055 + v * (0.05519968 + v * (-0.00976004 + v * 0.00107857))))
        } else {
            integral = exp(-v) / v * (v * v + 2.334733 * v + 0.250621) / (v * v + 3.330657 * v + 1.681534)
        }
        return share * exp(integral / 2)
    }
}
