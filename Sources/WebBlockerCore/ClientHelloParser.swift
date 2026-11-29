import Foundation

/// Extracts the Server Name Indication (SNI) from a TLS ClientHello.
///
/// The HTTPS block listener never completes a handshake (it has no valid
/// certificate for blocked sites); it only reads the ClientHello to learn
/// which site the browser tried to open, then closes the connection.
public enum ClientHelloParser {
    public enum Result: Equatable, Sendable {
        /// More bytes are needed to decide.
        case needMoreData
        case serverName(String)
        /// A valid ClientHello without the server_name extension.
        case noServerName
        /// The bytes are not a TLS ClientHello.
        case notClientHello
    }

    private static let handshakeContentType: UInt8 = 0x16
    private static let clientHelloType: UInt8 = 0x01
    private static let maximumRecordLength = 16_384 + 2_048

    public static func parse(_ bytes: [UInt8]) -> Result {
        guard let first = bytes.first else { return .needMoreData }
        guard first == handshakeContentType else { return .notClientHello }

        // Reassemble the handshake layer from (possibly several) TLS records.
        var handshake: [UInt8] = []
        var offset = 0
        while offset < bytes.count {
            guard bytes.count - offset >= 5 else { break }
            guard bytes[offset] == handshakeContentType, bytes[offset + 1] == 0x03 else { return .notClientHello }
            let recordLength = Int(bytes[offset + 3]) << 8 | Int(bytes[offset + 4])
            guard recordLength > 0, recordLength <= maximumRecordLength else { return .notClientHello }
            let start = offset + 5
            let end = min(start + recordLength, bytes.count)
            handshake.append(contentsOf: bytes[start..<end])
            offset = start + recordLength
        }

        guard handshake.count >= 4 else { return .needMoreData }
        guard handshake[0] == clientHelloType else { return .notClientHello }
        let messageLength = Int(handshake[1]) << 16 | Int(handshake[2]) << 8 | Int(handshake[3])
        guard handshake.count >= 4 + messageLength else { return .needMoreData }
        return parseClientHelloBody(Array(handshake[4..<(4 + messageLength)]))
    }

    static func parseClientHelloBody(_ body: [UInt8]) -> Result {
        var reader = ByteReader(body)
        guard reader.skip(2 + 32) else { return .notClientHello } // legacy_version + random
        guard let sessionIDLength = reader.readUInt8(), reader.skip(Int(sessionIDLength)) else { return .notClientHello }
        guard let cipherSuitesLength = reader.readUInt16(), reader.skip(Int(cipherSuitesLength)) else { return .notClientHello }
        guard let compressionLength = reader.readUInt8(), reader.skip(Int(compressionLength)) else { return .notClientHello }
        guard reader.remaining > 0 else { return .noServerName }
        guard let extensionsLength = reader.readUInt16() else { return .notClientHello }
        let extensionsEnd = min(reader.position + Int(extensionsLength), body.count)

        while reader.position + 4 <= extensionsEnd {
            guard let type = reader.readUInt16(), let length = reader.readUInt16() else { return .notClientHello }
            guard type == 0x0000 else {
                guard reader.skip(Int(length)) else { return .notClientHello }
                continue
            }
            // server_name extension: ServerNameList.
            guard let listLength = reader.readUInt16() else { return .notClientHello }
            let listEnd = min(reader.position + Int(listLength), extensionsEnd)
            while reader.position + 3 <= listEnd {
                guard let nameType = reader.readUInt8(), let nameLength = reader.readUInt16(),
                      let nameBytes = reader.readBytes(Int(nameLength)) else { return .notClientHello }
                if nameType == 0, let name = String(bytes: nameBytes, encoding: .ascii), !name.isEmpty {
                    return .serverName(name.lowercased())
                }
            }
            return .noServerName
        }
        return .noServerName
    }
}

/// Bounds-checked big-endian reader.
struct ByteReader {
    private let bytes: [UInt8]
    private(set) var position = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var remaining: Int { bytes.count - position }

    mutating func skip(_ count: Int) -> Bool {
        guard count >= 0, remaining >= count else { return false }
        position += count
        return true
    }

    mutating func readUInt8() -> UInt8? {
        guard remaining >= 1 else { return nil }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func readUInt16() -> UInt16? {
        guard remaining >= 2 else { return nil }
        defer { position += 2 }
        return UInt16(bytes[position]) << 8 | UInt16(bytes[position + 1])
    }

    mutating func readBytes(_ count: Int) -> [UInt8]? {
        guard count >= 0, remaining >= count else { return nil }
        defer { position += count }
        return Array(bytes[position..<(position + count)])
    }
}
