// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class AboutTests: XCTestCase {
    /// The folder of the repository.
    private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private func text(_ path: String) -> String? { try? String(contentsOf: root.appending(path: path), encoding: .utf8) }

    private let notes = """
    You have a melody?

    - **Sing** it.
    - Listen.

    One limit.

    **From an earlier version:** Update.

    **Install:**

    ```bash
    brew install
    ```

    ---

    **Türkçe:** Bir ezginiz mi var? **Söyleyin.** Sonra dinleyin. **Ekle** deyin, **hep** kalır.
    """

    func testNotes() {
        XCTAssertEqual(ReleaseHistory.blocks(notes, inTurkish: false),
                       [.text("You have a melody?"), .item(mark: "•", "**Sing** it."), .item(mark: "•", "Listen."), .text("One limit.")])
        XCTAssertEqual(ReleaseHistory.blocks(notes, inTurkish: true),
                       [.text("Bir ezginiz mi var?"), .text("**Söyleyin.** Sonra dinleyin."), .text("**Ekle** deyin, **hep** kalır.")])
    }

    func testOrderAndTitles() {
        let table = "| Version | Contents | Status |\n| --- | --- | --- |\n| 0.9 | Nine | Released |\n| 0.10 | Ten | Released |\n| 0.10.1 | More | Released |"
        let history = ReleaseHistory(notes: ["0.9.0": notes, "0.10.1": notes, "0.10.0": notes, "0.10.2": notes, "README": notes], readme: table, inTurkish: false)
        XCTAssertEqual(history.entries.map(\.id), ["0.10.2", "0.10.1", "0.10.0", "0.9.0"])
        XCTAssertEqual(history.entries.map(\.title), [nil, "More", "Ten", "Nine"])
    }

    /// All notes of this repository, in both languages.
    func testRealNotes() throws {
        let folder = root.appending(path: "docs/releases")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "md" }
        try XCTSkipIf(files.isEmpty)
        var notes: [String: String] = [:]
        for file in files { notes[file.deletingPathExtension().lastPathComponent] = try String(contentsOf: file, encoding: .utf8) }
        for (readme, inTurkish) in [("README.md", false), ("README.tr.md", true)] {
            let history = ReleaseHistory(notes: notes, readme: try XCTUnwrap(text(readme)), inTurkish: inTurkish)
            XCTAssertEqual(history.entries.count, files.count)
            XCTAssertNotNil(history.entries.first?.title)
            for entry in history.entries {
                XCTAssertFalse(entry.blocks.isEmpty, entry.id)
                for block in entry.blocks {
                    guard case .text(let words) = block else { continue }
                    XCTAssertFalse(words.contains("brew tap") || words.hasPrefix("---"), entry.id)
                    XCTAssertEqual(words.contains("Türkçe:"), false, entry.id)
                }
            }
        }
    }

    func testCredits() throws {
        let credits = Credits(markdown: """
        # Third-party software

        ## Code

        | Project | License | Used for |
        | --- | --- | --- |
        | [A](https://a.org), © B | [MIT](LICENSES/a.txt) | Notes |

        It brings along:

        | Project | License |
        | --- | --- |
        | zlib | Zlib |

        ## Nothing

        Words.

        ## Models

        | Model | Author | Source | License of the weights |
        | --- | --- | --- | --- |
        | M | N | [s](https://s.org) | Not clear |
        """)
        XCTAssertEqual(credits.sections.map(\.title), ["Code", "Models"])
        XCTAssertEqual(credits.sections[0].entries, [.init(name: "[A](https://a.org), © B", license: "[MIT](LICENSES/a.txt)", detail: "Notes"),
                                                     .init(name: "zlib", license: "Zlib", detail: "")])
        XCTAssertEqual(credits.sections[1].entries, [.init(name: "M", license: "Not clear", detail: "N")])
        // Every project of the real one has a license.
        let real = Credits(markdown: try XCTUnwrap(text("THIRD_PARTY.md")))
        XCTAssertGreaterThan(real.sections.flatMap(\.entries).count, 40)
        for entry in real.sections.flatMap(\.entries) { XCTAssertFalse(entry.name.isEmpty || entry.license.isEmpty, entry.name) }
    }

    func testLicenses() {
        let line = String(repeating: "═", count: 72)
        let texts = LicenseTexts(own: "AGPL", others: "\(line)\nJUCE\n\(line)\n\nOne\n====\ntwo\n\n\n\(line)\nzlib\n\(line)\n\nThree\n")
        XCTAssertEqual(texts.entries.map(\.name), ["Gümüşay", "JUCE", "zlib"])
        XCTAssertEqual(texts.entries.map(\.text), ["AGPL", "One\n====\ntwo", "Three"])
        XCTAssertEqual(LicenseTexts(own: "AGPL", others: "").entries.count, 1)
    }
}
