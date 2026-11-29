import Testing
@testable import WebBlockerCore

/// Builds syntactically valid TLS ClientHello records for the tests.
enum ClientHelloBuilder {
    static func uint16(_ value: Int) -> [UInt8] {
        [UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    static func extensionBlock(type: Int, payload: [UInt8]) -> [UInt8] {
        uint16(type) + uint16(payload.count) + payload
    }

    static func serverNameExtension(_ name: String) -> [UInt8] {
        let nameBytes = Array(name.utf8)
        let entry: [UInt8] = [0x00] + uint16(nameBytes.count) + nameBytes
        return extensionBlock(type: 0x0000, payload: uint16(entry.count) + entry)
    }

    static func handshake(serverName: String?) -> [UInt8] {
        var body: [UInt8] = [0x03, 0x03] // legacy_version TLS 1.2
        body += [UInt8](repeating: 0xAB, count: 32) // random
        body += [32] + [UInt8](repeating: 0x01, count: 32) // session id
        body += uint16(4) + [0x13, 0x01, 0x13, 0x02] // cipher suites
        body += [1, 0] // compression: null
        var extensions: [UInt8] = []
        extensions += extensionBlock(type: 0x000A, payload: uint16(2) + [0x00, 0x1D]) // supported_groups
        if let serverName {
            extensions += serverNameExtension(serverName)
        }
        extensions += extensionBlock(type: 0x002B, payload: [2, 0x03, 0x04]) // supported_versions
        body += uint16(extensions.count) + extensions
        let length = body.count
        return [0x01, UInt8((length >> 16) & 0xFF), UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)] + body
    }

    static func records(_ handshake: [UInt8], splitAt split: Int? = nil) -> [UInt8] {
        func record(_ fragment: [UInt8]) -> [UInt8] {
            [0x16, 0x03, 0x01] + uint16(fragment.count) + fragment
        }
        guard let split else { return record(handshake) }
        return record(Array(handshake[..<split])) + record(Array(handshake[split...]))
    }
}

@Suite("TLS ClientHello parsing")
struct ClientHelloParserTests {
    @Test func extractsServerName() {
        let bytes = ClientHelloBuilder.records(ClientHelloBuilder.handshake(serverName: "WWW.YouTube.com"))
        #expect(ClientHelloParser.parse(bytes) == .serverName("www.youtube.com"))
    }

    @Test func reportsMissingServerName() {
        let bytes = ClientHelloBuilder.records(ClientHelloBuilder.handshake(serverName: nil))
        #expect(ClientHelloParser.parse(bytes) == .noServerName)
    }

    @Test func asksForMoreDataWhenTruncated() {
        let bytes = ClientHelloBuilder.records(ClientHelloBuilder.handshake(serverName: "reddit.com"))
        for length in [1, 3, 5, 9, 40, bytes.count - 1] {
            #expect(ClientHelloParser.parse(Array(bytes.prefix(length))) == .needMoreData)
        }
    }

    @Test func reassemblesHandshakeSplitAcrossRecords() {
        let handshake = ClientHelloBuilder.handshake(serverName: "news.ycombinator.com")
        let bytes = ClientHelloBuilder.records(handshake, splitAt: 50)
        #expect(ClientHelloParser.parse(bytes) == .serverName("news.ycombinator.com"))
    }

    @Test func rejectsPlainHTTP() {
        let bytes = Array("GET / HTTP/1.1\r\nHost: example.com\r\n\r\n".utf8)
        #expect(ClientHelloParser.parse(bytes) == .notClientHello)
    }

    @Test func survivesCorruptedLengths() {
        var bytes = ClientHelloBuilder.records(ClientHelloBuilder.handshake(serverName: "x.com"))
        // Claim a huge session id length.
        bytes[5 + 4 + 2 + 32] = 0xFF
        let result = ClientHelloParser.parse(bytes)
        #expect(result == .notClientHello || result == .noServerName)
    }
}
