import Testing
@testable import WebBlockerCore

@Suite("/etc/hosts management")
struct HostsFileTests {
    let original = """
    ##
    # Host Database
    ##
    127.0.0.1\tlocalhost
    255.255.255.255\tbroadcasthost
    ::1             localhost

    """

    @Test func appendsManagedSectionAndPreservesContent() {
        let result = HostsFile.applying(domains: ["youtube.com"], ipv4: "127.0.0.234", ipv6: "::1", to: original)
        #expect(result.hasPrefix(original))
        #expect(result.contains(HostsFile.beginMarker))
        #expect(result.contains("127.0.0.234\tyoutube.com\n"))
        #expect(result.contains("::1\twww.youtube.com\n"))
        #expect(result.contains("127.0.0.234\tm.youtube.com\n"))
        #expect(result.hasSuffix(HostsFile.endMarker + "\n"))
    }

    @Test func isIdempotent() {
        let once = HostsFile.applying(domains: ["youtube.com", "reddit.com"], ipv4: "127.0.0.234", ipv6: "::1", to: original)
        let twice = HostsFile.applying(domains: ["youtube.com", "reddit.com"], ipv4: "127.0.0.234", ipv6: "::1", to: once)
        #expect(once == twice)
        #expect(HostsFile.isInSync(once, domains: ["youtube.com", "reddit.com"], ipv4: "127.0.0.234", ipv6: "::1"))
        #expect(!HostsFile.isInSync(once, domains: ["youtube.com"], ipv4: "127.0.0.234", ipv6: "::1"))
    }

    @Test func removingRestoresTheOriginalFile() {
        let applied = HostsFile.applying(domains: ["youtube.com"], ipv4: "127.0.0.234", ipv6: "::1", to: original)
        #expect(HostsFile.removingManagedSection(from: applied) == original)
        #expect(HostsFile.applying(domains: [], ipv4: "127.0.0.234", ipv6: "::1", to: applied) == original)
    }

    @Test func emptyBlockListProducesNoSection() {
        #expect(HostsFile.applying(domains: [], ipv4: "127.0.0.234", ipv6: nil, to: original) == original)
        #expect(HostsFile.managedSection(domains: [], ipv4: "127.0.0.234", ipv6: nil).isEmpty)
    }

    @Test func addsNewlineBeforeSectionWhenMissing() {
        let result = HostsFile.applying(domains: ["x.com"], ipv4: "127.0.0.234", ipv6: nil, to: "127.0.0.1 localhost")
        #expect(result.hasPrefix("127.0.0.1 localhost\n" + HostsFile.beginMarker + "\n"))
    }

    @Test func deduplicatesHostnames() {
        let section = HostsFile.managedSection(domains: ["youtube.com", "m.youtube.com"], ipv4: "127.0.0.234", ipv6: nil)
        let lines = section.split(separator: "\n").filter { $0.hasSuffix("\tm.youtube.com") }
        #expect(lines.count == 1)
    }

    @Test func replacesSectionWhenAddressChanges() {
        let alias = HostsFile.applying(domains: ["x.com"], ipv4: "127.0.0.234", ipv6: nil, to: original)
        let fallback = HostsFile.applying(domains: ["x.com"], ipv4: "127.0.0.1", ipv6: nil, to: alias)
        #expect(!fallback.contains("127.0.0.234"))
        #expect(fallback.contains("127.0.0.1\tx.com"))
    }

    @Test func removesDuplicatedSections() {
        let section = HostsFile.managedSection(domains: ["x.com"], ipv4: "127.0.0.234", ipv6: nil)
        let doubled = original + section + "# user line\n" + section
        #expect(HostsFile.removingManagedSection(from: doubled) == original + "# user line\n")
    }

    @Test func unterminatedSectionOnlyRemovesManagedLookingLines() {
        let broken = original + HostsFile.beginMarker + "\n127.0.0.234\tx.com\n::1\tx.com\n10.0.0.5\tnas.home\n"
        let cleaned = HostsFile.removingManagedSection(from: broken)
        #expect(cleaned == original + "10.0.0.5\tnas.home\n")
    }

    @Test func replacesTheSectionOfTheFormerAppName() {
        let legacy = original + "# >>> FocusBlocker managed block (do not edit) >>>\n127.0.0.234\tyoutube.com\n::1\tyoutube.com\n# <<< FocusBlocker managed block <<<\n"
        #expect(HostsFile.removingManagedSection(from: legacy) == original)
        let migrated = HostsFile.applying(domains: ["youtube.com"], ipv4: "127.0.0.234", ipv6: "::1", to: legacy)
        #expect(migrated == HostsFile.applying(domains: ["youtube.com"], ipv4: "127.0.0.234", ipv6: "::1", to: original))
        #expect(!migrated.contains("FocusBlocker"))
    }

    @Test func handlesWindowsLineEndingsAroundMarkers() {
        let section = HostsFile.managedSection(domains: ["x.com"], ipv4: "127.0.0.234", ipv6: nil)
            .replacingOccurrences(of: "\n", with: "\r\n")
        let content = "127.0.0.1 localhost\n" + section
        #expect(HostsFile.removingManagedSection(from: content) == "127.0.0.1 localhost\n")
    }
}
