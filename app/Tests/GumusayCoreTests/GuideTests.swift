// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class GuideTests: XCTestCase {
    private let text = """
    # Name
    Not this.

    ## Recording

    Press **R**. Then **Track > Freeze Track** (⇧⌘F) and again **Track > Freeze Track**.

    ![A picture](docs/a.png)

    ### Şarkı sözleri

    - Click [here](docs/b.md).
    1. **File > Export… > As it is**

    ```bash
    brew **a > b**
    ```

    ## Installing

    Not this either.
    """

    func testTopics() {
        let guide = Guide(markdown: text, chapters: 0..<1)
        XCTAssertEqual(guide.topics.map(\.title), ["Recording", "Şarkı sözleri"])
        XCTAssertEqual(guide.topics.map(\.chapter), ["Recording", "Recording"])
        XCTAssertEqual(guide.topics[0].blocks.count, 1)
        XCTAssertEqual(guide.topics[1].blocks, [.item(mark: "•", "Click [here](docs/b.md)."), .item(mark: "1.", "**File > Export… > As it is**"), .code("brew **a > b**")])
        XCTAssertEqual(guide.topics.map(\.names), [[["R"], ["Track", "Freeze Track"]], [["File", "Export…", "As it is"]]])
        XCTAssertEqual(guide.topics.map(\.anchor), ["recording", "şarkı-sözleri"])
        XCTAssertEqual(Guide(markdown: "", chapters: 0..<9).topics, [])
    }

    func testSearch() {
        let guide = Guide(markdown: text, chapters: 0..<2)
        func found(_ words: String) -> [String] { guide.search(words).map(\.title) }
        XCTAssertEqual(found("").count, 3)
        XCTAssertEqual(found("sarki soz"), ["Şarkı sözleri"])
        XCTAssertEqual(found("FREEZE"), ["Recording"])
        XCTAssertEqual(found("recording"), ["Recording", "Şarkı sözleri"], "its own title counts more than that of the chapter")
        XCTAssertEqual(found("freeze sozleri"), [])
        // As somebody says it.
        XCTAssertEqual(guide.search(about: "freezing"), "freez")
        XCTAssertEqual(guide.search(about: "how do I freeze"), "freeze")
        XCTAssertEqual(guide.search(about: "xyz"), "")
    }

    /// What the app shows is there in both languages.
    func testTheRealOne() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let texts = ["README.md", "README.tr.md"].compactMap { try? String(contentsOf: root.appendingPathComponent($0), encoding: .utf8) }
        try XCTSkipIf(texts.count < 2, "the sources are not here")
        let guides = texts.map { Guide(readme: $0) }
        XCTAssertGreaterThan(guides[0].topics.count, 30)
        XCTAssertEqual(guides[0].topics.count, guides[1].topics.count, "a topic is missing in one language")
        for (english, turkish) in zip(guides[0].topics, guides[1].topics) {
            func commands(_ topic: Guide.Topic) -> Int { topic.names.count { $0.count > 1 } }
            XCTAssertEqual(commands(english), commands(turkish), "\(english.title), \(turkish.title)")
        }
        XCTAssertFalse(guides[0].topics.contains { $0.title == "Installing" || $0.title == "Status" })
    }
}
