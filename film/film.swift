// Plays a scene in the app with the mouse and the keyboard and films the screen
// with its sound.   film <scene file> <movie> <log>
import AppKit
import AVFoundation
import ScreenCaptureKit

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
let lines = try! String(contentsOfFile: args[1], encoding: .utf8).split(separator: "\n").map(String.init)

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "film")
    var writer: AVAssetWriter!, video: AVAssetWriterInput!, audio: AVAssetWriterInput!, stream: SCStream!
    var began: CMTime?, frames = 0
    func start(_ url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = content.displays.first { $0.displayID == CGMainDisplayID() }!
        let mode = CGDisplayCopyDisplayMode(display.displayID)!
        let c = SCStreamConfiguration()
        (c.width, c.height) = (mode.pixelWidth, mode.pixelHeight)
        c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.queueDepth = 8; c.showsCursor = true
        c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange; c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2; c.colorSpaceName = CGColorSpace.sRGB
        c.capturesAudio = true; c.sampleRate = 48000; c.channelCount = 2
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(url: url, fileType: .mov)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: c.width, AVVideoHeightKey: c.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 45_000_000, AVVideoExpectedSourceFrameRateKey: 60, AVVideoAllowFrameReorderingKey: false, AVVideoMaxKeyFrameIntervalKey: 60]])
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        video.expectsMediaDataInRealTime = true; audio.expectsMediaDataInRealTime = true
        writer.add(video); writer.add(audio)
        guard writer.startWriting() else { throw writer.error! }
        stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: c, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        print("recording", c.width, c.height)
    }
    func stream(_ stream: SCStream, didStopWithError error: any Error) { print("STOPPED", error) }
    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard buffer.isValid else { return }
        if type == .screen {
            guard let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
            if began == nil { began = buffer.presentationTimeStamp; writer.startSession(atSourceTime: began!) }
            if video.isReadyForMoreMediaData { video.append(buffer); frames += 1 }
        } else if let began, buffer.presentationTimeStamp >= began, audio.isReadyForMoreMediaData { audio.append(buffer) }
    }
    var time: Double { began.map { (CMClockGetTime(CMClockGetHostTimeClock()) - $0).seconds } ?? 0 }
    func stop() async {
        try? await stream.stopCapture()
        queue.sync { video.markAsFinished(); audio.markAsFinished() }
        await writer.finishWriting()
        print("written", frames, writer.status.rawValue, writer.error as Any)
    }
}

let recorder = Recorder()
var log = ""
func note(_ text: String) { let line = String(format: "%.3f %@", recorder.time, text); print(line); log += line + "\n"; try? log.write(toFile: args[3], atomically: true, encoding: .utf8) }
func fail(_ text: String) async -> Never { note("FAIL " + text); await recorder.stop(); exit(1) }
func rest(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

// MARK: The mouse
var at = CGPoint(x: 640, y: 560), isDown = false
func post(_ type: CGEventType, _ p: CGPoint, _ clicks: Int64 = 1, _ flags: CGEventFlags = []) {
    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)!
    e.setIntegerValueField(.mouseEventClickState, value: clicks); e.flags = flags; e.post(tap: .cghidEventTap)
}
func glide(to p: CGPoint, _ seconds: Double? = nil) async {
    let from = at, far = hypot(p.x - from.x, p.y - from.y), length = seconds ?? min(1.1, 0.35 + far / 1100), start = Date()
    while true {
        let t = min(1, Date().timeIntervalSince(start) / length), s = t * t * t * (t * (6 * t - 15) + 10)
        at = CGPoint(x: from.x + (p.x - from.x) * s, y: from.y + (p.y - from.y) * s)
        post(isDown ? .leftMouseDragged : .mouseMoved, at)
        if t >= 1 { return }
        await rest(0.012)
    }
}
func click(_ clicks: Int = 1) async {
    for n in 1...clicks { post(.leftMouseDown, at, Int64(n)); await rest(0.07); post(.leftMouseUp, at, Int64(n)); await rest(0.06) }
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags, text: String? = nil) async {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        e.flags = flags
        if let text { e.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
        e.post(tap: .cghidEventTap); await rest(0.03)
    }
}

