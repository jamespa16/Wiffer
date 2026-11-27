// T10: proper tail calls (JS_ROADMAP.md). Scripts checked plain and under
// gcEveryAllocation, with JSLimits.small (a 500-frame call depth: every
// 100 000-deep tail recursion here would overflow it without TCO), as 9J
// gc-stress fuzz seeds, plus the disassembly and cross-realm cases.

/// Strict scripts (each starts with "use strict") and their results.
let jsTailCallCases: [(String, String)] = [
    // Every tail position of HasCallInTailPosition.
    ("'use strict'; function f(n) { return n === 0 ? 'done' : f(n - 1) } f(100000)", "done"),
    ("'use strict'; function f(n, a) { if (n === 0) return a; return f(n - 1, a + 1) } f(100000, 0) === 100000 ? 'acc' : 'bad'", "acc"),
    ("'use strict'; function f(n) { if (n === 0) return 'x'; { let y = n; return f(y - 1) } } f(100000)", "x"),
    ("'use strict'; function f(n) { return n === 0 || f(n - 1) } f(100000)", "true"),
    ("'use strict'; function f(n) { return n !== 0 && f(n - 1) } f(100000)", "false"),
    ("'use strict'; function f(n) { return n === 0 ? 'q' : (null ?? f(n - 1)) } f(100000)", "q"),
    ("'use strict'; function f(n) { return n === 0 ? 'c' : (0, f(n - 1)) } f(100000)", "c"),
    ("'use strict'; function f(n) { switch (n) { case 0: return 's'; default: return f(n - 1) } } f(100000)", "s"),
    ("'use strict'; function f(n) { if (n === 0) return 't'; try { } finally { return f(n - 1) } } f(100000)", "t"),
    ("'use strict'; function f(n) { if (n === 0) return 'k'; try { throw 1 } catch (e) { return f(n - 1) } } f(100000)", "k"),
    ("'use strict'; function f(n) { if (n === 0) return 'w'; while (true) { return f(n - 1) } } f(100000)", "w"),
    ("'use strict'; function f(n) { if (n === 0) return 'i'; for (var k in {a: 1}) return f(n - 1) } f(100000)", "i"),
    ("'use strict'; function f(n) { if (n === 0) return 'l'; L: { return f(n - 1) } } f(100000)", "l"),
    ("'use strict'; var f = n => n === 0 ? 'arrow' : f(n - 1); f(100000)", "arrow"),
    ("'use strict'; function f(n) { return n === 0 ? 'opt' : f?.(n - 1) } f(100000)", "opt"),
    ("'use strict'; function f(s, n) { return n === 0 ? 'tag' : f`${n - 1}` } f(null, 100000)", "tag"),
    ("'use strict'; function f(n) { return n === 0 ? 'spread' : f(...[n - 1]) } f(100000)", "spread"),
    ("'use strict'; var o = {m(n) { return n === 0 ? this.v : this.m(n - 1) }, v: 'method'}; o.m(100000)", "method"),
    // Mutual recursion, bound functions, call and apply.
    ("'use strict'; function a(n) { return n === 0 ? 'a' : b(n - 1) } function b(n) { return n === 0 ? 'b' : a(n - 1) } a(100001)", "b"),
    ("'use strict'; function f(n) { return n === 0 ? 'bound' : g(n - 1) } var g = f.bind(null); f(100000)", "bound"),
    ("'use strict'; function f(n) { return n === 0 ? this : f.call('c', n - 1) } f(100000)", "c"),
    ("'use strict'; function f(n) { return n === 0 ? this : f.apply('p', [n - 1]) } f(100000)", "p"),
    // eval named eval but not %eval%: an ordinary call, in tail position.
    ("(function () { var eval = function (n) { 'use strict'; return n === 0 ? 'ev' : eval(n - 1) }; return eval(100000) })()", "ev"),
    // Not tail calls: the call depth limit still applies.
    ("'use strict'; function f(n) { return n === 0 ? 0 : 1 + f(n - 1) } try { f(100000) } catch (e) { e.name }", "RangeError"),
    ("'use strict'; function f(n) { if (n === 0) return 0; try { return f(n - 1) } catch (e) { return e.name } } f(100000)", "RangeError"),
    ("'use strict'; function f(n) { if (n === 0) return 0; try { return f(n - 1) } finally { } } try { f(100000) } catch (e) { e.name }", "RangeError"),
    ("'use strict'; function f(n) { if (n === 0) return 0; for (var x of [1]) return f(n - 1) } try { f(100000) } catch (e) { e.name }", "RangeError"),
    ("'use strict'; function f(n) { if (n === 0) return 0; return (f(n - 1)) + 0 } try { f(100000) } catch (e) { e.name }", "RangeError"),
    ("function f(n) { return n === 0 ? 0 : f(n - 1) } try { f(100000) } catch (e) { e.name }", "RangeError"),
    ("'use strict'; async function f(n) { return n } var r; f(1).then(v => r = v); 'async'", "async"),
    ("'use strict'; function* g(n) { return n === 0 ? 'gen' : g(n - 1).next().value } g(3).next().value", "gen"),
    // The callee still gets its own this, arguments, rest, new.target, frame mode.
    ("'use strict'; function f(n) { if (n === 0) return [arguments.length, arguments[2]].join(); return f(n - 1, 'x', 'y') } f(1000)", "3,y"),
    ("'use strict'; function f(n, ...r) { return n === 0 ? r.join('') : f(n - 1, ...r, n % 10) } f(5)", "54321"),
    ("'use strict'; function f() { return typeof new.target } function g() { return f() } new g() instanceof g", "true"),
    ("'use strict'; function C() { return mk() } function mk() { return {x: 7} } new C().x", "7"),
    ("'use strict'; var o = { get g() { return id(5) }, set s(v) { return id(v) } }; function id(x) { return x } [o.g, o.s = 6].join()", "5,6"),
    ("'use strict'; var o = { get m() { return mk() } }; function mk() { return () => 'gfc' } o.m()", "gfc"),
    ("'use strict'; class A { m(n) { return n === 0 ? 'cls' : this.m(n - 1) } } new A().m(100000)", "cls"),
    ("'use strict'; class A { constructor() { return mk() } } function mk() { return {y: 1} } new A().y", "1"),
    ("'use strict'; class A {} class B extends A { constructor() { super(); return mk(this) } } function mk(t) { return t } new B() instanceof B", "true"),
    // Callees that are not compiled functions: an ordinary call, then return.
    ("'use strict'; function f(n) { return Math.max(n, 3) } [f(1), [1, 5].map(x => f(x)).join()].join()", "3,3,5"),
    ("'use strict'; var p = new Proxy(function (n) { return n * 2 }, {}); function f(n) { return p(n) } f(21)", "42"),
    ("'use strict'; function f() { return undefined() } try { f() } catch (e) { e.name }", "TypeError"),
    ("'use strict'; class K {} function f() { return K() } try { f() } catch (e) { e.name }", "TypeError"),
    // Error stacks show the frames that remain.
    ("'use strict'; function f(n) { if (n === 0) throw new Error('x'); return f(n - 1) } function g() { try { f(5) } catch (e) { return e.stack.split('\\n').length } } g()", "4"),
    ("'use strict'; function f(n) { return n === 0 ? new Error('e').stack.split('\\n').length : f(n - 1) } f(5000)", "3"),
]

