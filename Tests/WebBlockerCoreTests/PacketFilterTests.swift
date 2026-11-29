import Foundation
import Testing
@testable import WebBlockerCore

@Suite("Packet filter")
struct PacketFilterTests {
    let notice = "No ALTQ support in kernel\nALTQ related functions disabled\n"

    @Test func detectsWhetherPFIsEnabled() {
        #expect(PacketFilter.isEnabled(infoOutput: notice + "Status: Enabled for 0 days 00:00:12   Debug: Urgent\n"))
        #expect(!PacketFilter.isEnabled(infoOutput: notice + "Status: Disabled for 0 days 00:00:12   Debug: Urgent\n"))
        #expect(!PacketFilter.isEnabled(infoOutput: "pfctl: /dev/pf: Permission denied"))
    }

    @Test func detectsTheLoadedRule() {
        #expect(PacketFilter.isLoaded(anchorOutput: notice + PacketFilter.rules))
        #expect(!PacketFilter.isLoaded(anchorOutput: notice))
        #expect(!PacketFilter.isLoaded(anchorOutput: "pass out quick all\n" + PacketFilter.rules))
    }

    @Test func detectsTheParentAnchor() {
        #expect(PacketFilter.evaluatesAnchor(mainOutput: notice + "scrub-anchor \"com.apple/*\" all fragment reassemble\nanchor \"com.apple/*\" all\n"))
        #expect(!PacketFilter.evaluatesAnchor(mainOutput: notice + "scrub-anchor \"com.apple/*\" all fragment reassemble\n"))
        #expect(!PacketFilter.evaluatesAnchor(mainOutput: ""))
    }

    @Test func parsesTheEnableToken() {
        #expect(PacketFilter.token(enableOutput: notice + "pf enabled\nToken : 15309432870951234567\n") == "15309432870951234567")
        #expect(PacketFilter.token(enableOutput: "pf already enabled\nToken : 42") == "42")
        #expect(PacketFilter.token(enableOutput: "pfctl: /dev/pf: Permission denied") == nil)
        #expect(PacketFilter.token(enableOutput: "Token : -F all") == nil)
    }

    @Test func statusFromAnOlderHelperStillDecodes() throws {
        let json = Data(#"{"hostsFileInSync":true,"httpListenerRunning":true,"httpsListenerRunning":true}"#.utf8)
        let status = try IPCCoding.makeDecoder().decode(EnforcementStatus.self, from: json)
        #expect(status.quicBlocked == nil)
    }
}
