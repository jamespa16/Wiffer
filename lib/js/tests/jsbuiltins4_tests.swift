// Host tests for the rest of Phase 9E: mapped arguments objects, BigInt
// (arithmetic vectors, operators, conversions, typed arrays), a BigInt
// fuzz against fixed reference vectors, Intl, and structuredClone. Every
// script case runs again under gcEveryAllocation.

let jsBuiltins4ArgumentsCases: [(String, String)] = [
    ("function f(a) { arguments[0] = 9; return a } f(1)", "9"),
    ("function f(a) { a = 7; return arguments[0] } f(1)", "7"),
    ("function f(a, b) { b = 5; return arguments.length + ',' + arguments[1] } f(1)", "1,undefined"),
    ("function f(a, b) { arguments[1] = 5; return b } f(1)", "undefined"),
    ("function f(a, b) { arguments[1] = 5; return b } f(1, 2)", "5"),
    ("function f(a) { 'use strict'; arguments[0] = 9; return a } f(1)", "1"),
    ("function f(a = 0) { arguments[0] = 9; return a } f(1)", "1"),
    ("function f(a) { delete arguments[0]; arguments[0] = 9; return a } f(1)", "1"),
    ("function f(a) { Object.defineProperty(arguments, '0', {value: 3}); return a } f(1)", "3"),
    ("function f(a) { Object.defineProperty(arguments, '0', {writable: false}); a = 4; return arguments[0] } f(1)", "1"),
    ("function f(a) { Object.defineProperty(arguments, '0', {value: 8, writable: false}); a = 4; return arguments[0] + ',' + a } f(1)", "8,4"),
    ("function f(a) { Object.defineProperty(arguments, '0', {get() { return 5 }}); a = 4; return arguments[0] } f(1)", "5"),
    ("function f(a) { var d = Object.getOwnPropertyDescriptor(arguments, '0'); a = 2; return d.value + ',' + Object.getOwnPropertyDescriptor(arguments, '0').value } f(1)", "1,2"),
    ("function f(a) { return function () { a = 6; return arguments[0] }() } f(1)", "undefined"),
    ("function f(a) { var g = function () { a = 6 }; g(); return arguments[0] } f(1)", "6"),
    ("function f(a, a2) { return Object.keys(arguments).join() } f(1, 2)", "0,1"),
    ("function f(a, a) { a = 3; return arguments[0] + ',' + arguments[1] } f(1, 2)", "1,3"),
    ("function f(a) { arguments.length = 0; a = 5; return arguments[0] } f(1)", "5"),
    ("function f(a) { var args = arguments; return (function () { args[0] = 'x'; return a })() } f(1)", "x"),
    ("function f(a) { eval('a = 11'); return arguments[0] } f(1)", "11"),
    ("function f(a) { arguments[0] = 2; return Object.getOwnPropertyDescriptor(arguments, '0').value } f(1)", "2"),
    ("function f(a) { Object.freeze(arguments); a = 5; return arguments[0] } f(1)", "1"),
    ("function f(a) { return Object.prototype.toString.call(arguments) } f(1)", "[object Arguments]"),
    ("function f(a, b) { arguments[0] = 3; return [...arguments].join() } f(1, 2)", "3,2"),
    ("function f(a, b, c) { a = 1; return arguments.length + ',' + arguments[2] } f(5)", "1,undefined"),
    ("function* g(a) { arguments[0] = 4; yield a } g(1).next().value", "4"),
    ("var o = { m(a) { a = 3; return arguments[0] } }; o.m(1)", "3"),
    ("function f(a) { return (() => { arguments[0] = 5; return a })() } f(1)", "5"),
    ("function f(a) { 'use strict'; a = 3; return arguments[0] } f(1)", "1"),
]

func jsBuiltins4Tests(_ t: Tests) {
    if let path = jsTest262Env("WIFFER_JS_EVAL4"), let src = hostReadFile(path) {
        let rt = JSRuntime()
        rt.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
        let realm = rt.makeRealm()
        print("WIFFER_JS_EVAL4: " + realm.evaluateToString(String(decoding: src, as: UTF8.self)))
    }
    jsBuiltins4Scripts(t, stress: false)
    jsBuiltins4Vectors(t, stress: false)
    jsBuiltins4Scripts(t, stress: true)
    jsBuiltins4Vectors(t, stress: true)
}

