// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import AppKit
import CoreImage
import CoreText
import GumusayCore

/// How a video with lyrics looks.
struct LyricLook: Equatable, Sendable {
    enum Theme: String, CaseIterable, Identifiable, Sendable {
        case night, sunset, sea, black
        var id: String { rawValue }
        var title: String {
            switch self {
            case .night: L("Gece")
            case .sunset: L("Gün batımı")
            case .sea: L("Deniz")
            case .black: L("Siyah")
            }
        }
        /// From the upper left to the lower right.
        fileprivate var colors: [CGColor] {
            func color(_ red: Double, _ green: Double, _ blue: Double) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
            switch self {
            case .night: return [color(0.05, 0.07, 0.2), color(0.2, 0.12, 0.38), color(0.05, 0.06, 0.16)]
            case .sunset: return [color(0.24, 0.07, 0.28), color(0.68, 0.22, 0.26), color(0.3, 0.09, 0.2)]
            case .sea: return [color(0.02, 0.15, 0.22), color(0.04, 0.38, 0.42), color(0.02, 0.12, 0.24)]
            case .black: return [color(0, 0, 0), color(0.03, 0.03, 0.03), color(0, 0, 0)]
            }
        }
        /// Of what has been sung.
        fileprivate var accent: CGColor {
            switch self {
            case .night, .black: CGColor(srgbRed: 1, green: 0.8, blue: 0.3, alpha: 1)
            case .sunset: CGColor(srgbRed: 1, green: 0.86, blue: 0.42, alpha: 1)
            case .sea: CGColor(srgbRed: 0.5, green: 1, blue: 0.82, alpha: 1)
            }
        }
    }

    var theme = Theme.night
    /// Behind the words instead of the colours, darker and out of focus.
    var picture: URL?
    var title = "", artist = ""
}

/// Draws the pictures of a video with lyrics. Pages are laid out once.
final class LyricPicture: @unchecked Sendable {
    let video: LyricVideo
    let width, height: Int
    private let look: LyricLook
    private let background: CGImage?

    /// A word where it is drawn, from the lower left corner.
    private struct Placed {
        let line: CTLine, lit: CTLine
        let x, y, width: Double
        let row, word: Int
    }
    private struct Laid {
        var words: [Placed] = []
        var top = 0.0, size = 0.0
    }
    private let pages: [Laid]
    private var unit: Double { Double(min(width, height)) }

    init(_ video: LyricVideo, shape: LyricVideo.Shape, look: LyricLook) {
        (self.video, self.look) = (video, look)
        (width, height) = shape.size
        let unit = Double(min(width, height)), area = CGSize(width: width, height: height)
        pages = video.pages.map { Self.lay($0, area: area, size: shape == .wide ? 0.085 * unit : 0.078 * unit, accent: look.theme.accent) }
        background = Self.background(look, width: width, height: height)
    }

