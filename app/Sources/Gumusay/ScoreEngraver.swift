// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Foundation
import PDFKit
import WebKit

/// Draws sheet music with Verovio, which runs in a web view that nobody sees
/// and that has no way to the network.
@MainActor
final class ScoreEngraver: NSObject, WKNavigationDelegate {
    static let shared = ScoreEngraver()

    struct Failed: Error { let text: String }

    private var web: WKWebView?
    private var waiting: [CheckedContinuation<Void, any Error>] = []
    private var isLoaded = false
    /// Only one at a time can be drawn.
    private var last: Task<Data, any Error>?

    /// The pages as a PDF file. `paper` is in points, and at a `scale` of 1 the
    /// staves are seven millimetres high.
    func pdf(of music: String, paper: CGSize, scale: Double) async throws -> Data {
        let before = last
        before?.cancel()
        let task = Task { @MainActor in
            _ = try? await before?.value
            try Task.checkCancellation()
            return try await self.draw(music, paper: paper, scale: scale)
        }
        last = task
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func draw(_ music: String, paper: CGSize, scale: Double) async throws -> Data {
        let web = try await page()
        web.setFrameSize(paper)
        // It counts in tenths of a millimetre.
        let unit = 254 / 72 / scale, margin = Int(150 / scale)
        let options: [String: Any] = [
            "pageWidth": Int(paper.width * unit), "pageHeight": Int(paper.height * unit), "scale": 100, "svgViewBox": true, "breaks": "auto", "header": "auto", "footer": "none",
            "pageMarginLeft": margin, "pageMarginRight": margin, "pageMarginTop": margin, "pageMarginBottom": margin, "adjustPageHeight": false,
            "lyricTopMinMargin": 3, "condense": "none",
        ]
        let count = try await web.callAsyncJavaScript("return await load(music, options)", arguments: ["music": music, "options": options], contentWorld: .page) as? Int ?? 0
        guard count > 0 else { throw Failed(text: "no pages") }
        let all = PDFDocument(), area = WKPDFConfiguration()
        area.rect = CGRect(origin: .zero, size: paper)
        for number in 1...count {
            try Task.checkCancellation()
            _ = try await web.callAsyncJavaScript("return await show(page)", arguments: ["page": number], contentWorld: .page)
            guard let page = PDFDocument(data: try await web.pdf(configuration: area))?.page(at: 0) else { throw Failed(text: "page \(number)") }
            all.insert(page, at: all.pageCount)
        }
        all.documentAttributes = [PDFDocumentAttribute.creatorAttribute: "Gümüşay"]
        guard let data = all.dataRepresentation() else { throw Failed(text: "no file") }
        return data
    }

    private func page() async throws -> WKWebView {
        if let web, isLoaded { return web }
        guard let file = Bundle.main.url(forResource: "Score", withExtension: "html", subdirectory: "Score") else { throw Failed(text: "Score.html") }
        let settings = WKWebViewConfiguration()
        settings.websiteDataStore = .nonPersistent()
        let new = WKWebView(frame: CGRect(x: 0, y: 0, width: 595, height: 842), configuration: settings)
        new.navigationDelegate = self
        web = new
        try await withCheckedThrowingContinuation { waiting.append($0); new.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent()) }
        isLoaded = true
        return new
    }

    private func finish(_ error: (any Error)?) {
        let all = waiting
        waiting = []
        for one in all { if let error { one.resume(throwing: error) } else { one.resume() } }
        if error != nil { (web, isLoaded) = (nil, false) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { finish(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { finish(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(Failed(text: "stopped")) }
}
