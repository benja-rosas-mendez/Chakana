extension Array where Element == UInt8 {
    mutating func appendBE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    /// One length byte followed by the text.
    mutating func appendPascal(_ text: String) throws {
        let utf8 = Array(text.utf8)
        guard utf8.count <= 255 else { throw AFPError.nameTooLong(text) }
        append(UInt8(utf8.count))
        append(contentsOf: utf8)
    }
}

/// Bounds-checked big-endian reader: a malformed reply throws instead of crashing.
struct ByteReader {
    let data: [UInt8]
    var position: Int

    init(_ data: [UInt8], at position: Int = 0) {
        self.data = data
        self.position = position
    }

    var remaining: Int { data.count - position }

    mutating func bytes(_ count: Int) throws -> [UInt8] {
        guard position >= 0, count >= 0, count <= remaining else {
            throw AFPError.malformedReply("truncated data")
        }
        defer { position += count }
        return Array(data[position..<position + count])
    }

    mutating func integer<T: FixedWidthInteger>(_ type: T.Type = T.self) throws -> T {
        try bytes(MemoryLayout<T>.size).reduce(T(0)) { $0 << 8 | T(truncatingIfNeeded: $1) }
    }

    mutating func pascal() throws -> String {
        let count: UInt8 = try integer()
        return String(decoding: try bytes(Int(count)), as: UTF8.self)
    }

    mutating func lengthPrefixed() throws -> [UInt8] {
        let count: UInt16 = try integer()
        return try bytes(Int(count))
    }
}