    private static func context(width: Int, height: Int, data: UnsafeMutableRawPointer? = nil, bytesPerRow: Int = 0) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private static func background(_ look: LyricLook, width: Int, height: Int) -> CGImage? {
        guard let context = context(width: width, height: height) else { return nil }
        let area = CGRect(x: 0, y: 0, width: width, height: height), space = CGColorSpace(name: CGColorSpace.sRGB)!
        if let url = look.picture, let source = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]), !source.extent.isEmpty, !source.extent.isInfinite {
            let scale = max(area.width / source.extent.width, area.height / source.extent.height)
            let fitted = source.transformed(by: .init(scaleX: scale, y: scale))
            let moved = fitted.transformed(by: .init(translationX: area.midX - fitted.extent.midX, y: area.midY - fitted.extent.midY))
            let soft = moved.clampedToExtent().applyingGaussianBlur(sigma: Double(min(width, height)) / 120).cropped(to: area)
            if let image = CIContext().createCGImage(soft, from: area) {
                context.draw(image, in: area)
                context.setFillColor(CGColor(gray: 0, alpha: 0.5))
                context.fill(area)
                return context.makeImage()
            }
        }
        if let gradient = CGGradient(colorsSpace: space, colors: look.theme.colors as CFArray, locations: [0, 0.55, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: area.height), end: CGPoint(x: area.width, y: 0), options: [])
        }
        return context.makeImage()
    }

    private static func font(_ size: Double, _ weight: NSFont.Weight = .bold) -> CTFont { NSFont.systemFont(ofSize: size, weight: weight) as CTFont }

    private static func line(_ text: String, _ font: CTFont, _ color: CGColor) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]))
    }

    private static func width(_ line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }

    /// The words of a page in rows that fit, in the middle of the picture.
    private static func lay(_ page: LyricVideo.Page, area: CGSize, size wanted: Double, accent: CGColor) -> Laid {
        let white = CGColor(gray: 1, alpha: 1), most = area.width * 0.86
        var size = wanted
        while true {
            let font = font(size), space = width(line(" ", font, white)) + 0.02 * size
            var rows: [[(line: CTLine, text: String, x: Double, width: Double, row: Int, word: Int)]] = [], widths: [Double] = []
            for (row, words) in page.lines.enumerated() {
                var x = 0.0
                rows.append([])
                for (index, word) in words.enumerated() {
                    let drawn = line(word.text, font, white), wide = width(drawn)
                    if x > 0, x + space + wide > most {
                        widths.append(x)
                        rows.append([])
                        x = 0
                    }
                    if x > 0 { x += space }
                    rows[rows.count - 1].append((drawn, word.text, x, wide, row, index))
                    x += wide
                }
                widths.append(x)
            }
            let step = 1.42 * size, high = Double(rows.count) * step
            // A single word can be wider than the picture.
            if size > 0.3 * wanted, high > area.height * 0.72 || (widths.max() ?? 0) > most {
                size *= 0.92
                continue
            }
            var laid = Laid()
            (laid.size, laid.top) = (size, area.height / 2 + high / 2)
            for (index, row) in rows.enumerated() {
                let y = laid.top - Double(index + 1) * step + 0.38 * size, left = (area.width - widths[index]) / 2
                laid.words += row.map { Placed(line: $0.line, lit: line($0.text, font, accent), x: left + $0.x, y: y, width: $0.width, row: $0.row, word: $0.word) }
            }
            return laid
        }
    }

    func draw(_ scene: LyricVideo.Scene, in context: CGContext) {
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        if let background { context.draw(background, in: area) }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -0.004 * unit), blur: 0.018 * unit, color: CGColor(gray: 0, alpha: 0.65))
        if scene.titleAlpha > 0 { drawTitle(scene.titleAlpha, in: context) }
        if let page = scene.page, pages.indices.contains(page) {
            context.setAlpha(scene.alpha)
            let laid = pages[page]
            for word in laid.words {
                context.textPosition = CGPoint(x: word.x, y: word.y)
                CTLineDraw(word.line, context)
            }
            context.setShadow(offset: .zero, blur: 0)
            for word in laid.words {
                let sung = scene.sung[word.row][word.word]
                guard sung > 0 else { continue }
                context.saveGState()
                // Some letters reach beyond their width at both ends.
                let from = word.x - 0.1 * laid.size, to = sung >= 1 ? word.x + word.width + 0.1 * laid.size : word.x + sung * word.width
                context.clip(to: CGRect(x: from, y: word.y - 0.4 * laid.size, width: to - from, height: 1.6 * laid.size))
                context.textPosition = CGPoint(x: word.x, y: word.y)
                CTLineDraw(word.lit, context)
                context.restoreGState()
            }
            if scene.dots > 0 {
                let radius = 0.013 * unit, gap = 0.05 * unit
                context.setFillColor(look.theme.accent)
                for dot in 0..<scene.dots {
                    context.fillEllipse(in: CGRect(x: area.midX + (Double(dot) - 1) * gap - radius, y: min(laid.top + 0.05 * unit, area.height - 0.06 * unit), width: 2 * radius, height: 2 * radius))
                }
            }
        }
        context.restoreGState()
        drawChords(scene, in: context)
    }

    private func drawTitle(_ alpha: Double, in context: CGContext) {
        context.setAlpha(alpha)
        func put(_ text: String, _ wanted: Double, _ weight: NSFont.Weight, _ y: Double, _ gray: Double) {
            guard !text.isEmpty else { return }
            var line = Self.line(text, Self.font(wanted, weight), CGColor(gray: gray, alpha: 1))
            let wide = Self.width(line), most = 0.88 * Double(width)
            if wide > most { line = Self.line(text, Self.font(wanted * most / wide, weight), CGColor(gray: gray, alpha: 1)) }
            context.textPosition = CGPoint(x: (Double(width) - Self.width(line)) / 2, y: y)
            CTLineDraw(line, context)
        }
        put(look.title, 0.12 * unit, .heavy, Double(height) / 2, 1)
        put(look.artist, 0.055 * unit, .medium, Double(height) / 2 - 0.1 * unit, 0.8)
        context.setAlpha(1)
    }

    /// The chord that sounds, and the one that comes.
    private func drawChords(_ scene: LyricVideo.Scene, in context: CGContext) {
        let y = 0.065 * unit, middle = Double(width) / 2
        if let chord = scene.chord {
            let line = Self.line(chord, Self.font(0.068 * unit, .bold), look.theme.accent)
            context.textPosition = CGPoint(x: middle - Self.width(line) / 2, y: y)
            CTLineDraw(line, context)
        }
        if let next = scene.next {
            let line = Self.line(next, Self.font(0.045 * unit, .semibold), CGColor(gray: 1, alpha: 0.55))
            context.textPosition = CGPoint(x: middle + 0.13 * unit, y: y)
            CTLineDraw(line, context)
        }
    }

    func image(at time: Double) -> CGImage? {
        guard let context = Self.context(width: width, height: height) else { return nil }
        draw(video.scene(at: time), in: context)
        return context.makeImage()
    }

    func draw(_ scene: LyricVideo.Scene, in buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = Self.context(width: width, height: height, data: CVPixelBufferGetBaseAddress(buffer), bytesPerRow: CVPixelBufferGetBytesPerRow(buffer)) else { return }
        draw(scene, in: context)
    }
}
