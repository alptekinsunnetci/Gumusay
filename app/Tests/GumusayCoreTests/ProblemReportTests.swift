// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

@testable import GumusayCore
import XCTest

final class ProblemReportTests: XCTestCase {
    private func file(app: String = "Gumusay", at time: String = "2026-12-25 06:15:00.00 +0300", offset: Int = 64) -> Data {
        Data("""
        {"app_name":"\(app)","timestamp":"\(time)","app_version":"0.89.0","bug_type":"309","os_version":"macOS 15.5 (24F74)"}
        {
          "faultingThread": 1,
          "exception": {"type": "EXC_BAD_ACCESS", "signal": "SIGSEGV", "subtype": "KERN_INVALID_ADDRESS"},
          "termination": {"indicator": "Segmentation fault: 11"},
          "asi": {"libswiftCore.dylib": ["Fatal error: /Users/ella/Secret song.gumusay"]},
          "usedImages": [{"name": "Gumusay", "path": "/Users/ella/Applications/Gumusay.app"}, {"name": "libsystem_c.dylib"}],
          "threads": [
            {"frames": [{"imageIndex": 1, "symbol": "wrong thread"}]},
            {"triggered": true, "frames": [{"imageIndex": 1, "symbol": "abort", "symbolLocation": 4}, {"imageIndex": 0, "imageOffset": \(offset)}, {"imageIndex": 9, "symbol": "open /Users/ella/x"}]}
          ]
        }
        """.utf8)
    }

    func testCrash() throws {
        let crash = try XCTUnwrap(ProblemReport.Crash(file(), name: "a.ips"))
        XCTAssertEqual(crash.reason, "EXC_BAD_ACCESS, SIGSEGV, Segmentation fault: 11")
        XCTAssertEqual(crash.calls, ["libsystem_c.dylib  abort", "Gumusay  +64", "?  open ~/x"])
        XCTAssertEqual(crash.version, "0.89.0")
        XCTAssertEqual(crash.date.timeIntervalSince1970, 1_798_168_500)
        XCTAssertNil(ProblemReport.Crash(file(app: "Other"), name: ""))
        XCTAssertNil(ProblemReport.Crash(Data("{}\n[]".utf8), name: ""))
        XCTAssertNil(ProblemReport.Crash(Data(), name: ""))
    }

    func testTheLastOne() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date(timeIntervalSince1970: 1_798_200_000)
        XCTAssertNil(ProblemReport.Crash.last(in: folder, now: now))
        try file(at: "2026-12-20 06:15:00.00 +0300", offset: 1).write(to: folder.appending(path: "Gumusay-1.ips"))
        try file(offset: 2).write(to: folder.appending(path: "Gumusay-2.ips"))
        try Data("broken".utf8).write(to: folder.appending(path: "Gumusay-3.ips"))
        try file(app: "Other", at: "2026-12-25 07:15:00.00 +0300").write(to: folder.appending(path: "Other.ips"))
        XCTAssertEqual(ProblemReport.Crash.last(in: folder, now: now)?.id, "Gumusay-2.ips")
        XCTAssertNil(ProblemReport.Crash.last(in: folder, now: now.addingTimeInterval(60 * 86400)))
        XCTAssertNil(ProblemReport.Crash.last(in: folder.appending(path: "nowhere"), now: now))
    }

    func testText() throws {
        var report = ProblemReport()
        (report.version, report.system, report.machine, report.memory, report.language) = ("0.89.0", "15.5", "Mac14,2", 16, "tr")
        var project = Project()
        let track = project.addTrack(name: "Ella's secret", instrument: Project.Effect(plugin: "Gumusay:piano", name: "Piano"))
        _ = project.addClip(on: track, start: 0, length: 70)
        project.update(track: track) { $0.effects.append(Project.Effect(plugin: "VST3:1a2b3c", name: "Ella's reverb")) }
        project.update(track: track) { $0.effects.append(Project.Effect(plugin: "AudioUnit:Effects/aufx,FQ3p,FabF", name: "Ella's equalizer")) }
        let installed = [Plugin(identifier: "VST3:1a2b3c", name: "Big Reverb", maker: "Demo")]
        (report.project, report.plugins) = (project.counted, project.foreignPlugins(of: installed))
        report.crash = ProblemReport.Crash(file(), name: "a.ips")
        let text = report.text(whatHappened: " It stopped + broke \n")
        XCTAssertTrue(text.hasPrefix("**What happened**\n\nIt stopped + broke\n\n**Where**\n\n- Gümüşay 0.89.0\n- macOS 15.5, Mac14,2, 16 GB, language: tr\n"))
        XCTAssertTrue(text.contains("- Project: tracks: 1, note clips: 1, effects: 3, minutes: 2\n"), text)
        XCTAssertTrue(text.contains("- Plug-ins: AudioUnit, not installed, Big Reverb\n"), text)
        XCTAssertTrue(text.hasSuffix("?  open ~/x\n```\n"))
        XCTAssertFalse(text.lowercased().contains("ella"), text)
        XCTAssertFalse(text.contains("ecret"))

        let url = ProblemReport.issue(in: URL(string: "https://github.com/a/b")!, title: "It broke", text: text)
        XCTAssertTrue(url.absoluteString.hasPrefix("https://github.com/a/b/issues/new?title=It%20broke&body="))
        XCTAssertFalse(url.absoluteString.contains("+"))
        XCTAssertEqual(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.last?.value, text)
        XCTAssertTrue(ProblemReport.fits(text, title: "It broke", in: URL(string: "https://github.com/a/b")!))
        XCTAssertFalse(ProblemReport.fits(String(repeating: "ş", count: 9000), title: "It broke", in: URL(string: "https://github.com/a/b")!))
        XCTAssertEqual(ProblemReport.Crash.plain("open /Users/Ella Smith/x"), "open ~/x")
    }

    func testALongText() throws {
        for text in [String(repeating: "ş", count: 9000), "a\n\n```\n" + (0..<900).map { "Gumusay  call \($0)" }.joined(separator: "\n") + "\n```\n"] {
            let url = ProblemReport.issue(in: URL(string: "https://github.com/a/b")!, title: "", text: text)
            XCTAssertLessThanOrEqual(url.absoluteString.count, 7000)
            let body = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.last?.value)
            XCTAssertGreaterThan(body.count, 500)
            if text.contains("```") {
                XCTAssertTrue(body.contains("call 0\n"))
                XCTAssertTrue(body.hasSuffix("```\n") || body.hasSuffix("```"), String(body.suffix(40)))
            }
        }
    }
}
