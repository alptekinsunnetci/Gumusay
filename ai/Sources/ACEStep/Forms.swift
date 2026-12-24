// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

/// What a language model may write: a JSON array, and in it only the given
/// forms. In a form, `<number>` is a number, `<text>` a text, `<=a|b>` one of
/// these words, and `<+a|b>` a list of them. It works on bytes, because a
/// letter can be spread over two tokens.
public struct Forms: Sendable {
    /// All the places in the forms where the text so far can have led.
    public typealias State = Set<Int>

    private struct Node {
        var steps: [(bytes: ClosedRange<UInt8>, to: Int)] = []
        /// Where it also is without another byte.
        var also: [Int] = []
    }

    private var nodes: [Node] = []
    private var end = 0
    public private(set) var start: State = []

    public init(_ forms: [String]) {
        let begin = node(), form = node(), done = node()
        end = node()
        step(begin, "[", form)
        for text in forms {
            var place = form, rest = text[...]
            while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
                place = write(String(rest[..<open]), from: place)
                place = fill(String(rest[rest.index(after: open)..<close]), from: place)
                rest = rest[rest.index(after: close)...]
            }
            nodes[write(String(rest), from: place)].also.append(done)
        }
        step(done, ",", form)
        step(done, "]", end)
        start = closed([begin])
    }

    public func isComplete(_ state: State) -> Bool { state.contains(end) }

    /// nil if the bytes cannot come there.
    public func after(_ bytes: [UInt8], from state: State) -> State? {
        var state = state
        for byte in bytes {
            state = closed(state.flatMap { nodes[$0].steps.filter { $0.bytes.contains(byte) }.map(\.to) })
            if state.isEmpty { return nil }
        }
        return state
    }

    private func closed(_ places: [Int]) -> State {
        var state: State = [], left = places
        while let place = left.popLast() {
            if state.insert(place).inserted { left += nodes[place].also }
        }
        return state
    }

    // MARK: Building

    private mutating func node() -> Int {
        nodes.append(Node())
        return nodes.count - 1
    }

    private mutating func step(_ from: Int, _ letter: Unicode.Scalar, _ to: Int) { nodes[from].steps.append((UInt8(ascii: letter)...UInt8(ascii: letter), to)) }

    private mutating func write(_ text: String, from: Int) -> Int {
        var place = from
        for byte in text.utf8 {
            let next = node()
            nodes[place].steps.append((byte...byte, next))
            place = next
        }
        return place
    }

    /// Up to so many of these bytes, and at least one if that is wanted.
    private mutating func some(_ most: Int, _ bytes: [ClosedRange<UInt8>], from: Int, needsOne: Bool = true) -> Int {
        let out = node()
        var place = from
        if !needsOne { nodes[place].also.append(out) }
        for _ in 0..<most {
            let next = node()
            for range in bytes { nodes[place].steps.append((range, next)) }
            nodes[next].also.append(out)
            place = next
        }
        return out
    }

    private mutating func fill(_ kind: String, from: Int) -> Int {
        let digits = [UInt8(ascii: "0")...UInt8(ascii: "9")]
        switch kind {
        case "number":
            let positive = write("-", from: from)
            nodes[from].also.append(positive)
            let whole = some(5, digits, from: positive)
            let out = some(2, digits, from: write(".", from: whole))
            nodes[whole].also.append(out)
            return out
        case "text":
            // No quotes, no backslash and nothing that cannot be seen.
            return write("\"", from: some(200, [0x20...0x21, 0x23...0x5B, 0x5D...0x7E, 0x80...0xFF], from: write("\"", from: from), needsOne: false))
        default:
            let words = String(kind.dropFirst())
            if kind.first == "+" {
                let first = write("[", from: from), last = write("\"", from: fill("=" + words, from: write("\"", from: first)))
                step(last, ",", first)
                return write("]", from: last)
            }
            let out = node()
            for word in words.split(separator: "|") { nodes[write(String(word), from: from)].also.append(out) }
            return out
        }
    }
}