/// Reference vectors computed by Python (tools/gen_bigint_vectors.py): every
/// line is "op a b expected". Under gcEveryAllocation a sample runs.
func jsBuiltins4Vectors(_ t: Tests, stress: Bool) {
    t.section(stress ? "BigInt vectors (gcEveryAllocation sample)" : "BigInt vectors")
    let realm = JSRuntime(limits: JSLimits()).makeRealm()
    realm.heap.gcEveryAllocation = stress
    let v = realm.heap.newString(jsBigIntVectors)
    realm.defineValue(realm.global, "V", v, [])
    let script = """
        var lines = V.split("\\n"), bad = [], n = 0, step = \(stress ? 40 : 1);
        for (var li = 0; li < lines.length; li += step) {
            var l = lines[li], p = l.split(" "), op = p[0], a = BigInt(p[1]), want = p[3], got;
            switch (op) {
            case "+": got = String(a + BigInt(p[2])); break;
            case "-": got = String(a - BigInt(p[2])); break;
            case "*": got = String(a * BigInt(p[2])); break;
            case "/": got = String(a / BigInt(p[2])); break;
            case "%": got = String(a % BigInt(p[2])); break;
            case "&": got = String(a & BigInt(p[2])); break;
            case "|": got = String(a | BigInt(p[2])); break;
            case "^": got = String(a ^ BigInt(p[2])); break;
            case "<<": got = String(a << BigInt(p[2])); break;
            case ">>": got = String(a >> BigInt(p[2])); break;
            case "**": got = String(a ** BigInt(p[2])); break;
            case "~": got = String(~a); break;
            case "neg": got = String(-a); break;
            case "str": got = a.toString(Number(p[2])); break;
            case "asU": got = String(BigInt.asUintN(Number(p[2]), a)); break;
            case "asI": got = String(BigInt.asIntN(Number(p[2]), a)); break;
            case "num": got = String(Number(a) === Number(want)); want = "true"; break;
            }
            n++;
            if (got !== want && bad.length < 5) bad.push(l.length > 80 ? l.slice(0, 80) + "..." : l);
        }
        bad.length + ":" + bad.join(" | ") + ":" + (n > 100)
        """
    t.equal(realm.evaluateToString(script), "0::true", "BigInt vectors vs Python")
}

func jsBuiltins4Scripts(_ t: Tests, stress: Bool) {
    t.section(stress ? "9E tail scripts (gcEveryAllocation)" : "9E tail scripts")
    let rt = JSRuntime(limits: JSLimits())
    rt.intlDataLoader = { hostReadFile("rootfs/share/intl.dat") }
    var all = jsBuiltins4ArgumentsCases
    all += jsBuiltins4BigIntCases
    all += jsBuiltins4IntlCases
    all += jsT5Cases
    for (src, want) in all {
        let realm = rt.makeRealm()
        realm.heap.gcEveryAllocation = stress
        t.equal(realm.evaluateToString(src), want, src)
    }
}

/// T5 (JS_ROADMAP): iterator helpers, RegExp additions and the small built-ins.
let jsT5Cases: [(String, String)] = [
    ("[1,2,3,4].values().map(x => x * 2).filter(x => x > 2).take(2).toArray().join()", "4,6"),
    ("[1,2,3].values().drop(1).flatMap(x => [x, x]).toArray().join()", "2,2,3,3"),
    ("[1,2,3].values().reduce((a, b) => a + b) + ',' + [1,2].values().some(x => x > 1)", "6,true"),
    ("Iterator.from({ next() { return { done: true } } }).toArray().length", "0"),
    ("Iterator.concat([1], [2, 3]).toArray().join()", "1,2,3"),
    ("JSON.stringify(Iterator.zip([[1, 2], [3]], { mode: 'longest', padding: [0, 9] }).toArray())", "[[1,3],[2,9]]"),
    ("JSON.stringify(Iterator.zipKeyed({ a: [1, 2], b: [3, 4] }).toArray())", "[{\"a\":1,\"b\":3},{\"a\":2,\"b\":4}]"),
    ("/a(?i:b)c/.test('aBc') + ',' + /a(?i:b)c/.test('abC')", "true,false"),
    ("/(?<x>a)|(?<x>b)/.exec('b').groups.x + /(?:(?<x>a)|(?<x>b))\\k<x>/.test('bb')", "btrue"),
    ("RegExp.escape('a.b*c')", "\\x61\\.b\\*c"),
    ("/(\\d)(\\d)/.exec('x12y'); RegExp.$2 + RegExp.lastMatch + RegExp.leftContext + RegExp['$\\'']", "212xy"),
    ("/^\\p{RGI_Emoji}+$/v.test('\\u{1F468}\\u200D\\u{1F469}\\u200D\\u{1F467}\\u{1F600}')", "true"),
    ("Error.isError(new TypeError()) + ',' + Error.isError({})", "true,false"),
    ("Math.sumPrecise([1e20, 0.1, -1e20]) + ',' + Object.is(Math.sumPrecise([]), -0) + ',' + Math.sumPrecise([1e308, 1e308])", "0.1,true,Infinity"),
    ("JSON.parse('[1.0]', (k, v, c) => k === '0' ? c.source : v)[0] + JSON.stringify({ a: JSON.rawJSON('1e1000') })", "1.0{\"a\":1e1000}"),
    ("new Uint8Array([72, 105]).toBase64() + Uint8Array.fromHex('ff00').join()", "SGk=255,0"),
    ("var m = new Map(); m.getOrInsert('a', 1) + m.getOrInsertComputed('b', k => k + 2) + m.size", "1b22"),
    ("var b = new ArrayBuffer(2).transferToImmutable(); new Uint8Array(b)[0] = 5; b.immutable + ',' + new Uint8Array(b)[0]", "true,0"),
    ("class A { constructor(o) { return o } }; class B extends A { #x = 1 }; try { new B(Object.preventExtensions({})) } catch (e) { e.name }", "TypeError"),
]
