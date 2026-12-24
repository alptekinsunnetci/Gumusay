// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only
//
// Moves the mouse and types, for scripts/test-ui.sh. Positions are in points
// from the top left of the screen.
//
//   ui-events click <x> <y> | doubleclick <x> <y> | drag <x> <y> <dx> <dy>
//   ui-events key <code> [command|shift|option|control]... | type <text>

import CoreGraphics
import Foundation

let arguments = CommandLine.arguments.dropFirst()
let numbers = arguments.compactMap(Double.init)

func rest(_ seconds: Double = 0.05) { Thread.sleep(forTimeInterval: seconds) }

func mouse(_ type: CGEventType, _ x: Double, _ y: Double, clicks: Int64 = 1) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)!
    event.setIntegerValueField(.mouseEventClickState, value: clicks)
    event.flags = [] // not those of the key before
    event.post(tap: .cghidEventTap)
    rest()
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], text: String? = nil) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags
        if let text { event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
        event.post(tap: .cghidEventTap)
        rest()
    }
}

guard CGPreflightPostEventAccess() else {
    print("FAIL: this program may not control the mouse (Privacy & Security > Accessibility)")
    exit(1)
}
switch arguments.first {
case "click", "doubleclick":
    mouse(.mouseMoved, numbers[0], numbers[1])
    for clicks in 1...(arguments.first == "click" ? 1 : 2) {
        mouse(.leftMouseDown, numbers[0], numbers[1], clicks: Int64(clicks))
        mouse(.leftMouseUp, numbers[0], numbers[1], clicks: Int64(clicks))
    }
case "drag":
    let (x, y, dx, dy) = (numbers[0], numbers[1], numbers[2], numbers[3])
    mouse(.mouseMoved, x, y)
    mouse(.leftMouseDown, x, y)
    for step in 1...10 { mouse(.leftMouseDragged, x + dx * Double(step) / 10, y + dy * Double(step) / 10) }
    rest(0.2)
    mouse(.leftMouseUp, x + dx, y + dy)
case "key":
    var flags: CGEventFlags = []
    if arguments.contains("command") { flags.insert(.maskCommand) }
    if arguments.contains("shift") { flags.insert(.maskShift) }
    if arguments.contains("option") { flags.insert(.maskAlternate) }
    if arguments.contains("control") { flags.insert(.maskControl) }
    key(CGKeyCode(numbers[0]), flags)
case "type":
    // A space is sent as the real key, because it could be a shortcut.
    for character in arguments.last! { key(character == " " ? 49 : 0, text: String(character)) }
default:
    exit(64)
}
rest(0.3)
