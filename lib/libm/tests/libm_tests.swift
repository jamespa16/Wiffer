// libwiffer's fma, fmaf and fmod (user/libwiffer/libm.swift, compiled here through lib/libm/SRCS)
// against the host's: `addingProduct` is one instruction on arm64 and on an x86_64 that has it,
// `truncatingRemainder` calls the host's fmod.

/// Written so that the compiler can't work it out before the test runs.
@inline(never) private func hardware(_ x: Double, _ y: Double, _ z: Double) -> Double { z.addingProduct(x, y) }
@inline(never) private func hardware(_ x: Float, _ y: Float, _ z: Float) -> Float { z.addingProduct(x, y) }

@inline(never) private func hostRemainder(_ x: Double, _ y: Double) -> Double { x.truncatingRemainder(dividingBy: y) }

private struct FMACheck {
    var done = 0, wrong = 0, first = "", rounded = 0
    mutating func add(_ x: Double, _ y: Double, _ z: Double) {
        let got = wifferFMA(x, y, z), want = hardware(x, y, z)
        done += 1
        if want.bitPattern != (x * y + z).bitPattern { rounded += 1 }
        if got.bitPattern == want.bitPattern || got.isNaN && want.isNaN { return }
        wrong += 1
        if first.isEmpty { first = "\(x) * \(y) + \(z): \(got), not \(want); bits \(x.bitPattern) \(y.bitPattern) \(z.bitPattern)" }
    }
    mutating func add(_ x: Float, _ y: Float, _ z: Float) {
        let got = wifferFMAf(x, y, z), want = hardware(x, y, z)
        done += 1
        if want.bitPattern != Float(Double(x) * Double(y) + Double(z)).bitPattern { rounded += 1 }
        if got.bitPattern == want.bitPattern || got.isNaN && want.isNaN { return }
        wrong += 1
        if first.isEmpty { first = "\(x) * \(y) + \(z): \(got), not \(want); bits \(x.bitPattern) \(y.bitPattern) \(z.bitPattern)" }
    }
    /// `rounded`: how many come out otherwise with a second rounding. Some have to, or the inputs test nothing.
    func report(_ t: Tests, _ name: String) {
        t.check(wrong == 0, name, "\(wrong) of \(done); \(first)")
        t.check(rounded > 0, name + ": some need one rounding")
        print("libm: \(name): \(done), of which \(rounded) need one rounding")
    }
}

