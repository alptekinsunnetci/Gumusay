// Copyright (c) 2026 Alptekin Sünnetci
// SPDX-License-Identifier: AGPL-3.0-only

import Testing
@testable import GumusayCore

@Test func pluginsAreGroupedByMaker() {
    let unit = Plugin(identifier: "AudioUnit:Effects/aufx,a,b", name: "Echo", maker: "Zed Audio")
    let vst = Plugin(identifier: "VST3:1a", name: "Echo", maker: "ZED Audio ")
    let other = Plugin(identifier: "VST3:2b", name: "Room", maker: "ZED Audio ")
    let nobody = Plugin(identifier: "VST3:3c", name: "Lost", maker: "")
    let apple = Plugin(identifier: "AudioUnit:Effects/aufx,c,d", name: "AULowpass", maker: "Apple")
    let groups = Plugin.groups([apple, unit, vst, nobody, other])
    #expect(groups.map(\.maker) == ["Apple", "Zed Audio", ""])
    #expect(groups.map { $0.plugins.map(\.title) } == [["AULowpass"], ["Echo (AU)", "Echo (VST3)", "Room"], ["Lost"]])
    #expect(groups[1].plugins[1].plugin == vst)
}
