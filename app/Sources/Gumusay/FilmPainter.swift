// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import AVFoundation
import CoreImage
import CoreText
import GumusayCore

/// How an exported film looks.
struct FilmLook: Equatable, Sendable {
    enum Shape: String, CaseIterable, Identifiable, Sendable {
        case same, square, tall
        var id: String { rawValue }
    }

    enum Subtitles: String, CaseIterable, Identifiable, Sendable {
        case none, plain, lit
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: L("Yok")
            case .plain: L("Düz")
            case .lit: L("Söylenen söz parlasın")
            }
        }
    }

    var shape = Shape.same
    /// Which part of a wide film is seen in a narrow one: from 0 for the left
    /// to 1 for the right.
    var place = 0.5
    var subtitles = Subtitles.none
    /// Of the letters: 1 is normal.
    var size = 1.0

    /// Nothing is drawn, only the sound is another one.
    var isPlain: Bool { shape == .same && subtitles == .none }

    /// Even numbers, which the compression wants.
    func picture(of film: CGSize) -> CGSize {
        switch shape {
        case .same: CGSize(width: max(2, (film.width / 2).rounded() * 2), height: max(2, (film.height / 2).rounded() * 2))
        case .square: CGSize(width: 1080, height: 1080)
        case .tall: CGSize(width: 1080, height: 1920)
        }
    }
}

/// Draws the subtitles over the pictures of a film and cuts these to another
/// shape.
final class FilmPainter: @unchecked Sendable {
    let size: CGSize
    private let look: FilmLook
    private let captions: Captions
    private let lock = NSLock()
    private var drawn: [String: CIImage] = [:]

    init(_ look: FilmLook, captions project: Project, film: CGSize) {
        self.look = look
        size = look.picture(of: film)
        // Two rows of large letters.
        let row = size.width * 0.86 / (Self.height(look, size) * 0.54)
        captions = look.subtitles == .none ? Captions(Project(), letters: 1) : Captions(project, letters: max(8, Int(row * 1.8)))
    }

    /// Of the letters.
    private static func height(_ look: FilmLook, _ size: CGSize) -> Double { look.size * (size.width > size.height ? 0.058 : 0.066) * min(size.width, size.height) }

    /// `film`: turned the right way up.
    func paint(_ film: CIImage, at time: Double) -> CIImage {
        let area = CGRect(origin: .zero, size: size), old = film.extent
        guard !old.isEmpty, !old.isInfinite else { return CIImage(color: .black).cropped(to: area) }
        let scale = max(size.width / old.width, size.height / old.height)
        // What does not fit goes at the sides, and above and below alike.
        let x = (old.width * scale - size.width) * min(1, max(0, look.place)), y = (old.height * scale - size.height) / 2
        let picture = film.transformed(by: .init(translationX: -old.minX, y: -old.minY)).transformed(by: .init(scaleX: scale, y: scale))
            .transformed(by: .init(translationX: -x, y: -y)).cropped(to: area)
        guard let shown = captions.shown(at: time), let text = text(shown.caption, look.subtitles == .lit ? shown.word : nil) else { return picture }
        return text.composited(over: picture).cropped(to: area)
    }

    /// One picture serves as long as the words are the same.
    private func text(_ index: Int, _ word: Int?) -> CIImage? {
        let name = "\(index)/\(word ?? -1)"
        if let known = lock.withLock({ drawn[name] }) { return known }
        guard let new = draw(captions.all[index].words, lit: word) else { return nil }
        lock.withLock {
            if drawn.count > 60 { drawn = [:] }
            drawn[name] = new
        }
        return new
    }

    private func draw(_ words: [String], lit: Int?) -> CIImage? {
        let width = Int(size.width), most = size.width * 0.86, height = Self.height(look, size)
        guard let context = CGContext(data: nil, width: width, height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let white = CGColor(gray: 1, alpha: 1), accent = CGColor(srgbRed: 1, green: 0.84, blue: 0.2, alpha: 1)
        func line(_ text: String, _ size: Double, _ color: CGColor, edge: Bool = false) -> CTLine {
            var look: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): NSFont.systemFont(ofSize: size, weight: .heavy) as CTFont,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]
            if edge { // black around the letters, to read them on a bright picture
                look[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = 14
                look[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = CGColor(gray: 0, alpha: 1)
            }
            return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: look))
        }
        func wide(_ line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }
        var size = height, rows: [[(word: Int, x: Double)]] = [], widths: [Double] = []
        while true {
            let space = wide(line(" ", size, white))
            (rows, widths) = ([[]], [])
            var x = 0.0
            for (index, word) in words.enumerated() {
                let own = wide(line(word, size, white))
                if x > 0, x + space + own > most {
                    widths.append(x)
                    rows.append([])
                    x = 0
                }
                if x > 0 { x += space }
                rows[rows.count - 1].append((index, x))
                x += own
            }
            widths.append(x)
            // One word alone can be too wide.
            if (widths.max() ?? 0) <= most || size < height * 0.3 { break }
            size *= 0.9
        }
        let step = 1.25 * size, bottom = self.size.height * (self.size.height > self.size.width ? 0.2 : 0.075)
        for edge in [true, false] {
            for (number, row) in rows.enumerated() {
                let y = bottom + Double(rows.count - 1 - number) * step + 0.25 * size, left = (self.size.width - widths[number]) / 2
                for (index, x) in row {
                    context.textPosition = CGPoint(x: left + x, y: y)
                    CTLineDraw(line(words[index], size, index == lit ? accent : white, edge: edge), context)
                }
            }
        }
        return context.makeImage().map { CIImage(cgImage: $0) }
    }

    /// For a player and an export. The pictures come the right way up.
    func composition(for film: AVAsset) async throws -> AVVideoComposition {
        let plan = try await AVMutableVideoComposition.videoComposition(with: film) { [self] request in
            request.finish(with: paint(request.sourceImage, at: request.compositionTime.seconds), context: nil)
        }
        plan.renderSize = size
        return plan
    }
}
