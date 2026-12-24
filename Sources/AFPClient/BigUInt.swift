/// Minimal unsigned big integer: just what SRP needs. Little-endian 32-bit limbs, no trailing zeros.
struct BigUInt: Equatable {
    private(set) var limbs: [UInt32]

    init(_ value: UInt32) { limbs = value == 0 ? [] : [value] }

    private init(limbs: [UInt32]) {
        self.limbs = limbs
        while self.limbs.last == 0 { self.limbs.removeLast() }
    }

    init(bytes: [UInt8]) {
        var result: [UInt32] = []
        var end = bytes.count
        while end > 0 {
            let start = max(0, end - 4)
            result.append(bytes[start..<end].reduce(0) { $0 << 8 | UInt32($1) })
            end = start
        }
        self.init(limbs: result)
    }

    var isZero: Bool { limbs.isEmpty }

    /// Big-endian bytes without leading zeros (at least one byte).
    var bytes: [UInt8] {
        var out: [UInt8] = []
        for limb in limbs.reversed() { out.appendBE(limb) }
        let stripped = Array(out.drop { $0 == 0 })
        return stripped.isEmpty ? [0] : stripped
    }

    func padded(to count: Int) -> [UInt8] {
        let b = bytes
        return [UInt8](repeating: 0, count: max(0, count - b.count)) + b
    }

    var bitWidth: Int {
        guard let top = limbs.last else { return 0 }
        return limbs.count * 32 - top.leadingZeroBitCount
    }

    func bit(_ i: Int) -> Bool {
        let limb = i / 32
        return limb < limbs.count && limbs[limb] >> UInt32(i % 32) & 1 == 1
    }

    static func < (a: BigUInt, b: BigUInt) -> Bool {
        if a.limbs.count != b.limbs.count { return a.limbs.count < b.limbs.count }
        for i in a.limbs.indices.reversed() where a.limbs[i] != b.limbs[i] {
            return a.limbs[i] < b.limbs[i]
        }
        return false
    }

    static func + (a: BigUInt, b: BigUInt) -> BigUInt {
        var out: [UInt32] = []
        var carry: UInt64 = 0
        for i in 0..<max(a.limbs.count, b.limbs.count) {
            let sum = UInt64(i < a.limbs.count ? a.limbs[i] : 0)
                + UInt64(i < b.limbs.count ? b.limbs[i] : 0) + carry
            out.append(UInt32(truncatingIfNeeded: sum))
            carry = sum >> 32
        }
        out.append(UInt32(carry))
        return BigUInt(limbs: out)
    }

    /// Requires a >= b.
    static func - (a: BigUInt, b: BigUInt) -> BigUInt {
        precondition(!(a < b), "BigUInt underflow")
        var out: [UInt32] = []
        var borrow: Int64 = 0
        for i in a.limbs.indices {
            var d = Int64(a.limbs[i]) - Int64(i < b.limbs.count ? b.limbs[i] : 0) - borrow
            borrow = d < 0 ? 1 : 0
            if d < 0 { d += 1 << 32 }
            out.append(UInt32(d))
        }
        return BigUInt(limbs: out)
    }

    static func * (a: BigUInt, b: BigUInt) -> BigUInt {
        var out = [UInt32](repeating: 0, count: a.limbs.count + b.limbs.count + 1)
        for i in a.limbs.indices {
            var carry: UInt64 = 0
            for j in b.limbs.indices {
                let t = UInt64(a.limbs[i]) * UInt64(b.limbs[j]) + UInt64(out[i + j]) + carry
                out[i + j] = UInt32(truncatingIfNeeded: t)
                carry = t >> 32
            }
            out[i + b.limbs.count] = UInt32(carry)
        }
        return BigUInt(limbs: out)
    }

    /// Remainder by Knuth's algorithm D.
    static func % (a: BigUInt, m: BigUInt) -> BigUInt {
        precondition(!m.isZero, "division by zero")
        if a < m { return a }
        if m.limbs.count == 1 {
            let d = UInt64(m.limbs[0])
            return BigUInt(UInt32(a.limbs.reversed().reduce(UInt64(0)) { ($0 << 32 | UInt64($1)) % d }))
        }
        let shift = UInt32(m.limbs.last!.leadingZeroBitCount)
        let v = shiftedLeft(m.limbs, shift)
        var u = shiftedLeft(a.limbs, shift)
        u.append(0)
        let n = m.limbs.count
        let base: UInt64 = 1 << 32
        for j in stride(from: a.limbs.count - n, through: 0, by: -1) {
            let top = UInt64(u[j + n]) << 32 | UInt64(u[j + n - 1])
            var q = top / UInt64(v[n - 1])
            var r = top % UInt64(v[n - 1])
            while q >= base || q * UInt64(v[n - 2]) > (r << 32 | UInt64(u[j + n - 2])) {
                q -= 1
                r += UInt64(v[n - 1])
                if r >= base { break }
            }
            var borrow: Int64 = 0
            var carry: UInt64 = 0
            for i in 0..<n {
                let p = q * UInt64(v[i]) + carry
                carry = p >> 32
                let d = Int64(u[i + j]) - borrow - Int64(p & 0xFFFF_FFFF)
                u[i + j] = UInt32(truncatingIfNeeded: d)
                borrow = d < 0 ? 1 : 0
            }
            let d = Int64(u[j + n]) - borrow - Int64(carry)
            u[j + n] = UInt32(truncatingIfNeeded: d)
            if d < 0 {
                var c: UInt64 = 0
                for i in 0..<n {
                    let s = UInt64(u[i + j]) + UInt64(v[i]) + c
                    u[i + j] = UInt32(truncatingIfNeeded: s)
                    c = s >> 32
                }
                u[j + n] = u[j + n] &+ UInt32(c)
            }
        }
        var out = Array(u[0..<n])
        if shift > 0 {
            for i in 0..<n { out[i] = out[i] >> shift | (i + 1 < n ? out[i + 1] << (32 - shift) : 0) }
        }
        return BigUInt(limbs: out)
    }

    /// Same limb count as the input: only used where the top bits are known to fit, or with a spare limb.
    private static func shiftedLeft(_ limbs: [UInt32], _ shift: UInt32) -> [UInt32] {
        guard shift > 0 else { return limbs }
        var out: [UInt32] = []
        var carry: UInt32 = 0
        for limb in limbs {
            out.append(limb << shift | carry)
            carry = limb >> (32 - shift)
        }
        if carry != 0 { out.append(carry) }
        return out
    }

    func power(_ exponent: BigUInt, modulo m: BigUInt) -> BigUInt {
        var result = BigUInt(1) % m
        let base = self % m
        for i in (0..<exponent.bitWidth).reversed() {
            result = (result * result) % m
            if exponent.bit(i) { result = (result * base) % m }
        }
        return result
    }
}