// MARK: What is in the window
struct Found { var role, names: String; var frame: CGRect; var depth: Int; var element: AXUIElement }
func value(_ e: AXUIElement, _ name: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }
func all(menus: Bool = false) -> [Found] {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "net.sunnetci.Gumusay").first else { return [] }
    var out: [Found] = []
    func walk(_ e: AXUIElement, _ depth: Int) {
        guard depth < 40, out.count < 6000 else { return }
        var raw: CFArray?
        let wanted = ["AXRole", "AXPosition", "AXSize", "AXChildren", "AXTitle", "AXDescription", "AXValue", "AXHelp", "AXPlaceholderValue"]
        guard AXUIElementCopyMultipleAttributeValues(e, wanted as CFArray, [], &raw) == .success, let v = raw as? [AnyObject], v.count == 9 else { return }
        var frame = CGRect.zero
        if CFGetTypeID(v[1]) == AXValueGetTypeID() { AXValueGetValue(v[1] as! AXValue, .cgPoint, &frame.origin) }
        if CFGetTypeID(v[2]) == AXValueGetTypeID() { AXValueGetValue(v[2] as! AXValue, .cgSize, &frame.size) }
        out.append(Found(role: v[0] as? String ?? "", names: v[4...].compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: " | "), frame: frame, depth: depth, element: e))
        for child in v[3] as? [AXUIElement] ?? [] { walk(child, depth + 1) }
    }
    let root = AXUIElementCreateApplication(app.processIdentifier)
    for w in value(root, "AXWindows") as? [AXUIElement] ?? [] { walk(w, 1) }
    if menus, let bar = value(root, "AXMenuBar") { walk(bar as! AXUIElement, 1) }
    return out
}
/// "name", "name#2" for the second, "AXSlider:name" with a role, "a>b" for b inside of what a is.
func find(_ wanted: String) -> Found? {
    var things = all(menus: wanted.hasPrefix("AXMenuBarItem"))
    var words = wanted
    if let cut = wanted.firstIndex(of: ">") {
        let outer = String(wanted[..<cut]); words = String(wanted[wanted.index(after: cut)...])
        guard let i = pick(outer, things) else { return nil }
        let rest = things[(i + 1)...]
        things = Array(rest.prefix { $0.depth > things[i].depth })
    }
    return pick(words, things).map { things[$0] }
}
func pick(_ wanted: String, _ things: [Found]) -> Int? {
    var name = wanted, role: String?, nth = 1
    if name.hasPrefix("AX"), let cut = name.firstIndex(of: ":") { role = String(name[..<cut]); name = String(name[name.index(after: cut)...]) }
    if let cut = name.lastIndex(of: "#"), let n = Int(name[name.index(after: cut)...]) { nth = n; name = String(name[..<cut]) }
    let seen = things.indices.filter { (role == nil || things[$0].role == role) && things[$0].frame.width > 1 }
    var hits = name.isEmpty ? Array(seen) : seen.filter { things[$0].names.components(separatedBy: " | ").contains(name) }
    if hits.isEmpty { hits = seen.filter { things[$0].names.contains(name) } }
    return hits.count >= nth ? hits[nth - 1] : nil
}
func place(_ name: String, _ dx: Double?, _ dy: Double?) async -> CGPoint {
    for _ in 0..<20 {
        if let f = find(name)?.frame {
            func along(_ v: Double?, _ low: Double, _ size: Double) -> Double { guard let v else { return low + size / 2 }; return abs(v) < 1 && v != 0 ? low + size * v : low + v }
            return CGPoint(x: along(dx, f.minX, f.width), y: along(dy, f.minY, f.height))
        }
        await rest(0.25)
    }
    dump("missing"); await fail("there is no " + name)
}
func dump(_ name: String) {
    let text = all().map { String(repeating: " ", count: $0.depth) + "\($0.role) [\($0.names.prefix(120))] \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" }.joined(separator: "\n")
    try? text.write(toFile: args[3] + ".\(name).txt", atomically: true, encoding: .utf8)
}

// MARK: The scene
Task { @MainActor in
    guard AXIsProcessTrusted() else { print("FAIL: no accessibility"); exit(1) }
    do { try await recorder.start(URL(filePath: args[2])) } catch { print("FAIL", error); exit(1) }
    while recorder.began == nil { post(.mouseMoved, at); at.x += 1; await rest(0.05) }
    for line in lines where !line.hasPrefix("//") {
        let w = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        func number(_ i: Int) -> Double? { w.count > i ? Double(w[i]) : nil }
        switch w[0] {
        case "wait": await rest(number(1)!)
        case "mark": note("mark " + w[1])
        case "window":
            if let f = find("AXWindow:") {
                var p = CGPoint(x: number(1)!, y: number(2)!), s = CGSize(width: number(3)!, height: number(4)!)
                for _ in 0..<2 { AXUIElementSetAttributeValue(f.element, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!); AXUIElementSetAttributeValue(f.element, "AXSize" as CFString, AXValueCreate(.cgSize, &s)!) }
            }
        case "to": await glide(to: await place(w[1], number(2), number(3))); note("at \(w[1]) \(Int(at.x)) \(Int(at.y))")
        case "press", "double":
            await glide(to: await place(w[1], number(2), number(3))); await rest(0.12)
            note("\(w[0]) \(w[1]) \(Int(at.x)) \(Int(at.y))"); await click(w[0] == "press" ? 1 : 2)
        case "move": await glide(to: CGPoint(x: number(1)!, y: number(2)!), number(3))
        case "click": note("click \(Int(at.x)) \(Int(at.y))"); await click(Int(number(1) ?? 1))
        case "drag":
            note("drag \(Int(at.x)) \(Int(at.y)) by \(w[1]) \(w[2])")
            post(.leftMouseDown, at); isDown = true; await rest(0.15)
            await glide(to: CGPoint(x: at.x + number(1)!, y: at.y + number(2)!), number(3)); await rest(0.2)
            post(.leftMouseUp, at); isDown = false; note("dropped")
        case "key":
            var f: CGEventFlags = []
            if w[1].contains("c") { f.insert(.maskCommand) }; if w[1].contains("s") { f.insert(.maskShift) }
            if w[1].contains("o") { f.insert(.maskAlternate) }; if w[1].contains("t") { f.insert(.maskControl) }
            note("key " + w[2]); await key(CGKeyCode(number(2)!), f)
        case "type":
            note("type"); for c in w[1] { await key(c == " " ? 49 : 0, [], text: String(c)); await rest(number(2) ?? 0.03) }; note("typed")
        case "until": // something is there, or (with "gone") no longer there
            let gone = w.count > 3, end = Date().addingTimeInterval(number(2)!)
            while (find(w[1]) == nil) != gone { if Date() > end { dump("timeout"); await fail("waited for " + w[1]) }; await rest(0.4) }
            note((gone ? "gone " : "there ") + w[1])
        case "dump": dump(w[1])
        default: await fail("what is " + line)
        }
    }
    note("end")
    await recorder.stop()
    exit(0)
}
RunLoop.main.run()
