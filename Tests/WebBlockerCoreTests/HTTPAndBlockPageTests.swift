import Foundation
import Testing
@testable import WebBlockerCore

@Suite("HTTP block page")
struct HTTPAndBlockPageTests {
    @Test func parsesRequestLineAndHost() throws {
        let raw = Array("GET /watch?v=1 HTTP/1.1\r\nUser-Agent: test\r\nHOST: WWW.YouTube.com:8080\r\n\r\n".utf8)
        #expect(HTTPRequestHead.isComplete(raw))
        let head = try #require(HTTPRequestHead.parse(raw))
        #expect(head.method == "GET")
        #expect(head.target == "/watch?v=1")
        #expect(head.host == "www.youtube.com")
    }

    @Test func detectsIncompleteHeads() {
        #expect(!HTTPRequestHead.isComplete(Array("GET / HTTP/1.1\r\nHost: x.com\r\n".utf8)))
        #expect(!HTTPRequestHead.isComplete([]))
    }

    @Test func handlesIPv6HostHeader() throws {
        let head = try #require(HTTPRequestHead.parse(Array("GET / HTTP/1.1\r\nHost: [::1]:80\r\n\r\n".utf8)))
        #expect(head.host == "[::1]")
    }

    @Test func escapesHTML() {
        #expect(BlockPage.escape("<script>\"'&") == "&lt;script&gt;&quot;&#39;&amp;")
        let html = BlockPage.html(host: "<b>evil</b>", matchedDomain: nil)
        #expect(!html.contains("<b>evil</b>"))
    }

    @Test func responseIsUncacheable() throws {
        let head = HTTPRequestHead(method: "GET", target: "/", host: "youtube.com")
        let response = try #require(String(data: BlockPage.httpResponse(for: head, matchedDomain: "youtube.com"), encoding: .utf8))
        #expect(response.hasPrefix("HTTP/1.1 403 Forbidden\r\n"))
        #expect(response.contains("Cache-Control: no-store"))
        #expect(response.contains("youtube.com"))
    }

    @Test func faviconAndHeadRequestsHaveNoBody() throws {
        let favicon = HTTPRequestHead(method: "GET", target: "/favicon.ico", host: "youtube.com")
        let faviconResponse = try #require(String(data: BlockPage.httpResponse(for: favicon, matchedDomain: nil), encoding: .utf8))
        #expect(faviconResponse.hasPrefix("HTTP/1.1 404"))
        #expect(faviconResponse.hasSuffix("\r\n\r\n"))

        let head = HTTPRequestHead(method: "HEAD", target: "/", host: "youtube.com")
        let headResponse = try #require(String(data: BlockPage.httpResponse(for: head, matchedDomain: nil), encoding: .utf8))
        #expect(headResponse.hasSuffix("\r\n\r\n"))
        #expect(!headResponse.contains("<html"))
    }
}

@Suite("IPC protocol")
struct IPCProtocolTests {
    func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        let data = try IPCCoding.makeEncoder().encode(value)
        return try IPCCoding.makeDecoder().decode(T.self, from: data)
    }

    @Test func requestsRoundTrip() throws {
        let id = UUID()
        let window = EditWindow(weekdays: [1, 7], startMinute: 600, endMinute: 660)
        let requests: [DaemonRequest] = [
            .status,
            .events(after: 42),
            .addSite(input: "youtube.com"),
            .updateSite(id: id, input: "x.com"),
            .removeSite(id: id),
            .activate,
            .deactivate(authorization: Data([1, 2, 3])),
            .deactivate(authorization: nil),
            .setEditWindows(windows: [window], authorization: nil),
        ]
        for request in requests {
            let envelope = RequestEnvelope(request: request)
            let data = try IPCCoding.makeEncoder().encode(envelope)
            let decoded = try IPCCoding.makeDecoder().decode(RequestEnvelope.self, from: data)
            #expect(decoded.request == request)
            #expect(decoded.protocolVersion == WebBlockerVersion.protocolVersion)
        }
    }

    @Test func statusRoundTripsWithFractionalDates() throws {
        let date = Date(timeIntervalSince1970: 1_796_000_000.25)
        let status = DaemonStatus(
            instanceID: UUID(),
            serverTime: date,
            isActive: true,
            activatedAt: date,
            sites: [BlockedSite(domain: "youtube.com", addedAt: date)],
            editWindows: [EditWindow(weekdays: [2], startMinute: 0, endMinute: 30)],
            editAccess: .locked(nextOpening: date),
            lastEventID: 7,
            enforcement: EnforcementStatus(hostsFileInSync: true, blockAddress: "127.0.0.234", httpListenerRunning: true, httpsListenerRunning: false)
        )
        #expect(try roundTrip(DaemonResponse.status(status)) == .status(status))
        #expect(try roundTrip(DaemonResponse.failure(DaemonFailure(.editingLocked, "Locked"))) == .failure(DaemonFailure(.editingLocked, "Locked")))
    }

    @Test func acceptsDatesWithoutFractionalSeconds() throws {
        let json = Data(#"{"addedAt":"2026-11-29T10:00:00Z","domain":"x.com","id":"6F9619FF-8B86-D011-B42D-00C04FC964FF"}"#.utf8)
        let site = try IPCCoding.makeDecoder().decode(BlockedSite.self, from: json)
        #expect(site.domain == "x.com")
    }
}