func libTests(_ t: Tests) {
    var random = TestRandom(seed: 0x6C69_626D)
    func sign() -> UInt64 { random.next() & 1 << 63 }
    /// A number with this exponent (of the format's field), with many bits set or few.
    func double(_ field: Int) -> Double {
        var fraction = random.next() & 0xF_FFFF_FFFF_FFFF
        switch random.below(4) {
        case 0: fraction = 0xF_8000_0000_0000 << UInt64(random.below(5)) & 0xF_FFFF_FFFF_FFFF
        case 1: fraction = 1 << UInt64(random.below(52)) | 1 << UInt64(random.below(52))
        case 2: fraction = 0xF_FFFF_FFFF_FFFF - UInt64(random.below(4))
        default: break
        }
        return Double(bitPattern: sign() | UInt64(min(max(field, 0), 2046)) << 52 | fraction)
    }

    t.section("fma: edges")
    let least = Double.leastNonzeroMagnitude, normal = Double.leastNormalMagnitude, largest = Double.greatestFiniteMagnitude
    var edges: [Double] = [0, 1, 0.5, 2, 3, 1.5, 1 + Double.ulpOfOne, 1 - Double.ulpOfOne / 2, least, 2 * least, 3 * least, normal - least, normal, normal + least,
                           largest, largest / 2, 0x1p-537, 0x1.8p-538, 0x1p-52, 0x1p-53, 0x1p-54, 0x1.0000000000001p-53, 0x1p511, 0x1p512, 0x1.fffffffffffffp-1, 0x1p53, 0x1p970, 0.1, .infinity]
    edges += edges.map { -$0 } + [.nan, .signalingNaN]
    var all = FMACheck()
    for x in edges { for y in edges { for z in edges { all.add(x, y, z) } } }
    all.report(t, "fma of edges")
    let e: Double = 0x1p-30
    t.equal(wifferFMA(1 + e, 1 - e, -1), -0x1p-60, "what a product alone loses")
    t.check(wifferFMA(-1, 0, 0).sign == .plus && wifferFMA(-1, 0, -0.0).sign == .minus && wifferFMA(3, 5, -15).sign == .plus, "signs of 0")

    t.section("fma: random")
    var bits = FMACheck(), near = FMACheck(), cancelled = FMACheck(), small = FMACheck(), large = FMACheck()
    for _ in 0..<2_000_000 {
        bits.add(Double(bitPattern: random.next()), Double(bitPattern: random.next()), Double(bitPattern: random.next()))
        // `z` from far below the product to far above it.
        let a = 700 + random.below(600), b = 700 + random.below(600)
        near.add(double(a), double(b), double(a + b - 1023 + random.below(240) - 120))
        // And next to it, with the other sign.
        let x = double(a), y = double(b), p = x * y
        cancelled.add(x, y, Double(bitPattern: (-p).bitPattern &+ UInt64(random.below(9)) &- 4))
        // Results on both sides of the smallest normal number, and at the largest.
        let c = random.below(1100)
        small.add(double(c), double(1023 - c + random.below(120) - 60), double(random.below(60)))
        let d = 1023 + random.below(1000)
        large.add(double(d), double(2046 + 1023 - d - random.below(3)), double(2046 - random.below(56)))
    }
    bits.report(t, "fma of any bits")
    near.report(t, "fma of a near sum")
    cancelled.report(t, "fma of a difference")
    small.report(t, "fma of small numbers")
    large.report(t, "fma of large numbers")

    t.section("fmaf")
    func float(_ field: Int) -> Float {
        var fraction = UInt32(truncatingIfNeeded: random.next()) & 0x7F_FFFF
        switch random.below(3) {
        case 0: fraction = 1 << UInt32(random.below(23)) | 1 << UInt32(random.below(23))
        case 1: fraction = 0x7F_FFFF - UInt32(random.below(4))
        default: break
        }
        return Float(bitPattern: UInt32(random.below(2)) << 31 | UInt32(min(max(field, 0), 254)) << 23 | fraction)
    }
    let leastf = Float.leastNonzeroMagnitude, normalf = Float.leastNormalMagnitude, largestf = Float.greatestFiniteMagnitude
    var edgesf: [Float] = [0, 1, 0.5, 2, 3, 1.5, 1 + Float.ulpOfOne, 1 - Float.ulpOfOne / 2, leastf, 2 * leastf, 3 * leastf, normalf - leastf, normalf, normalf + leastf, largestf, largestf / 2,
                           0x1p-75, 0x1.8p-75, 0x1p-23, 0x1p-24, 0x1p-25, 0x1.000002p-24, 0x1p-12, 0x1p63, 0x1p64, 0x1p104, 0x1p24, 0.1, .infinity]
    edgesf += edgesf.map { -$0 } + [.nan, .signalingNaN]
    var allf = FMACheck(), bitsf = FMACheck(), nearf = FMACheck(), smallf = FMACheck()
    for x in edgesf { for y in edgesf { for z in edgesf { allf.add(x, y, z) } } }
    for _ in 0..<2_000_000 {
        let r = random.next()
        bitsf.add(Float(bitPattern: UInt32(truncatingIfNeeded: r)), Float(bitPattern: UInt32(r >> 32)), Float(bitPattern: UInt32(truncatingIfNeeded: random.next())))
        let a = 80 + random.below(90), b = 80 + random.below(90)
        nearf.add(float(a), float(b), float(a + b - 127 + random.below(120) - 60))
        let c = random.below(140)
        smallf.add(float(c), float(127 - c + random.below(60) - 30), float(random.below(30)))
    }
    allf.report(t, "fmaf of edges")
    bitsf.report(t, "fmaf of any bits")
    nearf.report(t, "fmaf of a near sum")
    smallf.report(t, "fmaf of small numbers")

    t.section("fmod")
    var done = 0, wrong = 0, first = "", large2 = 0
    func remainder(_ x: Double, _ y: Double) {
        let got = wifferFmod(x, y), want = hostRemainder(x, y)
        done += 1
        if (x / y).magnitude >= 0x1p52, x.isFinite, y != 0, want != 0 { large2 += 1 }
        if got.bitPattern == want.bitPattern || got.isNaN && want.isNaN { return }
        wrong += 1
        if first.isEmpty { first = "\(x) % \(y): \(got), not \(want); bits \(x.bitPattern) \(y.bitPattern)" }
    }
    for x in edges { for y in edges { remainder(x, y) } }
    for x in edgesf { for y in edgesf { remainder(Double(x), Double(y)) } }
    for _ in 0..<1_000_000 {
        remainder(Double(bitPattern: random.next()), Double(bitPattern: random.next()))
        // Quotients from under 1 to 2^120, multiples and next to them, and subnormal numbers.
        let a = 700 + random.below(600), x = double(a), y = double(a - random.below(120))
        remainder(x, y)
        remainder(Double(bitPattern: (y * Double(random.below(1 << 30))).bitPattern &+ UInt64(random.below(3)) &- 1), y)
        remainder(double(random.below(60)), double(random.below(4)))
    }
    t.check(wrong == 0, "fmod", "\(wrong) of \(done); \(first)")
    t.check(large2 > 0, "fmod: some quotients have more bits than a number")
    print("libm: fmod: \(done), of which \(large2) with a quotient over 2^52")
}
