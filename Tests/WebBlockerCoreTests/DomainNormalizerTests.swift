import Testing
@testable import WebBlockerCore

@Suite("Domain normalization")
struct DomainNormalizerTests {
    @Test(arguments: [
        ("youtube.com", "youtube.com"),
        ("https://www.YouTube.com/watch?v=dQw4w9WgXcQ", "youtube.com"),
        ("  Reddit.com/r/swift  ", "reddit.com"),
        ("*.reddit.com", "reddit.com"),
        ("http://user:pass@news.ycombinator.com:8080/item?id=1", "news.ycombinator.com"),
        ("m.facebook.com", "m.facebook.com"),
        ("www.com", "www.com"),
        ("example.co.uk.", "example.co.uk"),
        ("xn--bcher-kva.de", "xn--bcher-kva.de"),
        ("twitter.com#home", "twitter.com"),
        ("HTTPS://X.COM", "x.com"),
        (".instagram.com", "instagram.com"),
    ])
    func normalizesValidInput(input: String, expected: String) throws {
        #expect(try DomainNormalizer.normalize(input) == expected)
    }

    @Test(arguments: [
        "",
        "   ",
        "youtube",
        "localhost",
        "foo.localhost",
        "printer.local",
        "192.168.1.1",
        "http://127.0.0.1:8080/",
        "[::1]",
        "::1",
        "exa mple.com",
        "-bad.com",
        "a..b.com",
        "example.123",
        "http://",
        "bücher.de",
        "evil.com\n1.2.3.4 bank.com",
        "under_score.com",
    ])
    func rejectsInvalidInput(input: String) {
        #expect(throws: DomainNormalizer.Failure.self) {
            try DomainNormalizer.normalize(input)
        }
    }

    @Test func rejectsTooLongDomains() {
        let label = String(repeating: "a", count: 63)
        let domain = Array(repeating: label, count: 4).joined(separator: ".") + ".com"
        #expect(throws: DomainNormalizer.Failure.tooLong) {
            try DomainNormalizer.normalize(domain)
        }
    }

    @Test func matcherFindsMostSpecificParentDomain() {
        let domains = ["youtube.com", "music.youtube.com", "reddit.com"]
        #expect(BlockMatcher.matchingDomain(for: "www.youtube.com", in: domains) == "youtube.com")
        #expect(BlockMatcher.matchingDomain(for: "music.youtube.com.", in: domains) == "music.youtube.com")
        #expect(BlockMatcher.matchingDomain(for: "OLD.Reddit.com", in: domains) == "reddit.com")
        #expect(BlockMatcher.matchingDomain(for: "notyoutube.com", in: domains) == nil)
        #expect(BlockMatcher.matchingDomain(for: "example.org", in: domains) == nil)
    }
}
