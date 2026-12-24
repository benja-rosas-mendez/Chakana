import XCTest
@testable import AFPClient

final class CryptoTests: XCTestCase {
    private func big(_ text: String) -> BigUInt { BigUInt(bytes: hex(text.count % 2 == 0 ? text : "0" + text)) }

    func testSHA1Vectors() {
        XCTAssertEqual(SHA1.hash([]), hex("da39a3ee5e6b4b0d3255bfef95601890afd80709"))
        XCTAssertEqual(SHA1.hash(Array("abc".utf8)), hex("a9993e364706816aba3e25717850c26c9cd0d89d"))
        XCTAssertEqual(SHA1.hash([UInt8](repeating: 0x61, count: 1_000)),
                       hex("291e9a6c66994949b57ba5e650361e98fc36b1ba"))
    }

    // Expected values computed with Python's integers.
    func testBigIntegerAgainstPython() {
        let m = big("63ca828d5f4b3b2e4b06ce60741c7a87ce42c8218072e8c35bf992dc9e9c616612e7696a6cecc1b78e510617311d8a3c2ce6f447ed4d57b1e2feb89414c343c1027c4d1c386bbc4cd613e30d8f16adf91b7584a2265b1f5")
        let q = big("4a2f20af3c64af775a89294c2cd789a380208a9ad45f23d3b1a11df587fd2803bab6c398d88348a7eed8d14f06d3fef701966a0c381e88f38c0c8fd8712b8bc076f3787b9d179e06c0fd4f5f8130c4237730edfafbd67f9619699cfe1988ad9f06c144a025b413f8a9a021ea648a7dd06839eb905b6e6e307d4bedc51431193e6c3f3391a2b8f1ff1fd42a29755d4c13a902931cd447e35b8b6d8fe442e3d437204e52db2221a58008a05a6c4647159c324c9859b810e766ec9d286")
        let e = big("ea90a8f0d66b829e6a8ac4ba05805975ed2f89d9")
        XCTAssertEqual(q % m, big("2b86788ed291c907e6ec7258707c7b77dd63f643f9a97380d9f83fc031bb5333482a4164d0ecc9cfdf30a39ea66ecfeeadeeed799142a14361d9ab0d5db193a50a7f4b4e2ad96c20f76ca519332b675c8096570321237a1"))
        XCTAssertEqual(q.power(e, modulo: m), big("2040b9b4c0c100fa58404d3ae9dcdfa6bf1928df42866e097e4b113ccce40b4593e03381cc45e941a19b60c582e5e5cc1d3822a7dc287ede24b52d303ab53f0f350888c129516ce96a7cb1b8b069564ab383cfd37416bad"))
    }

    // Expected values computed from the server's side of the exchange, in Python.
    func testSRPAgreesWithServerSide() throws {
        let srp = try SRPClient(username: "admin", password: "contraseña", salt: Array(0..<16),
                                serverKey: hex("0c1a414c63cce9092430c2d23b5e5f830db0dede4eaedb3f38003c309eda86d5b7e2f6484da1f0b4c49edf275d4876647969fbd9a5a897d17d0f4b788b86ae4676693c96f0f288c8e5d6f5ad45cd95c99093d496a8a76026d42c128f4ddaedb69763e4650bd449bc79b285e5efa9d4515732a9efdc999b164a2e16d6636efca225cdb9320dfb399ab37a57c1843482282655172a184a578838fc77cb94169f3ca9bca8bd6dcda4349979e7551148a90a66c1b5217bdb85db160b7d6f463186fc"), secret: Array(1...32))
        XCTAssertEqual(srp.proof, hex("e14b324d1b63868425f53e659f4621f539fa8eac"))
        XCTAssertTrue(srp.verify(serverProof: hex("33a560a5afd816e9ae59e644adbfcd2863b1e3c8")))
        XCTAssertFalse(srp.verify(serverProof: [UInt8](repeating: 0, count: 20)))
        XCTAssertFalse(srp.verify(serverProof: []))
    }

    func testSRPRejectsNullServerKey() {
        XCTAssertThrowsError(try SRPClient(username: "a", password: "b", salt: [], serverKey: SRPClient.prime.bytes))
        XCTAssertThrowsError(try SRPClient(username: "a", password: "b", salt: [], serverKey: [0]))
    }

    func testTruncatedServerInfoThrows() {
        XCTAssertThrowsError(try AFPSession.parseServerInfo([0, 40, 0, 50]))
        XCTAssertThrowsError(try AFPSession.parseServerInfo([0, 200, 0, 200, 0, 200, 0, 0, 0, 0, 1, 65]))
    }
}

final class LocalizationTests: XCTestCase {
    func testErrorsHaveText() {
        let errors: [AFPError] = [.timeout, .wrongCredentials, .verificationFailed, .server(code: -5008),
                                  .server(code: -1), .srpUnavailable(offered: ["DHX2"])]
        for error in errors { XCTAssertFalse(error.errorDescription?.isEmpty ?? true) }
    }
}
