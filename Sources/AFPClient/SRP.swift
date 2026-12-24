/// Client side of the "SRP" login, as documented in https://netatalk.io/spec/SRP_UAM
/// The password never travels, and the server must prove it knows it too.
struct SRPClient {
    let proof: [UInt8]
    let publicKey: [UInt8]
    let expectedServerProof: [UInt8]

    /// RFC 5054 group 2 (1536 bits), the only one Apple's servers use.
    /// The group is pinned so a hostile server cannot pick a weak prime.
    static let prime = BigUInt(bytes: hex("""
        9DEF3CAFB939277AB1F12A8617A47BBBDBA51DF499AC4C80BEEEA9614B19CC4D\
        5F4F5F556E27CBDE51C6A94BE4607A291558903BA0D0F84380B655BB9A22E8DC\
        DF028A7CEC67F0D08134B1C8B97989149B609E0BE3BAB63D47548381DBC5B1FC\
        764E3F4B53DD9DA1158BFD3E2B9C8CF56EDF019539349627DB2FD53D24B7C486\
        65772E437D6C7F8CE442734AF7CCB7AE837C264AE3A9BEB87F8A2FE9B8B5292E\
        5A021FFF5E91479E8CE7A28C2442C6F315180F93499A234DCF76E3FED135F9BB
        """))
    static let generator = BigUInt(2)

    init(username: String, password: String, salt: [UInt8], serverKey: [UInt8],
         secret: [UInt8]? = nil) throws {
        let N = Self.prime, g = Self.generator
        let size = N.bytes.count
        let B = BigUInt(bytes: serverKey)
        guard serverKey.count <= size, !(B % N).isZero else {
            throw AFPError.malformedReply("invalid SRP key")
        }
        var random = SystemRandomNumberGenerator()
        let a = BigUInt(bytes: secret ?? (0..<32).map { _ in UInt8.random(in: 0...255, using: &random) })
        let A = g.power(a, modulo: N)

        let user = Array(username.utf8)
        let x = BigUInt(bytes: SHA1.hash(salt + SHA1.hash(user + [0x3A] + Array(password.utf8))))
        let u = BigUInt(bytes: SHA1.hash(A.padded(to: size) + B.padded(to: size)))
        let k = BigUInt(bytes: SHA1.hash(N.bytes + g.padded(to: size)))
        guard !u.isZero else { throw AFPError.malformedReply("invalid SRP key") }

        let kgx = (k * g.power(x, modulo: N)) % N
        let S = ((B % N) + (N - kgx)).power(a + u * x, modulo: N)
        let seed = S.bytes
        let K = Array((SHA1.hash(seed + [0, 0, 0, 0]) + SHA1.hash(seed + [0, 0, 0, 1])).prefix(40))

        let mixed = zip(SHA1.hash(N.bytes), SHA1.hash(g.bytes)).map { $0 ^ $1 }
        proof = SHA1.hash(mixed + SHA1.hash(user) + salt + A.bytes + B.bytes + K)
        expectedServerProof = SHA1.hash(A.bytes + proof + K)
        publicKey = A.padded(to: size)
    }

    func verify(serverProof: [UInt8]) -> Bool {
        serverProof.count == expectedServerProof.count
            && zip(serverProof, expectedServerProof).reduce(0) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

func hex(_ text: String) -> [UInt8] {
    let digits = text.compactMap { $0.hexDigitValue }
    return stride(from: 0, to: digits.count - 1, by: 2).map { UInt8(digits[$0] << 4 | digits[$0 + 1]) }
}