func jsTailCallTests(_ t: Tests) {
    t.section("T10 tail calls")
    let rt = JSRuntime(limits: JSLimits.small)
    for stress in [false, true] {
        for (src, want) in jsTailCallCases {
            // Under GC stress, the deep recursions run 2 000 deep (still four
            // times the small call depth).
            let s = stress ? jsTailCallShallow(src) : src
            let realm = rt.makeRealm()
            realm.heap.gcEveryAllocation = stress
            t.equal(realm.evaluateToString(s), want, (stress ? "[gc] " : "") + s)
        }
    }
    // The compiler marks tail positions, and demotes them inside a handler.
    let realm = JSRuntime().makeRealm()
    for (src, tail, plain) in [("'use strict'; function f(a) { return a(1) }", 1, 0),
                               ("function f(a) { return a(1) }", 0, 1),
                               ("'use strict'; function f(a) { try { return a(1) } catch (e) {} }", 0, 1),
                               ("'use strict'; function f(a) { return a(1) + a(2) }", 0, 2),
                               ("'use strict'; function f(a) { return a ? a(1) : a(2) }", 2, 0),
                               ("'use strict'; function* f(a) { return a(1) }", 0, 1),
                               ("'use strict'; async function f(a) { return a(1) }", 0, 1)] {
        guard let a = try? jsParse(Array(src.utf8)) else { t.check(false, "parse " + src); continue }
        let source = JSScriptSource(name: "tc.js", source: a.source)
        do throws(JSCompileError) {
            let code = try JSCompiler.compileScript(a, realm: realm, source: source)
            let text = jsDisassemble(code, heap: realm.heap, codes: { realm.code(ofCodeObject: $0) })
            t.equal(jsCountWord(text, "tailCall"), tail, "tailCall ops: " + src)
            t.equal(jsCountWord(text, "call"), plain, "call ops: " + src)
        } catch { t.check(false, "compile " + src) }
    }
    // An endless tail recursion never hits the call depth: the interrupt
    // budget (counted at each tail call too) stops it.
    let irt = JSRuntime(limits: JSLimits.small)
    var checks = 0
    irt.interruptHandler = { _ in checks += 1; return checks > 20 }
    let ir = irt.makeRealm()
    if case .terminated(let why) = ir.evaluate(source: "'use strict'; function f(n) { return f(n + 1) } f(0)") {
        t.check(why == .interrupted, "endless tail recursion: interrupt reason")
    } else { t.check(false, "endless tail recursion is interrupted") }
    checks = -1_000_000
    t.equal(ir.evaluateToString("'use strict'; function g(n) { return n === 0 ? 'after' : g(n - 1) } g(10)"), "after",
            "realm usable after an interrupted tail recursion")
    // Cross-realm: a tail call into another realm's function runs there, and
    // the frame it replaced hands the caller's realm back on return.
    let r2 = JSRuntime().makeRealm()
    let id: Int
    do throws(JSThrow) { id = try r2.createRealm() } catch { t.check(false, "createRealm"); return }
    let g = r2.heap.retain(r2.global(ofRealm: id))
    r2.defineGlobal("other", r2.heap.persistent[g.slot])
    r2.heap.release(g)
    t.equal(r2.evaluateToString("'use strict'; var oe = other.eval('(function (n) { \"use strict\"; return [n, Object.getPrototypeOf([]) === this.Array.prototype].join() })'); function f(n) { return n === 0 ? oe.call(other, 'in') : f(n - 1) } [f(100000), Object.getPrototypeOf([]) === Array.prototype].join()"),
            "in,true,true", "cross-realm tail call: callee in its realm, caller's realm back after")
    t.equal(r2.evaluateToString("'use strict'; var ping = other.eval('(function ping(n, pong) { \"use strict\"; return n === 0 ? new Error(\"x\") : pong(n - 1, ping) })'); function pong(n, ping) { return n === 0 ? new Error('y') : ping(n - 1, pong) } var e1 = ping(100001, pong), e2 = ping(100000, pong); [e1 instanceof Error, e2 instanceof other.Error, [] instanceof Array].join()"),
            "true,true,true", "cross-realm mutual tail recursion")
    t.equal(r2.evaluateToString("'use strict'; var thrower = other.eval('(function () { \"use strict\"; return [].x.y })'); function f() { return thrower() } try { f() } catch (e) { [e instanceof other.TypeError, [] instanceof Array].join() }"),
            "true,true", "an error thrown by a cross-realm tail callee")
}

/// Shrink the 100000-deep recursions to 2000 (and 100001 to 2001).
func jsTailCallShallow(_ s: String) -> String {
    let b = Array(s.utf8), pat = Array("10000".utf8), rep = Array("200".utf8)
    var out: [UInt8] = []
    var i = 0
    while i < b.count {
        if i + pat.count <= b.count && Array(b[i..<(i + pat.count)]) == pat {
            out += rep
            i += pat.count
        } else {
            out.append(b[i])
            i += 1
        }
    }
    return String(decoding: out, as: UTF8.self)
}

/// Occurrences of `w` as a whole disassembly word (an opcode name).
func jsCountWord(_ text: String, _ w: String) -> Int {
    var n = 0
    for line in text.split(separator: "\n") {
        for word in line.split(separator: " ") where word == w { n += 1 }
    }
    return n
}
