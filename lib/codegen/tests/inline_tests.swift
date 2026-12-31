// lib/codegen: the corners of the inliner. Each program runs with and without it, and the
// functions that are left in the object are the ones that should be.

func inlineTests(_ t: Tests) {
    t.section("inliner")
    typealias Build = (CgModule, (CgFunction) throws(CgError) -> Void) throws(CgError) -> Void
    /// `stay` must be in the object, `go` must not; both only count with the inliner.
    func check(_ name: String, stay: [String] = [], go: [String] = [], unused: [String] = [], _ build: Build) {
        for inline in [false, true] {
            var o = CgOptions(check: true)
            o.inline = inline
            let m = CgModule(o), p = TProgram(m)
            do throws(CgError) {
                try build(m) { f throws(CgError) in try cgVerify(f); p.know(f); try m.compile(f) }
                if let e = p.link() { t.check(false, "\(name), inline \(inline)", e); continue }
                for a in [0, 1, 2, 5] as [UInt64] { for b in [0, 3, 9] as [UInt64] {
                    let e = ttCompare(p, m.symbol("top"), TInput(a: a, b: b, c: 2.5), arena: [UInt8](repeating: 1, count: 64))
                    t.check(e == nil, "\(name) (\(a), \(b)), inline \(inline)", e ?? "")
                } }
                if !inline { continue }
                let left = m.inliner.dropped.map { m.symbols[Int($0)].name }
                for s in stay { t.check(!left.contains(s), "\(name): \(s) stays") }
                for s in go { t.check(left.contains(s), "\(name): \(s) goes") }
                t.check(m.inliner.unused.map { m.symbols[Int($0)].name } == unused, "\(name): what a linker may leave out")
            } catch { t.check(false, "\(name), inline \(inline)", error.message) }
        }
    }
    func function(_ m: CgModule, _ name: String, _ s: CgSignature) throws(CgError) -> CgFunction { try function(m, name, s, nil) }
    func function(_ m: CgModule, _ name: String, _ s: CgSignature, _ linkage: CgLinkage?) throws(CgError) -> CgFunction {
        let f = CgFunction(m)
        f.begin(symbol: m.symbol(name, linkage ?? .internal), sig: try m.signature(s))
        return f
    }
    let top = CgSignature(.c, [CgParam(.i64), CgParam(.i64), CgParam(.i64), CgParam(.f64)], [.i64])
    let one = CgSignature(.swallow, [CgParam(.i64)], [.i64])
    /// f(n) = n == 0 ? base : g(n - 1) + add
    func countdown(_ m: CgModule, _ name: String, _ callee: String, base: Int64, add: Int64) throws(CgError) -> CgFunction {
        let f = try function(m, name, one), zero = f.block(), more = f.block(), sig = try m.signature(one)
        f.br(f.icmp(.eq, f.arg(0), f.iconst(.i64, 0)), zero, [], more, [])
        f.start(zero); f.ret([f.iconst(.i64, base)])
        f.start(more); f.ret([f.bin(.add, f.call(m.symbol(callee, .internal), sig, [f.bin(.sub, f.arg(0), f.iconst(.i64, 1))]), f.iconst(.i64, add))])
        return f
    }
    /// Calls each of `names` with its second argument and adds the results up.
    func adder(_ m: CgModule, _ names: [String]) throws(CgError) -> CgFunction {
        let f = try function(m, "top", top, .external), sig = try m.signature(one)
        var sum = f.arg(2)
        for n in names { sum = f.bin(.add, sum, f.call(m.symbol(n, .internal), sig, [f.arg(1)])) }
        f.ret([sum])
        return f
    }

    // CgModule.unreached: the address of `f` passed to `g`, which is inlined.
    func ignored(_ name: String, _ want: [String], callee: (CgFunction) -> Void, caller: (CgFunction, Int32) -> Int32) {
        var o = CgOptions(check: true)
        o.inline = true
        let m = CgModule(o), two = CgSignature(.swallow, [CgParam(.i64), CgParam(.i64)], [.i64])
        do throws(CgError) {
            let f = try function(m, "f", one)
            f.ret([f.arg(0)]); try m.compile(f)
            let g = try function(m, "g", two)
            callee(g); try m.compile(g)
            let h = try function(m, "top", one, .external), a = h.symaddr(m.symbol("f", .internal))
            let r = h.call(m.symbol("g", .internal), try m.signature(two), [a, h.arg(0)])
            h.ret([h.bin(.add, r, caller(h, a))]); try m.compile(h)
            _ = try m.finish()
            t.check(m.inliner.dropped.contains(m.symbol("g", .internal)), "\(name): g is inlined")
            let got = m.unreached.map { m.symbols[Int($0.from)].name + " " + m.symbols[Int($0.to)].name }
            t.check(got == want, name, "\(got), want \(want)")
        } catch { t.check(false, name, error.message) }
    }
    ignored("an address that the inlined function doesn't use", ["top f"], callee: { $0.ret([$0.arg(1)]) }, caller: { f, _ in f.arg(0) })
    ignored("one that it does", [], callee: { $0.ret([$0.bin(.add, $0.arg(0), $0.arg(1))]) }, caller: { f, _ in f.arg(0) })
    ignored("one that the caller uses, too", [], callee: { $0.ret([$0.arg(1)]) }, caller: { _, a in a })

    check("a function that calls itself", stay: ["rec"]) { m, add throws(CgError) in
        try add(try countdown(m, "rec", "rec", base: 7, add: 3)); try add(try adder(m, ["rec"]))
    }
    check("one with an outside name", stay: ["shown"], go: ["hidden"], unused: ["shown"]) { m, add throws(CgError) in
        for (name, linkage) in [("shown", .external), ("hidden", .internal)] as [(String, CgLinkage)] {
            let f = try function(m, name, one, linkage)
            f.ret([f.bin(.add, f.arg(0), f.iconst(.i64, 5))]); try add(f)
        }
        try add(try adder(m, ["shown", "hidden"]))
    }
    check("two that call each other") { m, add throws(CgError) in
        try add(try countdown(m, "even", "odd", base: 1, add: 10)); try add(try countdown(m, "odd", "even", base: 2, add: 100))
        try add(try adder(m, ["even", "odd", "even"]))
    }
    check("three in a ring, the caller first") { m, add throws(CgError) in
        try add(try adder(m, ["r1", "r3"]))
        try add(try countdown(m, "r1", "r2", base: 1, add: 1)); try add(try countdown(m, "r2", "r3", base: 2, add: 20)); try add(try countdown(m, "r3", "r1", base: 3, add: 300))
    }

    /// Fills `words` of a slot from its argument, lets `use` add them up through a pointer.
    func filler(_ m: CgModule, _ name: String, words: Int, times: Int64) throws(CgError) -> CgFunction {
        let f = try function(m, name, one), a = f.slotaddr(f.slot(size: words * 8, align: 8))
        for k in 0..<4 { f.store(f.bin(.mul, f.arg(0), f.iconst(.i64, times + Int64(k))), a, Int64(8 * k)) }
        f.ret([f.call(m.symbol("use"), try m.signature(one), [a])])
        return f
    }
    func user(_ m: CgModule) throws(CgError) -> CgFunction {
        let f = try function(m, "use", one, .external)
        f.noInline = true
        var sum = f.load(.i64, f.arg(0))
        for k in 1..<4 { sum = f.bin(.add, f.bin(.mul, sum, f.iconst(.i64, 31)), f.load(.i64, f.arg(0), Int64(8 * k))) }
        // What it leaves there is nobody's.
        for k in 0..<4 { f.store(f.iconst(.i64, -1), f.arg(0), Int64(8 * k)) }
        f.ret([sum])
        return f
    }
    check("large slots", stay: ["big"], go: ["fits", "small"]) { m, add throws(CgError) in
        try add(try user(m)); try add(try filler(m, "big", words: 129, times: 3)); try add(try filler(m, "fits", words: 128, times: 5))
        try add(try filler(m, "small", words: 4, times: 11)); try add(try adder(m, ["big", "fits", "small"]))
    }
    // Slots of two callees in one place, over and over; and a value that lives on beside them.
    check("calls in a loop whose slots are shared", go: ["x", "y"]) { m, add throws(CgError) in
        try add(try user(m)); try add(try filler(m, "x", words: 6, times: 3)); try add(try filler(m, "y", words: 9, times: 5))
        let f = try function(m, "top", top, .external), sig = try m.signature(one)
        let keep = f.slotaddr(f.slot(size: 48, align: 8)), h = f.block(), i = f.param(h, .i64), sum = f.param(h, .i64), out = f.block()
        for k in 0..<4 { f.store(f.bin(.add, f.arg(2), f.iconst(.i64, Int64(k))), keep, Int64(8 * k)) }
        f.jump(h, [f.iconst(.i64, 0), f.arg(1)])
        f.start(h)
        let a = f.call(m.symbol("x", .internal), sig, [f.bin(.add, i, sum)]), b = f.call(m.symbol("y", .internal), sig, [a])
        let next = f.bin(.add, i, f.iconst(.i64, 1)), s = f.bin(.xor, f.bin(.add, a, b), f.load(.i64, keep, 8))
        f.br(f.icmp(.ult, next, f.iconst(.i64, 5)), h, [next, s], out, [])
        f.start(out); f.ret([f.bin(.add, s, f.call(m.symbol("use"), sig, [keep]))])
        try add(f)
    }

    // What has a place or a meaning of its own stays a function.
    check("sections, noInline, weak ones, addresses", stay: ["placed", "never", "weak", "known"], go: ["plain"]) { m, add throws(CgError) in
        for (n, l) in [("placed", CgLinkage.internal), ("never", .internal), ("weak", .weak), ("known", .internal), ("plain", .internal)] {
            let f = try function(m, n, one, l)
            if n == "placed" { f.section = ".text.special" }
            if n == "never" { f.noInline = true }
            f.ret([f.bin(.add, f.bin(.mul, f.arg(0), f.iconst(.i64, 6)), f.iconst(.i64, Int64(n.utf8.count)))])
            try add(f)
        }
        let f = try function(m, "top", top, .external), sig = try m.signature(one)
        var sum = f.call(indirect: f.symaddr(m.symbol("known", .internal)), sig, [f.arg(2)])
        for n in ["placed", "never", "weak", "known", "plain"] { sum = f.bin(.add, sum, f.call(m.symbol(n, .internal), sig, [f.arg(1)])) }
        f.ret([sum])
        try add(f)
    }
    // Into a function without SSE registers only what has none either; the other way is fine.
    check("functions without SSE", stay: ["sse"], go: ["plain", "early"]) { m, add throws(CgError) in
        let g = try function(m, "sse", one), s = g.slotaddr(g.slot(size: 32, align: 16))
        g.store(g.vzero(), s); g.store(g.arg(0), s, 16); g.ret([g.bin(.add, g.load(.i64, s), g.load(.i64, s, 16))])
        try add(g)
        let p = try function(m, "plain", one); p.noSSE = true; p.ret([p.bin(.mul, p.arg(0), p.iconst(.i64, 9))])
        try add(p)
        let e = try function(m, "early", one), sig = try m.signature(one); e.noSSE = true
        e.ret([e.bin(.add, e.call(m.symbol("sse", .internal), sig, [e.arg(0)]), e.call(m.symbol("plain", .internal), sig, [e.arg(0)]))])
        try add(e)
        try add(try adder(m, ["early"]))
    }
    // Errors: one that always throws, one that never does, one that may.
    check("errors of what is inlined", go: ["always", "never", "maybe"]) { m, add throws(CgError) in
        let s = CgSignature(.swallow, [CgParam(.i64)], [.i64], canThrow: true), sig = try m.signature(s)
        for n in ["always", "never", "maybe"] {
            let f = try function(m, n, s), v = f.bin(.add, f.arg(0), f.iconst(.i64, 40))
            f.ret([v], threw: n == "never" ? f.iconst(.i1, 0) : n == "always" ? f.iconst(.i1, 1) : f.icmp(.eq, f.bin(.and, f.arg(0), f.iconst(.i64, 1)), f.iconst(.i64, 1)))
            try add(f)
        }
        let f = try function(m, "top", top, .external)
        var sum = f.arg(2)
        for (k, n) in ["always", "never", "maybe"].enumerated() {
            let r = f.call(m.symbol(n, .internal), sig, [f.arg(1)]), bad = f.block(), good = f.block(), end = f.block(), v = f.param(end, .i64)
            f.br(r + 1, bad, [], good, [])
            f.start(bad); f.jump(end, [f.bin(.mul, r, f.iconst(.i64, Int64(100 * (k + 1))))])
            f.start(good); f.jump(end, [r])
            f.start(end); sum = f.bin(.add, sum, v)
        }
        f.ret([sum])
        try add(f)
    }
    // One that doesn't come back.
    check("a call that doesn't return") { m, add throws(CgError) in
        let g = try function(m, "stop", one); g.trap()
        try add(g)
        let f = try function(m, "top", top, .external), bad = f.block(), good = f.block()
        f.br(f.icmp(.eq, f.arg(1), f.iconst(.i64, 77)), bad, [], good, [])
        f.start(bad); f.ret([f.call(m.symbol("stop", .internal), try m.signature(one), [f.arg(1)])])
        f.start(good); f.ret([f.arg(2)])
        try add(f)
    }
}
