// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import XCTest
@testable import GumusayCore

final class CaptionsTests: XCTestCase {
    private func talk(_ lines: [(String, Double)]) -> Project {
        var talk = Project()
        talk.setLyrics(HeardLyrics(language: "tr", lines: lines.map { text, start in
            text.split(separator: " ").enumerated().map { .init(text: " " + $1, start: start + Double($0) / 2, end: start + Double($0) / 2 + 0.4) }
        }), in: 0..<100)
        return talk
    }

    func testAFewWordsAtATime() {
        let talk = talk([("Merhaba, bugün size yeni bir şey anlatacağım", 1), ("evet", 10)])
        XCTAssertEqual(Captions(talk, letters: 80).all.map(\.text), ["Merhaba, bugün size yeni bir şey anlatacağım", "evet"])
        let short = Captions(talk, letters: 18)
        XCTAssertEqual(short.all.map(\.text), ["Merhaba,", "bugün size", "yeni bir şey", "anlatacağım", "evet"].filter { !$0.isEmpty })
        XCTAssertEqual(short.all.flatMap(\.words), talk.lyrics.flatMap { $0.words.map(\.text) }, "no word is lost")
        for (one, next) in zip(short.all, short.all.dropFirst()) { XCTAssertLessThanOrEqual(one.to, next.from) }
        XCTAssertEqual(Captions(Project(), letters: 20).all, [])
        // A word longer than there is room for.
        XCTAssertEqual(Captions(self.talk([("Muvaffakiyetsizleştiricileştiriveremeyebileceklerimizden misiniz", 0)]), letters: 10).all.count, 2)
    }

    func testWhenTheyAreThere() throws {
        let captions = Captions(talk([("bir iki", 1), ("üç", 2.2), ("dört", 9)]), letters: 40)
        XCTAssertNil(captions.shown(at: 0.9))
        XCTAssertEqual(captions.shown(at: 1).map { [$0.caption, $0.word] }, [0, 0])
        XCTAssertEqual(captions.shown(at: 1.6).map { [$0.caption, $0.word] }, [0, 1])
        XCTAssertEqual(captions.shown(at: 2.2).map { [$0.caption, $0.word] }, [1, 0], "the next one takes its place at once")
        XCTAssertEqual(captions.all[1].to, 3.4, accuracy: 1e-9)
        XCTAssertNil(captions.shown(at: 5))
    }
}
