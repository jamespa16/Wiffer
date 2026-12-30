#!/usr/bin/env python3
"""Every value where every type is wanted, and every pair of values, in many places: does
Swallow refuse what swiftc refuses, and are the typed trees of the rest the same?

  pairs.py FORM...             compares those forms, one line for each statement that differs
  pairs.py --write FORM OUT    writes a form's program, one function a line
  pairs.py --list              the forms: a0-a35 (calls whose parameters depend on each other), 0-15, c0-c15 (optional chains), 20-39 (pairs), t0-t9
                               (every type where every other one is wanted), v0-v5 (what is
                               done with one value of a type), p0-p5 (patterns) and r0, r1, ... (expressions
                               put together at random, as many as you like), s0, s1, ... (statements)
                               and k0, k1, ... (values that decide a type together, with a closure)
                               and o0, o1, ... (overloaded functions with a closure)

Nothing in it differs between two runs: a form's number is its seed. After compare.sh build and a run
of compare.sh x:... (for build/oracle/Swift.usrs); FACTS=another binary. About a minute and
250 MB for a form. `silent` is what only swiftc refuses, `ours` what only Swallow does.
"""
import argparse
import os
import random
import re
import subprocess
import sys
import tempfile

import oracle

PRELUDE = '''protocol P { var p: Int { get } }
protocol Q: P { var q: Int { get } }
protocol W<E> { associatedtype E; var e: E { get } }
class A: Hashable { init() {}; static func == (a: A, b: A) -> Bool { a === b }; func hash(into h: inout Hasher) {} }
class B: A, P { var p: Int { 1 } }
final class C: B, Q { var q: Int { 2 } }
struct S: Q, W, Equatable { var p = 1; var q = 2; var e: Int { 1 } }
struct G<T> { var t: T }
extension G: P where T: P { var p: Int { t.p } }
enum N: Int { case a, b }
'''
PARAMETERS = ', '.join('_ ' + p for p in '''i: Int|d: Double|s: String|b: Bool|oi: Int?|od: Double?|os: String?|ia: [Int]|sa: [String]|a: A|bb: B|c: C|oc: C?|st: S|
ap: any P|aq: any Q|aw: any W<Int>|gi: G<Int>|gs: G<S>|n: N|fi: (Int) -> Int|u: UInt8|f: Float|dd: [String: Int]|an: Any|pt: UnsafeMutablePointer<Int>|ch: Character|
up: UnsafePointer<Int>|ur: UnsafeRawPointer|sub: Substring|cm: B.Type|pm: any P.Type|ooi: Int??|set: Set<Int>|sc: Set<C>|dc: [String: C]|ac: [C]|ap2: [any P]|io: [Int?]|
lt: (x: Int, y: C)|ce: @escaping (C) -> B|th: @escaping () throws -> Int|cf: @escaping @convention(c) (Int) -> Int|pq: any B & Q'''.replace('\n', '').split('|'))
VALUES = [v.strip() for v in r'''i|1|d|1.5|s|"x"|b|oi|nil|os|ia|[1, 2]|[]|sa|[oi, 1]|a|bb|c|C()|oc|st|ap|aq|aw|gi|gs|(1, i)|n|.a|{ $0 }|{ 1 }|{ x in x }|{ }|fi|u|f|
[:]|["a": 1]|dd|an|C.self|cm|pm|pt|up|ur|ch|sub|ooi|set|sc|dc|ac|ap2|io|lt|(x: 1, y: c)|(1, c)|ce|th|cf|pq|[c, bb]|[c, st]|["a": c]|i + 1|oi ?? 1|-1|"a\(i)"|\S.p|S.init|
.init()|[c]|(c, nil)|Int.max|ia.first|oc?.p|{ (x: Int) -> Int in x }|{ (x: B) -> C in c }'''.replace('\n', '').split('|')]
TYPES = [t.strip() for t in '''Int|Double|String|Bool|Int?|Int??|Double?|String?|[Int]|[Double]|[Int?]|[Any]|[any P]|[B]|A|B|C|C?|A?|S|S?|any P|(any P)?|any Q|any W<Int>|any W|G<Int>|
(Int, Int)|(Int?, B?)|(x: Int, y: B)|(Any, any P)|N|N?|(Int) -> Int|(Int) -> Int?|(Int) -> Any|(C) -> A|() -> Int|() throws -> Int|() -> Void|UInt8|Float|[String: Int]|
[String: Any]|[String: B]|[String: any P]|Any|Any?|AnyObject|A.Type|B.Type|any P.Type|Any.Type|Character|Substring|Set<Int>|Set<B>|UnsafePointer<Int>|UnsafeRawPointer|
UnsafePointer<Int>?|KeyPath<S, Int>|(S) -> Int|any B & P|any Equatable|any Sequence<Int>|ArraySlice<Int>|()|Never|[Int]?|[C]?|UnsafeMutablePointer<Int>?|(Int) throws -> Int|
@convention(c) (Int) -> Int'''.replace('\n', '').split('|')]

# Chains, `try?` and other optionals, where an optional of an optional is wanted (forms c0-c15).
CHAIN_PRELUDE = '''extension C { func id<T>(_ t: T) -> T { t }; var up: C? { self }; func set(_ i: Int) { } }
func tg<T>(_ t: T) throws -> T { t }
func tm<T>(_ t: T) -> T? { t }
'''
CHAIN_VALUES = [v.strip() for v in '''oc?.p|(oc?.p)|try? th()|(try? th())|try? oc?.p|dd["a"]|dc["a"]?.p|oi.map { $0 + 1 }|oc.map { $0 }|ooi|ooi!|ooi ?? 1|oc?.p ?? 1|oc!.p|ia.first|
try? ia.first|ia.first { $0 > 1 }|Int("1")|b ? oc?.p : nil|os?.count|os?.isEmpty|os?.first|try? tg(1)|try? tg(oi)|tm(1)|tm(oi)|oc?.id(1)|oc?.id(nil)|oc?.self|oc?.up|oi|nil|1|
.some(1)|.some(nil)|.none|c.id(oi)|try! tg(1)|try! tm(1)|ac.first?.p|ac.first|sc.first?.id("a")|dc["b"]?.up?.p|oc?.up?.p|oc?.set(1)|{ oc?.p }|{ try? th() }|[oc?.p]|["a": oc?.p]|
(oc?.p, 1)|oi as Int??|oc?.p as Any|oc as? B|(an as? Int)|an as? Int?'''.replace('\n', '').split('|')]
CHAIN_TYPES = [t.strip() for t in '''Int|Int?|Int??|Int???|Any|Any?|Any??|any P|(any P)?|(any P)??|B|B?|B??|C??|AnyObject??|[Int??]|[Any?]|[String: Int??]|(Int??, Int)|() -> Int??|
() -> Int?|(() -> Int??)?|Double??|String??|()?|()??|AnyHashable??|Bool??|Character??|Int?.Type'''.replace('\n', '').split('|')]

# Calls of generic functions where one parameter's type is a member of another's (forms a0-a35):
# each with the two in either order.
DEPENDENT = [d.strip() for d in '''S.Element|S.Element?|[S.Element]|KeyPath<S.Element, K>|WritableKeyPath<S.Element, K>|(S.Element) -> K|(S.Element) -> S.Element|(S.Element, S.Element) -> Bool|(K) -> S.Element|
[S.Element: K]|S.Element.Type|() -> S.Element|KeyPath<S, S.Element>|(S.Element, K)|(S.Iterator) -> K|(inout S.Element) -> K|some Sequence<S.Element>|any Sequence<S.Element>'''.replace('\n', '').split('|')]
DEPENDED = [d.strip() for d in r'''[1]|[1, 2.5]|["a"]|[]|[nil]|[oi, 1]|[c, bb]|[C()]|[.init()] as [S]|[st]|[.a] as [N]|ia|sa|"ab"|1|1...3|dd|["a": 1]|ia.map { $0 }|[1].map { [$0] }|[[1]]|[(1, "a")]|ap2|ac.lazy.map { $0.p }|zip(ia, sa)|
b ? [1] : []|nil|{ $0 }|an'''.replace('\n', '').split('|')]
DEPENDING = [d.strip() for d in r'''1|1.5|"a"|nil|c|st|.a|oi|(1, 2)|[1]|[]|["a": 1]|[1: 1]|\.self|\.description|\.p|\.1|\.[0]|\.first|\.count|\Int.description|\S.p|\Array<Int>.first|{ $0 }|{ $0 + 1 }|{ $0.p }|{ x in x }|{ _ in 1 }|{ 1 }|
{ $0 == $1 }|{ $0 < $1 }|{ $0 += 1 }|{ }|<|==|+|fi|Int.self|String.init|{ (x: Int) in x }|{ $0.next() }|{ ($0, 1) }|{ .init($0) }'''.replace('\n', '').split('|')]


def dependent(number, v, w):
    t = DEPENDENT[number // 2]
    f = ('_ s: S, _ k: %s', '_ k: %s, _ s: S')[number % 2] % escaping(t)
    k = 'K' if re.search(r'\bK\b', t) else 'Int'
    return f'func q<S: Sequence{", K" * (k == "K")}>({f}) -> ({k}, S.Element){" where S.Element: Hashable" * t.startswith("[S.Element:")} {{ fatalError() }}; _ = q({", ".join((v, w)[::1 - 2 * (number % 2)])})'


def bracketed(t):
    return '(' + t + ')' if '->' in t else t


def escaping(t):
    return '@escaping ' + t if t[0] == '(' and '->' in t and not t.startswith('((') else t


# A value where a type is wanted.
WANTED = {
    0: lambda t, v: f'let r: {t} = {v}; _ = r',
    1: lambda t, v: f'func q(_ x: {escaping(t)}) {{}}; q({v})',
    2: lambda t, v: f'let r: [{t}] = [{v}]; _ = r',
    3: lambda t, v: f'let r: ({t}, k: Int) = ({v}, 1); _ = r',
    4: lambda t, v: f'let r: () -> {bracketed(t)} = {{ {v} }}; _ = r',
    5: lambda t, v: f'let r: ({t})? = {v}; _ = r',
    6: lambda t, v: f'let r = {v} as {t}; _ = r',
    7: lambda t, v: f'let r: {t} = b ? {v} : {v}; _ = r',
    8: lambda t, v: f'func q() -> {t} {{ return {v} }}; _ = q',
    9: lambda t, v: f'let r: {t}; r = {v}; _ = r',
    10: lambda t, v: f'func q(_ x: @autoclosure () -> {bracketed(t)}) {{}}; q({v})',
    11: lambda t, v: f'let r = ({{ () -> {bracketed(t)} in print(); return {v} }})(); _ = r',
    12: lambda t, v: f'_ = {v} as? {t}; _ = {v} is {t}',
    13: lambda t, v: f'let r: {t} = if b {{ {v} }} else {{ {v} }}; _ = r',
    14: lambda t, v: f'let r: [String: {t}] = ["a": {v}]; _ = r',
    15: lambda t, v: f'func q<T>(_ x: T, _ y: T) -> T {{ x }}; func z(_ x: {escaping(t)}) {{ _ = q(x, {v}) }}; _ = z',
}
# Two values that decide a type together.
PAIR_PRELUDE = '''func q<T>(_ x: T, _ y: T) -> T { x }
func q2<T, U>(_ x: T, _ f: (T) -> U) -> U { f(x) }
func q3<T>(_ x: T?, _ y: T) -> T { y }
func q4<T>(_ x: T, _ y: [T]) -> T { x }
func q5<T: P>(_ x: T, _ y: T) -> T { x }
func q6<T: Equatable>(_ x: T, _ y: T) -> T { x }
func q7<T>(_ x: T, _ y: () -> T) -> T { x }
func q8<T>(_ x: inout T, _ y: T) { x = y }
'''
PAIRS = {
    20: lambda v, w: f'_ = q({v}, {w})',
    21: lambda v, w: f'_ = [{v}, {w}]',
    22: lambda v, w: f'_ = b ? {v} : {w}',
    23: lambda v, w: f'_ = {v} ?? {w}',
    24: lambda v, w: f'_ = {v} == {w}',
    25: lambda v, w: f'let r = if b {{ {v} }} else {{ {w} }}; _ = r',
    26: lambda v, w: f'_ = ["a": {v}, "b": {w}]',
    27: lambda v, w: f'let r = {{ if b {{ return {v} }}; return {w} }}; _ = r',
    28: lambda v, w: f'_ = q3({v}, {w})',
    29: lambda v, w: f'_ = {v} + {w}',
    30: lambda v, w: f'_ = q4({v}, [{w}])',
    31: lambda v, w: f'_ = q5({v}, {w})',
    32: lambda v, w: f'_ = q6({v}, {w})',
    33: lambda v, w: f'_ = q7({v}) {{ {w} }}',
    34: lambda v, w: f'var r = {v}; r = {w}; _ = r',
    35: lambda v, w: f'var r = {v}; q8(&r, {w})',
    36: lambda v, w: f'switch ({v}) {{ case {w}: break; default: break }}',
    37: lambda v, w: f'_ = [{v}: {w}]',
    38: lambda v, w: f'_ = q2({v}) {{ x in [x, {w}] }}',
    39: lambda v, w: f'_ = q({v}, q({w}, {v}))',
}

# Every type against every other one: what an `any P<X>` says of its types, classes and
# protocols in one type, metatypes, functions.
TYPE_PRELUDE = '''protocol M<K>: AnyObject { associatedtype K; associatedtype E = Int; var k: K { get } }
class D<T>: A { }
final class F<T>: D<T>, M, W { typealias K = T; var k: T { fatalError() }; var e: Int { 1 } }
struct R<T, U>: W { var e: T; var u: U }
func q<T>(_ x: T, _ y: T) -> T { x }
func q5<T: P>(_ x: T) { }
func q6<T: W>(_ x: T) -> T.E { x.e }
'''
MATRIX = [t.strip() for t in '''Int|Int?|S|S?|A|B|B?|C|D<Int>|D<String>|F<Int>|F<String>|R<Int, Int>|R<Int, String>|G<S>|any P|(any P)?|any Q|any W|any W<Int>|any W<String>|
any W<Int> & P|any P & W<String>|any M|any M<Int>|any M<String>|any M<Int> & W<Int>|any D<Int> & M|any D<Int> & M<Int>|any D<String> & M<Int>|any A & P|any A & W<Int>|any B & Q|
AnyObject|Any|Any?|any Sequence<Int>|any Sequence<String>|any Collection<Int>|any Sequence|[Int]|[any W<Int>]|[any W]|[F<Int>]|Set<Int>|A.Type|B.Type|any P.Type|(any P).Type|
any W<Int>.Type|any W.Type|F<Int>.Type|AnyObject.Type|Any.Type|(any W<Int>) -> Void|(any W) -> Void|(F<Int>) -> Void|() -> any W<Int>|() -> any W|() -> F<Int>|() throws -> F<Int>|
(Int, any W<Int>)|(Int, F<Int>)|(a: Int, b: any W)|(any W<Int>)?|[String: any W<Int>]|[String: F<Int>]|Never|()'''.replace('\n', '').split('|')]
BETWEEN = {
    0: lambda t, u: f'func z(_ x: {escaping(t)}) {{ let r: {u} = x; _ = r }}',
    1: lambda t, u: f'func z(_ x: [{t}]) {{ let r: [{u}] = x; _ = r }}',
    2: lambda t, u: f'func z(_ x: {escaping(t)}) {{ _ = x as? {u}; _ = x is {u} }}',
    3: lambda t, u: f'func z(_ x: @escaping ({escaping(t)}) -> Void) {{ let r: ({escaping(u)}) -> Void = x; _ = r }}',
    4: lambda t, u: f'func z(_ x: {escaping(t)}, _ y: {escaping(u)}) {{ _ = b ? x : y }}',
    5: lambda t, u: f'func z(_ x: {escaping(t)}, _ y: {escaping(u)}) {{ _ = q(x, y) }}',
    6: lambda t, u: f'func z(_ x: {escaping(t)}) {{ let r: ({u})? = x; _ = r }}',
    7: lambda t, u: f'func z(_ x: {bracketed(t)}.Type) {{ let r: {bracketed(u)}.Type = x; _ = r }}',
    8: lambda t, u: f'func z(_ x: {escaping(t)}, _ y: {escaping(u)}) {{ q5(x); _ = q6(y) }}',
    9: lambda t, u: f'func z(_ x: {escaping(t)}, _ y: {escaping(u)}) {{ let r: any W<Int> = b ? x : y; _ = r; _ = [x, y] }}',
}

# What can be done with a value `x` of a type: members, operators, statements.
USE_PRELUDE = TYPE_PRELUDE + '''enum E1<T> { case a, b(T), c(x: Int, y: T); var o: T? { nil } }
enum E2: Error { case a, b(Int) }
@dynamicCallable struct NotUsed { func dynamicallyCall(withArguments: [Int]) { } }
struct Call { func callAsFunction(_ i: Int) -> Int { i }; subscript(i: Int) -> Int { get { i } set { } }; subscript(k k: String) -> C { C() }; static subscript(i: Int) -> Int { i }; static var z: Call { Call() }; var m = 1; mutating func mu() { }; static prefix func - (a: Call) -> Call { a }; static func += (a: inout Call, b: Int) { } }
func u1<T>(_ x: T) -> T { x }
func u2<T>(_ x: T?) -> T { x! }
func u3<T>(_ x: inout T) { }
func u4<T>(_ x: [T]) -> T { x[0] }
func u5<T>(_ x: () -> T) -> T { x() }
func u6<T: Sequence>(_ x: T) -> T.Element? { nil }
func u7(_ x: any P) { }
func u8(_ x: some P) { }
func u9<A, B>(_ f: (A) -> B, _ a: A) -> B { f(a) }
'''
USED = MATRIX + [t.strip() for t in '''Int??|Bool|Bool?|Double|String|String?|Character|UInt8|[Int?]|[[Int]]|[String: Int]|[String: [Int]]|[Int]?|(x: Int, y: B)|(Int, (S, C))|(Int, Int)?|N|N?|E1<Int>|E1<S>?|E1<C?>|E2|
any Error|(any Error)?|Call|Call?|Call.Type|(Int) -> Int|((Int) -> Int)?|(Int, S) -> C?|() throws -> Int|(inout Int) -> Void|[(Int) -> Int]|[() -> Void]|UnsafeMutablePointer<Int>|UnsafeMutablePointer<S>?|
UnsafeRawPointer|UnsafeBufferPointer<Int>|Range<Int>|ClosedRange<Int>|ArraySlice<Int>|Substring|KeyPath<S, Int>|WritableKeyPath<S, Int>|Set<Int>?|AnyHashable|any Hashable|some P|some W<Int>|
some Collection<Int>'''.replace('\n', '').split('|')]
USES = {
    0: r'''x.p|x?.p|x!|x!.p|x.0|x.1|x.x|x.y?.p|x()|x(1)|x?()|x?(1)|x(1, S())|x.count|x.first|x.first?.p|x.first!|x[0]|x?[0]|x[0]!|x[0].p|x["a"]|x["a"]?.count|x["a", default: 1]|x[k: "a"]|x.map { $0 }|
x.map(\.p)|x.map { $0.p }|x.flatMap { $0 }|x.compactMap { $0 }|x.map { [$0] }|x?.map { $0 }|x.e|x.k|x.t|x.o|x.u|x.self|x.hashValue|x.description|x.isEmpty|x.reduce(0) { $0 + $1 }|x.reduce(0, +)|
x.filter { _ in true }|x.sorted()|x.sorted { $0 < $1 }|x.sorted(by: <)|x.min()|x.contains(1)|x.contains { $0 == 1 }|x.joined()|x.enumerated().map { $0 }|x.keys.first|x.values.map { $0 }|x.pointee|x?.pointee.p''',
    1: r'''-x|!x|x == x|x != x|x === x|x < x|x + x|x + 1|1 + x|x * 2.5|x % 2|x & x|x << 1|x && x|x || b|x ?? x|x ?? nil|x ?? 1|x ?? S()|x...|..<x|x...x|x..<x|x == nil|nil != x|x == 1|x == "a"|x ~= x|x == .a|x == .none|
"\(x)"|"a\(x)b\(x)"|(x, x)|(a: x, 1)|[x]|[x, x]|[x: 1]|[x, nil]|[x, 1]|["a": x]|x as Any|x as? Int|x as? S|x is C|x as Int|x as Any?|x as! B|{ x }|{ x }()|{ [x] in x }|{ $0 }(x)|{ (y) in y }(x)|b ? x : x|b ? x : nil|
b ? x : 1|x ? 1 : 2|try? x|try x|try! x|try? x()|try! x()|type(of: x)|x is Any|(x)|((x)).self''',
    2: r'''u1(x)|u2(x)|u4(x)|u4([x])|u5(x)|u5 { x }|u6(x)|u7(x)|u8(x)|u9(x, 1)|u9({ $0 }, x)|u1(x).p|u2(x).p|q(x, x)|q(x, nil)|q(x, 1)|q5(x)|q6(x)|Int(x)|Int(x) ?? 1|String(x)|String(describing: x)|Double(x)|Array(x)|Set(x)|
Optional(x)|Optional.some(x)|E1.b(x)|E1.c(x: 1, y: x)|E1<Int>.b(x)|G(t: x)|G(t: x).p|R(e: x, u: x)|R(e: 1, u: x).e|F<Int>(x)|zip(x, x)|max(x, x)|min(x, 1)|abs(x)|print(x)|print(x, x)|stride(from: x, to: x, by: 1)|
withExtendedLifetime(x) { $0 }|MemoryLayout.size(ofValue: x)|MemoryLayout<Int>.size(ofValue: x)|S(p: x)|AnyHashable(x)|[Int](x)|repeatElement(x, count: 2)|Array(repeating: x, count: 2)|x.self.self|Range(x)|Unmanaged.passUnretained(x)|
ObjectIdentifier(x)|unsafeBitCast(x, to: Int.self)|identity(x)''',
    3: r'''if x { }|if let x { _ = x }|if let y = x { _ = y }|if let y = x?.p { _ = y }|guard let y = x else { return }; _ = y|while let y = x { _ = y }|for y in x { _ = y }|for (i, y) in x.enumerated() { _ = (i, y) }|for (k, v) in x { _ = (k, v) }|
for y in x where y == 1 { }|for case let y? in x { _ = y }|let (y, z) = x; _ = (y, z)|let (_, (y, z)) = x; _ = (y, z)|throw x|switch x { default: break }|do { try x() } catch { _ = error }|do { throw x } catch let e as E2 { _ = e }|
let y: Any = x; _ = y|let y: [Any] = [x]; _ = y|let y: any P = x; _ = y|let y: some Any = x; _ = y|let y = x, z = y; _ = z|lazy var y = x; _ = y|var y = x; y = x; _ = y|let f = { x }; _ = f()|let f: () -> Any = { x }; _ = f|
func g() -> some Any { x }; _ = g()|func g<T>(_ t: T) -> [T] { [t] }; _ = g(x)|defer { _ = x }|repeat { } while x|let y = if b { x } else { x }; _ = y|let y = switch i { case 1: x; default: x }; _ = y|x|_ = { [y = x] in y }|for y in [x] { _ = y }|
for y in [x, x].reversed() { _ = y }|let s = [x].map { $0 }; _ = s|let s = [x].first; _ = s|let s = [x, x].enumerated().map { ($0, $1) }; _ = s|let s = [1: x][1]; _ = s|let s = [x].sorted(by: { _, _ in true }); _ = s''',
    4: r'''x = x|x += x|x += 1|x -= 1|x *= 2|x.p = 1|x?.p = 1|x!.p = 1|x.0 = 1|x.x = 2|x.y = c|x[0] = 1|x?[0] = 1|x["a"] = 1|x["a"] = nil|x["a", default: 0] += 1|x["a", default: []].append(1)|x[0] += 1|x[0].p = 1|x.append(1)|x.append(contentsOf: x)|
x?.append(1)|x += [1]|x.insert(1)|x.removeLast()|x.remove(at: 0)|x.removeAll { _ in true }|x = nil|x = 1|x = "a"|x = .a|x = .b(1)|x = .init()|x = []|x = [:]|x = { $0 }|x = { }|u3(&x)|u3(&x.p)|u3(&x[0])|u3(&x!)|swap(&x, &x)|x.pointee = 1|x.pointee += 1|
x?.pointee.p = 1|x.mu()|x?.mu()|x!.mu()|x.m += 1|x?.m += 1|(x, x) = (x, x)|(x, _) = (x, 1)|x.t = 1|x.toggle()|x &= x|x.sort()|x.sort { $0 < $1 }|x.swapAt(0, 1)|x.e = 1|withUnsafeMutablePointer(to: &x) { $0.pointee = x }|
withUnsafePointer(to: x) { _ = $0.pointee }|x.self = x|x = x ?? x|let f = { x = x }; f()|func g() { x = x }; g()''',
    5: r'''x as X|x as X?|x as? X|x as! X|x is X|x is X?|X.self|[X].self|X?.none|X?.some(x)|[X]()|[X](repeating: x, count: 1)|[X]([x])|[String: X]()|[x] as [X]|[x] as [X?]|[x] as [Any]|["a": x] as [String: X]|(x, 1) as (X, Int)|{ x } as () -> X|{ $0 } as (X) -> X|
{ $0 } as (X) -> X?|{ _ in } as (X) -> Void|{ (y: X) in y }(x)|{ (y: X) -> X? in y }(x)|{ (y: X?) in y }(x)|{ () -> X in x }()|G<X>(t: x)|G<X>.self|G<X?>(t: x)|E1<X>.b(x)|E1<X>.a|E1<X?>.b(x)|R<X, Int>(e: x, u: 1)|u1(x as X)|u1(X.self)|MemoryLayout<X>.size|
unsafeBitCast(1, to: X.self)|UnsafeMutablePointer<X>.allocate(capacity: 1)|Array<X>.init|Optional<X>.init|Optional<X>.init(x)|[x].map { $0 as X? }|[x].compactMap { $0 as X? }|type(of: x) == X.self|(x as X, x as X?)|q(x, x as X?)''',
}
USES = {n: [u.strip() for u in re.split(r'(?<!\|)\|(?!\|)', text.replace('\n', ''))] for n, text in USES.items()}

# Patterns for a value `x` of a type.
PATTERNS = [t.strip() for t in r'''_|1|1.5|"a"|nil|true|-1|i|x|let y|let y?|let y??|(let y)|.some(let y)|.some|.none|.some(1)|.some(.some(let y))|.some(let y?)|.a|.b|.b(1)|.b(let y)|.b(_)|.b|.c(let y, let z)|.c(x: 1, y: let z)|.c(y: _, x: _)|.c(let y)|.c|let .b(y)|
let .c(x: y, y: z)|E1.b(let y)|E1<Int>.b(let y)|E2.b(let y)|E2.a|N.a|N.b|(1, let y)|(let y, _)|let (y, z)|(_, (let y, let z))|(x: _, y: let y)|(x: 1, y: _)|(_, _, _)|1...3|...3|2...|"a"..."b"|1...|is Int|is S|is B|is C|is any P|is Any|is [Int]|is E2|let y as Int|let y as C|
let y as any P|let y as S?|let y as E2|let y as Any|1 as Int|.b(let y as Int)|(let y as Int, _)|.some(let y as C)|S()|c|[1]|[]|\.p|{ 1 }|.init()|.z|(1)|((let y))|(.a)|.some((let y, let z))|(.some(let y), _)|B.self|Int.max|i + 1|oi|oi!|oc?.p'''.replace('\n', '').split('|')]
MATCHED = {
    0: lambda t, u: f'func z(_ x: {escaping(t)}) {{ switch x {{ case {u}: _ = i; default: _ = b }} }}',
    1: lambda t, u: f'func z(_ x: {escaping(t)}) {{ guard case {u} = x else {{ return }} }}',
    2: lambda t, u: f'func z(_ x: [{t}]) {{ for case {u} in x {{ }} }}',
    3: lambda t, u: f'func z(_ x: {escaping(t)}) {{ switch (x, 1) {{ case ({u}, 1): break; default: break }} }}',
    4: lambda t, u: f'func z(_ x: {escaping(t)}) {{ switch Optional(x) {{ case .some({u}): break; default: break }} }}',
    5: lambda t, u: f'func z(_ x: {escaping(t)}) {{ if case {u} = x {{ }} }}',
}


def used(number, t, u):
    """One use: x is a variable where it is changed; an expression is assigned to `_`."""
    if number == 5:
        u = u.replace('X', bracketed(t) if re.search(r'[&>]|any |some ', t) else t)
    x = f'var x = x0; {u}; _ = x' if number == 4 else u if number == 3 else f'_ = {u}'
    return f'func z(_ {"x0" if number == 4 else "x"}: {escaping(t)}) throws {{ {x} }}'


# Expressions of a wanted type, put together from others: `Int` in braces stands for one of
# that type, `?` for one of any type.
MIXED_PRELUDE = PAIR_PRELUDE + CHAIN_PRELUDE + '''func hf(_ f: (Int) -> Int) -> Int { f(1) }
func hg<T, U>(_ t: T, _ f: (T) throws -> U) rethrows -> U { try f(t) }
func hk<T>(_ f: () -> T, _ g: ((T) -> T)? = nil) -> T { f() }
func hv(_ x: Int...) -> Int { 1 }
func ho(_ x: Int) -> Int { x }
func ho(_ x: Double) -> Double { x }
func ho(_ x: String) -> Int? { nil }
func ho<T>(_ x: [T]) -> T? { nil }
func hp(_ x: some P) -> Int { x.p }
func hp(_ x: any P, k: Int = 1) -> any P { x }
extension Array { func firstTwo() -> (Element, Element)? { nil }; subscript(safe i: Int) -> Element? { nil } }
'''
MIXED = {n: [u.strip() for u in t.replace('\n', '').split('¦')] for n, t in {
    'Int': r'''i¦1¦7¦n.rawValue¦st.p¦aq.q¦{C}.p¦{any P}.p¦{Int} + {Int}¦{Int} * {Int} - {Int}¦-{Int}¦({Int})¦{Int?} ?? {Int}¦{Int?}!¦{Bool} ? {Int} : {Int}¦{[Int]}[{Int}]¦{[Int]}.count¦{String}.count¦
{[Int]}.reduce({Int}) { $0 + $1 }¦{[Int]}.reduce(0, +)¦Int({Double})¦Int({String}) ?? {Int}¦q({Int}, {Int})¦q3({Int?}, {Int})¦q7({Int}) { {Int} }¦hf { $0 + {Int} }¦hf({F})¦hg({Int}) { $0 * {Int} }¦hk({ {Int} })¦hk { {Int} }¦
hv({Int}, {Int})¦ho({Int})¦ho({[Int]}) ?? {Int}¦hp({C})¦hp(st)¦{F}({Int})¦({Int}, {?}).0¦max({Int}, {Int})¦{ {Int} }()¦{ (z: Int) -> Int in z + {Int} }({Int})¦(try? {T Int}) ?? {Int}¦try! {T Int}¦try {T Int}¦
(if {Bool} { {Int} } else { {Int} })¦gi.t¦(({?}) as? Int) ?? {Int}¦Int({Int?} ?? 0)¦{(Int, C)}.0¦{[Int]}.map { $0 + {Int} }[0]¦{[Int]}.sorted { $0 > $1 }[0]¦{[Int]}.min()!¦{Int} & {Int} | 1¦{Int} << 2¦{C}.id({Int})¦{String}.isEmpty ? {Int} : 0''',
    'T Int': 'th()¦tg({Int})¦hg({Int}) { try tg($0) }',
    'Double': 'd¦1¦2.5¦{Double} + {Double}¦{Double} * 2¦Double({Int})¦q({Double}, {Double})¦{Bool} ? {Double} : {Double}¦ho({Double})¦od ?? {Double}¦-{Double}¦[{Double}, {Double}].reduce(0, +)¦({Double} - 1) / {Double}',
    'Bool': '''b¦true¦{Int} == {Int}¦{Int} < {Int}¦{Double} > {Double}¦!{Bool}¦{Bool} && {Bool}¦{Bool} || {Bool}¦{Int?} == nil¦{Int?} == {Int}¦{String} == {String}¦{[Int]}.isEmpty¦{[Int]}.contains({Int})¦{[Int]}.contains { $0 == {Int} }¦
{[Int]} == {[Int]}¦{?} is C¦{C} === {C}¦{[Int]}.allSatisfy { $0 > {Int} }¦n == .a¦({Int}, {String}) == ({Int}, {String})¦{C?} != nil¦st == S()¦{C?}?.p == {Int}¦q({Bool}, {Bool})¦({Bool})''',
    'String': r'''s¦"x"¦"a\({?})"¦{String} + {String}¦String({Int})¦"\({Int}) \({String})"¦os ?? {String}¦{Bool} ? {String} : {String}¦q({String}, {String})¦hg({Int}) { "\($0)" }¦{[String]}[0]¦{[String]}.joined(separator: {String})¦String({String}.reversed())¦{String}.lowercased()''',
    'Int?': r'''oi¦nil¦{Int}¦{C?}?.p¦{[Int]}.first¦{[Int]}.first { $0 > {Int} }¦try? {T Int}¦{Int?}.map { $0 + {Int} }¦{Int?}.flatMap { {Bool} ? $0 : nil }¦Int({String})¦{Bool} ? {Int} : nil¦{Bool} ? nil : {Int?}¦{Int?} ?? {Int?}¦tm({Int})¦
{[Int]}.max()¦dd[{String}]¦{[Int]}[safe: {Int}]¦{?} as? Int¦ho({String})¦ho({[Int]})¦{C?}.map { $0.p }¦{C?}.map(\.p)¦.some({Int})¦q({Int?}, {Int})¦q({Int}, {Int?})¦{C?}?.id({Int})¦{C?}?.up?.p¦(if {Bool} { {Int} } else { nil })¦ooi ?? {Int?}¦{[Int]}.firstTwo()?.0''',
    '[Int]': r'''ia¦[{Int}, {Int}]¦[]¦[{Int}]¦{[Int]} + {[Int]}¦{[Int]}.map { $0 + {Int} }¦{[Int]}.filter { $0 > {Int} }¦{[Int]}.sorted()¦{[Int]}.sorted { $0 > $1 }¦Array({[Int]}.reversed())¦[{C}, {C}].map { $0.p }¦{[C]}.map(\.p)¦{[String]}.map { $0.count }¦
{[Int]}.compactMap { $0 > {Int} ? $0 : nil }¦{[Int]}.flatMap { [$0, {Int}] }¦{Bool} ? {[Int]} : []¦(0..<{Int}).map { $0 * {Int} }¦Array(0..<{Int})¦{[Int]}.map({F})¦{[Int]}.enumerated().map { $0 + $1 }¦{[Int]}.enumerated().map { i, z in i * z }¦q({[Int]}, {[Int]})¦
{[String]}.compactMap { Int($0) }¦zip({[Int]}, {[Int]}).map { $0 + $1 }¦zip({[Int]}, {[C]}).map { $0.0 + $0.1.p }¦[Int](repeating: {Int}, count: {Int})¦dd.map { $0.value }¦Array(dd.values)¦({[Int]})¦{[Int]}.map { z in let w = z + {Int}; return w * 2 }''',
    '[String]': r'''sa¦[{String}]¦{[Int]}.map { "\($0)" }¦{[Int]}.map { String($0) }¦{[Int]}.map(String.init)¦{[String]} + [{String}]¦{[String]}.filter { !$0.isEmpty }¦{[String]}.sorted()¦Array(dd.keys)''',
    '[C]': '[{C}]¦ac¦{[C]} + [{C}]¦{[C]}.filter { $0.p > {Int} }¦{[C]}.sorted { $0.p < $1.p }¦{[Int]}.map { _ in {C} }¦[{C?}, {C}].compactMap { $0 }¦[]',
    'C': 'c¦C()¦.init()¦{C?}!¦{C?} ?? {C}¦{Bool} ? {C} : {C}¦q({C}, {C})¦{[C]}[{Int}]¦{?} as! C¦{C}.id({C})¦hk { {C} }¦({Int}, {C}).1¦{(Int, C)}.1¦{ {C} }()¦unsafeDowncast({C}, to: C.self)',
    'C?': 'oc¦nil¦{C}¦{C}.up¦{C?}?.up¦{?} as? C¦{Bool} ? {C} : nil¦{[C]}.first¦{[C]}.first { $0 === {C} }¦{C?} ?? {C?}¦try? tg({C})¦dc[{String}]¦.none¦{Int?}.map { _ in {C} }',
    '(Int, C)': '({Int}, {C})¦lt¦(x: {Int}, y: {C})¦{Bool} ? ({Int}, {C}) : ({Int}, {C})¦hk { ({Int}, {C}) }¦q(({Int}, {C}), ({Int}, {C}))',
    'any P': 'ap¦aq¦{C}¦st¦gi¦{any P}¦{Bool} ? {any P} : {any P}¦({?} as? any P) ?? {any P}¦{?} as! any P¦hp({any P}, k: {Int})¦[{C}, st][{Int}]¦[{any P}, {C}][0]¦gs¦hk { {any P} }',
    'F': r'''fi¦{ $0 }¦{ $0 + {Int} }¦{ z in z * {Int} }¦{ _ in {Int} }¦{ (z: Int) in z }¦ho¦{Bool} ? {F} : {F}¦{ [i] z in i + z }¦abs¦{ z -> Int in if z > {Int} { return z }; return {Int} }¦{ z in switch z { case 1: {Int}; default: z } }''',
}.items()}
# Where one of them is put; in parentheses before a `{`, where the parser would end it. `Any` and the like: what it converts to.
MIXED_PLACES = [('let r = %s; _ = r', None), ('_ = %s', None), ('let r: Any = %s; _ = r', None), ('let r: Int = %s; _ = r', 'Int'), ('let r: Int? = %s; _ = r', 'Int?'), ('let r: Int?? = %s; _ = r', 'Int?'),
                ('let r: Double = %s; _ = r', 'Double'), ('let r: [Int] = %s; _ = r', '[Int]'), ('let r: [Int?] = %s; _ = r', '[Int]'), ('let r: [Any] = %s; _ = r', '[C]'), ('let r: any P = %s; _ = r', 'any P'),
                ('let r: B = %s; _ = r', 'C'), ('let r: B? = %s; _ = r', 'C?'), ('let r: [any P] = %s; _ = r', '[C]'), ('if (%s) { }', 'Bool'), ('if let r = (%s) { _ = r }', 'Int?'), ('guard let r = (%s) else { return }; _ = r', 'C?'),
                ('for r in (%s) { _ = r }', '[Int]'), ('switch (%s) { case let r: _ = r }', '(Int, C)'), ('let r: (Int) -> Int = %s; _ = r', 'F'), ('let r = { %s }; _ = r', 'Int'), ('let r = { () -> Int? in %s }; _ = r', 'Int?'),
                ('let (r, t): (Int, B) = %s; _ = (r, t)', '(Int, C)'), ('var r = %s; r += 1; _ = r', 'Int'), ('let r: String = %s; _ = r', 'String'), ('while (%s) { }', 'Bool')]


def mixed(seed, count=500):
    r = random.Random(seed)

    def make(kind, depth):
        # Now and then something else than what fits: where the type is wrong, or converts.
        if kind == '?' or r.random() < 0.03:
            kind = r.choice(list(MIXED))
        list_ = MIXED[kind]
        if depth <= 0:
            list_ = [t for t in list_ if '{' not in re.sub(r'\{ \$0 \}', '', t)] or list_
        return re.sub(r'\{((?:T |any )?[\[(]?[A-Z]\w*(?:, C\))?\]?\??|\?)\}', lambda m: make(m[1], depth - 1), r.choice(list_))
    out = []
    while len(out) < count:
        place, kind = r.choice(MIXED_PLACES)
        line = place % make(kind or r.choice([k for k in MIXED if k != 'T Int']), r.choice((1, 2, 2, 3)))
        if len(line) < 160:
            out.append(f'func u{len(out)}({PARAMETERS}) throws {{ {line} }}')
    return out


# Values that say together what a type is, by themselves or in a call, and a closure that says
# something of it, too (forms k0, k1, ...): objects whose superclass has the operator, optionals, numbers.
JOINED_PRELUDE = PAIR_PRELUDE + '''final class L: A { var l = 1 }
extension N: Comparable { static func < (a: N, b: N) -> Bool { a.rawValue < b.rawValue } }
func j1<T, U>(_ x: T, _ y: T, _ f: (T) -> U) -> U { f(x) }
func j2<T: Equatable>(_ x: T..., f: (T, T) -> Bool) -> T? { nil }
func j3<T>(_ x: [T], _ y: T, by f: (T, T) -> Bool = { _, _ in true }) -> [T] { x }
func j4<T: P, U>(_ x: [T], _ f: (T) -> U) -> [U] { x.map(f) }
func j5<K: Hashable, V>(_ x: [K: V], _ f: (V, V) -> V) -> V? { nil }
func j6<T>(_ x: T, where f: (T) -> Bool) -> T? { f(x) ? x : nil }
'''
JOINED = [[v.strip() for v in g.split('¦')] for g in (
    'a¦bb¦c¦C()¦B()¦L()¦A()¦oc!¦ac[0]¦q(c, c)¦q(c, bb)¦(b ? c : bb)', 'bb¦c¦C()¦B()¦oc!¦(b ? c : C())', 'c¦bb¦oc¦nil¦L()¦ac.first¦a as? C¦(a as? B)', 'i¦1¦2.5¦d¦-1¦u¦f¦i + 1¦Int.max¦d * 2¦(1 + 2)', '1¦2.5¦-1¦0.5¦1 + 2¦2 * 1.5', 'i¦1¦oi¦nil¦ia.first¦-1¦Int("1")¦oi!',
    's¦"x"¦"a\\(i)"¦s + "a"¦String(i)¦os!', 's¦os¦nil¦"x"¦sa.first', 'c¦st¦ap¦aq¦gi¦gs¦bb', 'n¦.a¦N.b¦N(rawValue: 1)!¦.b', 'n¦.a¦nil¦N(rawValue: 1)¦N.b', '(1, c)¦(i, bb)¦(i, C())¦(2.5, c)¦(i, L())', '[1]¦ia¦[]¦[i, 2]¦[i] + ia¦ia.map { $0 }¦[2.5]', 'st¦S()¦S(p: 1)¦.init()¦S(p: i, q: 1)',
    '[c]¦ac¦[C()]¦[bb]¦[]¦[c, bb]', 'C.self¦B.self¦cm¦A.self¦type(of: c)')]
JOINED_BODIES = r'''$0 == X¦X == $0¦$0 != X && $0 == Y¦$0 == X || Y == $0¦$0 === X¦X === $0¦$0 == nil¦$0 < X¦$0 > X¦$0 ?? X¦$0 + X¦X + $0¦$0 * 2 > X¦$0¦[$0]¦[$0, X]¦($0, X)¦$0.p¦$0?.p¦$0.p == 1¦$0.hashValue == 1¦$0 as Any¦$0 is C¦$0 as? C¦
b ? $0 : X¦b ? X : $0¦q($0, X)¦q(X, $0) == Y¦[$0, X].contains(Y)¦[X, Y].contains { z in z == X }¦[$0, X].contains { $0 == Y }¦if b { return $0 }; return X¦let z = $0; return z == X¦[X: $0]¦[X, Y].filter { $0 == X }.count¦"\($0)"¦$0.0 == 1¦$0.1 == c¦X¦
$0 == X ? 1 : 2.5¦-$0 == X¦$0.count == 1¦$0.first == X¦Set([$0, X]).contains(Y)¦X as Any? == nil¦!($0 == X)¦$0 >= X¦X..<Y ~= $0¦switch $0 { case X: 1; default: 2 }¦if $0 == X { 1 } else { 2 }'''.replace('\n', '').split('¦')
JOINED_TWO = '$0 == $1¦$0 < $1¦$0 === $1¦$0 == X && $1 == Y¦$1 == X¦b ? $0 : $1¦$1¦$0 + $1¦q($0, $1)¦$0 > $1¦[$0, $1].contains(X)¦[$0, $1, X].contains { $0 == Y }¦$1 ?? $0'.split('¦')
JOINED_PLACES = '''[E].contains { 1 }¦[E].contains(where: { 1 })¦[E].first { 1 }¦[E].filter { 1 }¦[E].filter { 1 }.count¦[E].map { 1 }¦[E].map { 1 }.first¦[E].allSatisfy { 1 }¦[E].firstIndex { 1 }¦[E].contains(X)¦[E].firstIndex(of: X)¦[E].compactMap { 1 }¦[E].flatMap { 1 }¦
[E].sorted { 2 }¦[E].max { 2 }¦[E].min()¦[E].sorted()¦[E].reduce(X) { 2 }¦[E].reduce(false) { $0 || $1 == X }¦[E].map { $0 }.contains { 1 }¦[E].lazy.filter { 1 }.first¦[E].reversed().contains { 1 }¦([E] + [X]).contains { 1 }¦[E] == [X]¦[E].elementsEqual([X]) { 2 }¦
[E].drop { 1 }.first¦[E].prefix { 1 }.count¦[E].enumerated().filter { $0.element == X }.count¦zip([E], [X]).contains { $0.0 == $0.1 }¦Set([E]).contains(X)¦Set([E]).filter { 1 }.first¦[1: E1, 2: X].filter { $0.value == Y }¦[1: E1, 2: X].mapValues { 1 }¦[1: E1, 2: X].contains { $1 == Y }¦
q(X, Y)¦q2(X) { 1 }¦q4(X, [E])¦j1(X, Y) { 1 }¦j2(E) { 2 }¦j3([E], X) { 2 }¦j4([E]) { 1 }¦j5([1: E1, 2: X]) { 2 }¦j6(X) { 1 }¦q7(X) { Y }¦(b ? X : Y) == X¦max(X, Y)¦min(E, X)¦Optional(X).map { 1 }¦q3(X, Y) == X¦[[E], [X]].map { $0.contains { 1 } }¦[E].partition { 1 }¦
(b ? [E] : [X]).contains { 1 }¦{ [E] }().contains { 1 }¦[E].dropFirst().first { 1 }¦[E].starts(with: [X]) { 2 }¦[E].last { 1 } ?? X¦[E].first { 1 }?.hashValue'''.replace('\n', '').split('¦')
JOINED_USES = ('_ = %s',) * 5 + ('let r = %s; _ = r', 'let r: Any = %s; _ = r', 'if (%s) { }', 'let r: Bool = %s; _ = r', 'if let r = (%s) { _ = r }', 'let r: A? = %s; _ = r', 'let r: Double = %s; _ = r', 'for r in (%s) { _ = r }', 'let r: [A] = %s; _ = r')


def joined(seed, count=700):
    r, out = random.Random(seed), []

    def value(group): return r.choice(group if r.random() > 0.04 else r.choice(JOINED))
    def body(text, group): return re.sub(r'\b[XY]\b', lambda m: value(group), text)
    while len(out) < count:
        group = r.choice(JOINED)
        place = r.choice(JOINED_PLACES)
        one, two = body(r.choice(JOINED_BODIES), group), body(r.choice(JOINED_TWO), group)
        if r.random() < 0.15:
            one = 'x in ' + re.sub(r'\$0(?![^{]*\})', 'x', one)
        elements = ', '.join(value(group) for _ in range(r.choice((1, 2, 2, 2, 3, 4))))
        line = re.sub(r'(?<=\{ )[12](?= \})', lambda m: one if m[0] == '1' else two, place)
        line = re.sub(r'\bE1\b', lambda m: value(group), body(line, group))
        line = r.choice(JOINED_USES) % re.sub(r'\bE\b', lambda m: elements, line)
        if len(line) < 200:
            out.append(f'func u{len(out)}({PARAMETERS}) throws {{ {line} }}')
    return out


# Overloaded functions that take a closure, often one of several statements: which one is meant, and
# what the closure's parameter and result are (forms o0, o1, ...). What is converted inside mustn't count.
OVER = [([v.strip() for v in a.split('¦')], [v.strip() for v in b.split('¦')]) for a, b in (
    ('Int¦Int¦Int?¦Double¦Any¦UInt8¦T¦T?', 'x¦x¦1¦i¦2.5¦oi¦nil¦d¦x + 1¦u¦(x, 1).0¦ia.first¦x as Any¦-1¦Int("1")'),
    ('A¦B¦C¦B?¦C?¦any P¦Any¦AnyObject¦T¦T?', 'x¦x¦c¦bb¦a¦oc¦nil¦C()¦ap¦x as Any¦ac.first¦x as? C¦a as? B¦q(x, c)'),
    ('String¦String?¦Substring¦Any¦T¦[String]¦Character', 'x¦x¦"a"¦s¦os¦nil¦sub¦"\\(x)"¦ch¦sa¦sa.first¦[]'),
    ('[Int]¦[Double]¦[Any]¦[Int]?¦[T]¦T¦Set<Int>', 'x¦x¦ia¦[1]¦[]¦[i, 2.5]¦nil¦set¦ia.map { $0 }¦io¦[x].first'),
    ('()¦Int¦Any¦T¦Bool¦()?', 'x¦()¦1¦b¦i¦print("")¦nil¦x == 1¦!b'),
    ('(Int) -> Int¦(Int) -> Int?¦(Int) -> Any¦() -> Int¦T', 'x¦fi¦{ $0 }¦{ $0 + 1 }¦{ 1 }¦{ _ in nil }¦{ y in if b { return y }; return 1 }'))]
OVER_CLOSURES = '''x in E¦x in E¦x in if b { return E }; return E¦x in if b { return E }; return E¦x in let y = E; return y¦x in let y: T = E; _ = y; return E¦x in let y = E; _ = y; return E¦
x in switch b { case true: return E; default: return E }¦x in guard b else { return E }; return E¦x in var y = E; y = E; return y¦x in if b { E } else { E }¦x in for z in [E, E] { if b { return z } }; return E¦
x in do { return E }¦x in _ = E; return E¦x -> T in return E¦x -> T in let y = E; return y¦(x: T) in E¦(x: T) in if b { return E }; return E¦x in switch b { case true: E; default: E }¦
x in if let y = Optional(E) { return y }; return E¦x in return b ? E : E¦x in let y = { E }; return y()¦x in let y = { if b { return E }; return E }; return y()¦x in _ = [E, E]; return E¦x in if b { return }; _ = E¦x in _ = E¦x in func h() -> T { E }; return h()'''.replace('\n', '').split('¦')


def overloaded(seed, count=600):
    r, out, sets = random.Random(seed), [], []
    for k in range(90):
        types, values = r.choice(OVER)
        value, n = r.random() < 0.4, r.choice((2, 2, 2, 3))
        seen = set()
        for result in r.sample(('Int', 'String', 'Bool', 'Double'), n):
            took, gave = r.choice(types), r.choice(types)
            effect = r.choice(('',) * 8 + (' throws', ' throws'))
            one = r.choice((took, took, r.choice(types))) if value else ''
            if (took, gave, one) in seen:
                continue
            seen.add((took, gave, one))
            uses = any(re.search(r'\bT\b', t) for t in (took, gave, one))
            # What a `T` is has to be in the parameters.
            sets.append('%sfunc w%d%s(%s_ f: (%s) %s-> %s)%s -> %s { fatalError() }' % (r.choice(('',) * 12 + ('@_disfavoredOverload ',)), k, '<T>' if uses else '', '_ v: %s, ' % one if value else '',
                                                                                   took, effect.strip() + ' ' if effect else '', gave, ' rethrows' if effect else '', result))
        sets.append((k, types, values, value))
    known = [s for s in sets if isinstance(s, tuple)]
    while len(out) < count:
        k, types, values, value = r.choice(known)
        def one(m): return r.choice([t for t in types if 'T' not in t]) if m[0] == 'T' else r.choice(values)
        text = re.sub(r'\b[ET]\b', one, r.choice(OVER_CLOSURES))
        call = 'w%d(%s{ %s })' % (k, r.choice([v for v in values if 'x' not in v]) + ', ' if value else '', text)
        line = r.choice(('_ = %s',) * 3 + ('let r = %s; _ = r', 'let r: Int = %s; _ = r', 'let r: Any = %s; _ = r', 'let r = [%s]; _ = r')) % call
        out.append(f'func u{len(out)}({PARAMETERS}) throws {{ {line} }}')
    return [s for s in sets if isinstance(s, str)], out


STATEMENT_PRELUDE = '''enum F: Error { case x, y(Int), z(a: Int, String?) }
struct H: Error { var n = 0 }
indirect enum T { case leaf, one(Int), two(T, T), named(l: T, r: Int?), f((Int) -> Int) }
struct M { var n = 0; var o: Int?; var l: [Int] = []; var t: (Int, String) = (0, ""); subscript(i: Int) -> Int { get { 0 } set { } }; mutating func bump(_ by: Int = 1) -> Int { n += by; return n } }
func tf() throws(F) -> Int { 1 }
func th2(_ i: Int) throws(H) { }
func ta() throws -> String { "" }
func inc(_ x: inout Int) { }
func with<X>(_ x: inout X, _ f: (inout X) -> Void) { f(&x) }
func run<X>(_ f: () throws -> X) rethrows -> X { try f() }
func runt<X, Y: Error>(_ f: () throws(Y) -> X) throws(Y) -> X { try f() }
func later(_ f: @escaping () -> Void) { }
'''


class Body:
    """A function's statements, put together at random; mostly right. What a variable is is only
    known roughly: its `kind` says which expressions and patterns are likely to go with it."""
    VALUES = {'int': ['i', '1', 'i + 2', 'ia[0]', 'st.p', 'ia.count', 'oi ?? 0', 'oi!', 'c.p', '-i', 'i * 2 % 3', 'Int(u)', 'm.n', 'm[1]', '(b ? i : 2)', 'fi(i)', 'm.t.0', 'try th()', 'try tf()', 'n.rawValue'],
              'str': ['s', '"a"', 's + "b"', '"\\(i)"', 'os ?? "x"', 'try ta()', 'm.t.1', 'sa[0]', 'String(i)'], 'bool': ['b', '!b', 'i > 1', 'b && i < 3', 'oi == nil', 's == "a"', 'ia.isEmpty', 'c === a', 'i == 1 || b', 'oc != nil'],
              'opt': ['oi', 'ia.first', 'dd["a"]', 'm.o', 'Int(s)', 'oc?.p', 'try? tf()', 'an as? Int', 'b ? i : nil'], 'obj': ['a', 'bb', 'c', 'C()'], 'oobj': ['oc', 'a as? C', 'dc["x"]', 'ac.first'],
              'tup': ['(i, s)', '(1, "a")', 'm.t', '(i, os ?? "")'], 'arr': ['ia', '[1, 2]', 'm.l', 'ia.map { $0 + 1 }', '[]', 'ia + [i]'], 'tree': ['T.leaf', 'T.one(i)', 'T.two(.leaf, .one(1))', '.named(l: .leaf, r: oi)', 'e'],
              'err': ['F.x', 'F.y(1)', 'F.z(a: 1, nil)', 'f1'], 'model': ['M()', 'm', 'M(n: 1)'], 'any': ['an', 'i as Any', 'ap'], 'num': ['n', 'N.a', '.b']}
    TYPES = {'int': 'Int', 'str': 'String', 'bool': 'Bool', 'opt': 'Int?', 'obj': 'A', 'oobj': 'C?', 'tup': '(Int, String)', 'arr': '[Int]', 'tree': 'T', 'err': 'F', 'model': 'M', 'any': 'Any', 'num': 'N'}
    PATTERNS = {'int': ['0', '1, 2', '3...', '..<5', 'let # where # > 2', 'i', '_', '-1', 'let #'], 'str': ['"a"', '"b", "c"', 'let #', '_', 's'], 'bool': ['true', 'false', '_'],
                'opt': ['nil', '1?', 'let #?', '.some(let #)', '.none', '.some(1...2)', '_', 'let # where # == nil', '.some'], 'obj': ['is C', 'let # as C', 'let # as B', '_', 'a', 'let # as any Q'], 'oobj': ['nil', 'let #?', '_', '.some(let #)', '.none'],
                'tup': ['(1, _)', '(let #, "a")', 'let (#, _)', '(let #, let ##)', '(_, _) where b', '_', '(1..., "b")'], 'arr': ['[]', 'let # where #.isEmpty', '_', 'ia'],
                'tree': ['.leaf', '.one(let #)', '.two(.leaf, let #)', '.named(l: _, r: let #?)', '.named(let #, nil)', 'let .one(#)', '.two(.one(1), .one(2))', '.f(let #)', '.one', '_', 'T.leaf', '.named', '.two(let # as T, _)', '.one(1), .leaf'],
                'err': ['.x', '.y(let #)', '.z(a: let #, _)', '.z(_, let #?)', 'F.x', '_', '.y(1...3)', '.z(a: 1, "a"?)'], 'model': ['let #', '_'], 'any': ['is Int', 'let # as Int', 'let # as String', 'let # as any P', '_', 'let (#, ##) as (Int, Int)', '1 as Int', 'is F'], 'num': ['.a', '.b', '.a, .b', '_', 'N.b']}
    BOUND = {'int': 'int', 'opt': 'int', 'oobj': 'obj', 'str': 'str', 'arr': 'arr', 'model': 'model'}

    def __init__(self, r):
        self.r, self.count, self.scopes, self.loops, self.lines, self.closure = r, 0, [[('i', 'int', False)]], [], [], 0

    def maybe(self, p): return self.r.random() < p
    def kind(self): return self.r.choice(('int',) * 5 + ('str', 'str', 'bool', 'opt', 'opt', 'obj', 'oobj', 'tup', 'arr', 'tree', 'tree', 'err', 'model', 'any', 'num'))
    def name(self):
        self.count += 1
        return f'v{self.count}'

    def value(self, kind):
        r = self.r
        mine = [n for scope in self.scopes for n, k, _ in scope if k == kind]
        if mine and self.maybe(0.5): return r.choice(mine)
        if self.maybe(0.03): kind = self.kind()
        v = r.choice(self.VALUES[kind])
        if self.maybe(0.05): v = v.replace('try ', '')
        if self.maybe(0.05): v = {'int': f'if b {{ {r.choice(self.VALUES["int"][:6])} }} else {{ 3 }}', 'str': 'switch n { case .a: "x"; case .b: s }'}.get(kind, v)
        return v

    def simple(self, kind):
        v = self.value(kind)
        return '(' + v + ')' if v[:3] in ('if ', 'swi') else v

    def pattern(self, kind):
        """A pattern and the variables that it binds."""
        text, bound = self.r.choice(self.PATTERNS[kind]), []
        for mark in ('##', '#'):
            if mark in text:
                n = self.name()
                text = text.replace(mark, n)
                how = 'int' if mark == '#' and kind in ('tup', 'any') and ' as any' not in text and 'String' not in text and 'let (' not in text else self.BOUND.get(kind, 'x')
                bound.append((n, 'int' if 'r: let' in text or '.y(' in text or '.one(' in text or '.z(a: let' in text or 'as Int' in text else how if how != 'int' or kind != 'opt' or '?' in text or 'some' in text else 'opt', False))
        return text, bound

    def block(self, depth, bound=(), most=3):
        self.scopes.append(list(bound))
        n = self.r.choice((0, 1, 1, 2, most))
        out = [self.statement(depth + 1) for _ in range(n)]
        self.scopes.pop()
        return '{ ' + '; '.join(out) + ' }' if out else '{ }'

    def condition(self, bound):
        r = self.r
        k = r.choice(('bool', 'bool', 'let', 'let', 'case', 'case', 'short'))
        if k == 'bool': return self.simple('bool')
        if k == 'short': return 'let oi'
        if k == 'let':
            n, kind = self.name(), r.choice(('opt', 'oobj'))
            v = self.simple(kind)
            bound.append((n, 'int' if kind == 'opt' else 'obj', False))
            return f'let {n} = {v}'
        kind = self.kind()
        text, new = self.pattern(kind)
        bound += new
        return f'case {text.split(" where ")[0]} = {self.simple(kind)}'

    def conditions(self):
        bound = []
        return ', '.join(self.condition(bound) for _ in range(self.r.choice((1, 1, 1, 2, 3)))), bound

    def variable(self, mutable):
        found = [(n, k) for scope in self.scopes for n, k, m in scope if m or not mutable]
        return self.r.choice(found) if found else ('m', 'model')

    def statement(self, depth=0):
        r = self.r
        plain = ('let', 'let', 'let', 'var', 'var', 'assign', 'assign', 'op', 'call', 'call', 'tuple', 'inout')
        deep = ('if', 'if', 'if', 'guard', 'switch', 'switch', 'switch', 'pairs', 'pairs', 'either', 'either', 'local', 'local', 'generic', 'for', 'for', 'while', 'repeat', 'do', 'do', 'defer', 'func', 'closure', 'closure', 'jump', 'throw', 'forcase')
        return getattr(self, 'make_' + r.choice(plain + deep if depth < 3 else plain + ('jump', 'throw')))(depth)

    def make_let(self, depth, word='let'):
        kind, n = self.kind(), self.name()
        v = self.value(kind)
        typed = f': {self.TYPES[kind]}' if v[0] in '.[(' or self.maybe(0.3) else ''
        self.scopes[-1].append((n, kind, word == 'var'))
        return f'{word} {n}{typed} = {v}'
    def make_var(self, depth): return self.make_let(depth, 'var')
    def make_assign(self, depth):
        n, kind = self.variable(not self.maybe(0.05))
        if kind == 'model': n, kind = n + self.r.choice(('.n', '.o', '[0]', '.t.0', '.l[1]')), 'int'
        elif kind == 'tup' and self.maybe(0.5): n, kind = n + '.0', 'int'
        elif kind not in self.VALUES: kind = 'int'
        return f'{n} = {self.value(kind)}'
    def make_op(self, depth):
        n, kind = self.variable(True)
        return f'{n}{".n" if kind == "model" else ".0" if kind == "tup" else ""} {self.r.choice(("+=", "+=", "-=", "*="))} {self.simple("arr" if kind == "arr" else "str" if kind == "str" else "int")}'
    def make_call(self, depth):
        return self.r.choice(('try th2(1)', '_ = try ta()', '_ = fi(i)', 'c.set(i)', 'oc?.set(1)', '_ = try? ta()', 'm.bump()', '_ = m.bump(2)', 'm.l.append(i)', '_ = ia.map { $0 }', 'later { }', '_ = try run { try ta() }', '_ = try runt { () throws(F) in try tf() }',
                              '_ = run { i }', '_ = oi.map { $0 + 1 }', 'try! th2(2)', 'th2(1)', '_ = ac.first?.up?.p', 'm.o? += 1', 'm.o = nil', 'fatalError()', 'dd2["a", default: 0] += 1', 'ac2[0].set(1)', 'i', 'fi(1)'))
    def make_tuple(self, depth):
        a, b = self.name(), self.name()
        word = self.r.choice(('let', 'var'))
        self.scopes[-1] += [(a, 'int', word == 'var'), (b, 'str', word == 'var')]
        return self.r.choice((f'{word} ({a}, {b}) = {self.simple("tup")}', f'{word} ({a}, {b}): (Int, String) = {self.simple("tup")}', f'{word} {a} = {self.simple("int")}, {b} = {self.simple("str")}'))
    def make_inout(self, depth):
        n, kind = self.variable(True)
        n += '.n' if kind == 'model' else '.0' if kind == 'tup' else ''
        return self.r.choice((f'inc(&{n})', f'with(&{n}) {{ $0 = {self.simple(kind if kind in self.VALUES and "." not in n else "int")} }}', f'with(&{n}) {{ inc(&$0) }}', 'swap(&m.n, &m.t.0)', 'withUnsafeMutablePointer(to: &m.n) { $0.pointee += 1 }'))
    def make_if(self, depth):
        c, bound = self.conditions()
        out = f'if {c} {self.block(depth, bound)}'
        while self.maybe(0.2):
            c, bound = self.conditions()
            out += f' else if {c} {self.block(depth, bound)}'
        return out + (f' else {self.block(depth)}' if self.maybe(0.4) else '')
    def make_guard(self, depth):
        c, bound = self.conditions()
        while 'let oi' in c:
            c, bound = self.conditions()
        self.scopes[-1] += bound
        return f'guard {c} else {{ {self.leave()} }}'
    def leave(self):
        return self.r.choice(('fatalError()', 'return', 'throw F.x') if not self.loops else ('continue', 'break', 'return', 'throw F.y(1)'))
    def make_switch(self, depth):
        kind = self.kind()
        out, label = [], self.name() if self.maybe(0.15) else ''
        self.loops.append((label, False))
        for _ in range(self.r.choice((1, 2, 2, 3))):
            text, bound = self.pattern(kind)
            body = self.block(depth, bound)[2:-2] or 'break'
            out.append(f'case {text}: {body}' + ('; fallthrough' if self.maybe(0.07) else ''))
        self.loops.pop()
        return (label + ': ' if label else '') + f'switch {self.simple(kind)} {{ {"; ".join(out)}' + (f'; default: {self.block(depth)[2:-2] or "break"} }}' if self.maybe(0.9) else ' }')
    def loop(self, depth, head, bound):
        label = self.name() if self.maybe(0.2) else ''
        self.loops.append((label, True))
        out = (label + ': ' if label else '') + head + ' ' + self.block(depth, bound)
        self.loops.pop()
        return out
    def make_for(self, depth):
        n, m = self.name(), self.name()
        head, bound = self.r.choice(((f'for {n} in ia', [(n, 'int', False)]), (f'for {n} in 0..<i', [(n, 'int', False)]), (f'for ({n}, {m}) in dd', [(n, 'str', False), (m, 'int', False)]), (f'for ({n}, {m}) in ia.enumerated()', [(n, 'int', False), (m, 'int', False)]),
                                     (f'for {n} in stride(from: 0, to: 9, by: 2)', [(n, 'int', False)]), (f'for var {n} in ia', [(n, 'int', True)]), (f'for {n} in sa where {n} != "a"', [(n, 'str', False)]), (f'for {n} in [1, 2, i]', [(n, 'int', False)]), (f'for _ in ac', []),
                                     (f'for {n}: Int in ia.reversed()', [(n, 'int', False)]), (f'for {n} in {self.simple("arr")} where b', [(n, 'int', False)])))
        return self.loop(depth, head, bound)
    def make_forcase(self, depth):
        n = self.name()
        head, bound = self.r.choice(((f'for case let {n}? in io2a', [(n, 'int', False)]), (f'for case .some(let {n}) in io2a where {n} > 1', [(n, 'int', False)]), (f'for case let {n} as C in ab', [(n, 'obj', False)]), (f'for case (let {n}, 1) in ia.enumerated()', [(n, 'int', False)]),
                                     (f'for case .one(let {n}) in [T.leaf, .one(1)]', [(n, 'int', False)]), (f'for case is C in ab', [])))
        return self.loop(depth, head, bound)
    def make_while(self, depth):
        c, bound = self.conditions()
        return self.loop(depth, f'while {c}', bound)
    def make_repeat(self, depth): return self.loop(depth, 'repeat', []) + f' while {self.simple("bool")}'
    def make_do(self, depth):
        typed = self.r.choice(('', '', '', '', '', '', ' throws(F)', ' throws(H)'))
        out = f'do{typed} {self.block(depth, most=4)}'
        for _ in range(self.r.choice((0, 1, 1, 2)) if typed == '' else 1):
            n = self.name()
            what, bound = self.r.choice((('', []), ('', []), (f' let {n}', []), (' F.x', []), (f' F.y(let {n})', [(n, 'int', False)]), (f' let {n} as F', [(n, 'err', False)]), (' is H', []), (f' F.z(a: let {n}, _) where {n} > 1', [(n, 'int', False)]), (' where b', []), (' .x', [])))
            use = '_ = error; ' if not what and self.maybe(0.5) else ''
            out += f' catch{what} {{ {use}{self.block(depth, bound)[2:-2]} }}'
        return out
    def make_defer(self, depth):
        loops, self.loops = self.loops, []
        out = 'defer { ' + self.r.choice(('m.n += 1', 'inc(&m.n)', 'let k = i; _ = k', 'if b { m.bump() }')) + ' }'
        self.loops = loops
        return out
    def make_func(self, depth):
        n, kind = self.name(), self.r.choice(('int', 'str', 'opt', 'arr'))
        loops, self.loops, p = self.loops, [], self.name()
        effect = self.r.choice(('', ' throws', ' throws', ' throws', ' throws(F)'))
        self.scopes.append([(p, 'int', False)])
        inner = '; '.join([self.statement(depth + 1) for _ in range(self.r.choice((0, 1, 2)))] + [f'return {self.simple(kind)}'])
        self.scopes.pop()
        self.loops = loops
        return f'func {n}(_ {p}: Int = 1){effect} -> {self.TYPES[kind]} {{ {inner} }}; _ = {"try " if effect else ""}{n}({self.r.choice(("", "2", "i"))})'
    def make_closure(self, depth):
        n, p, kind = self.name(), self.name(), self.r.choice(('int', 'str', 'opt', 'bool'))
        loops, self.loops = self.loops, []
        self.scopes.append([(p, 'int', False)])
        inner = '; '.join([self.statement(depth + 1) for _ in range(self.r.choice((0, 0, 1, 2)))] + [f'return {self.simple(kind)}'])
        self.scopes.pop()
        self.loops = loops
        t = self.TYPES[kind]
        return self.r.choice((f'let {n} = {{ ({p}: Int) -> {t} in {inner} }}; _ = {n}(1)', f'let {n}: (Int) throws -> {t} = {{ {p} in {inner} }}; _ = try {n}(1)', f'_ = ia.map {{ {p} in {inner} }}', f'_ = try ia.map {{ {p} -> {t} in {inner} }}', f'let {n}: [{t}] = try ia.map {{ {p} in {inner} }}; _ = {n}',
                              f'later {{ [c, k = i] in let {p} = k; _ = (c, {p}) }}', f'_ = ia.filter {{ {p} in {inner.replace("return " , "return ", 1)} }}', f'_ = try run {{ let {p} = 1; {inner} }}'))
    def make_pairs(self, depth):
        """A switch over two values."""
        a, b, out = self.kind(), self.kind(), []
        self.loops.append(('', False))
        for _ in range(self.r.choice((1, 2, 3))):
            texts, bound = [], []
            for kind in (a, b):
                text, new = self.pattern(kind)
                texts.append(text.split(' where ')[0].split(', ')[0] if '(' not in text else text.split(' where ')[0])
                bound += new
            out.append(f'case ({texts[0]}, {texts[1]}){self.r.choice(("", "", " where b"))}: {self.block(depth, bound)[2:-2] or "break"}')
        self.loops.pop()
        return f'switch ({self.simple(a)}, {self.simple(b)}) {{ {"; ".join(out)}; default: break }}'
    def make_either(self, depth):
        """`if` and `switch` as values."""
        kind, n, r = self.kind(), self.name(), self.r
        def branch(deep=True):
            v = self.simple(kind)
            if self.maybe(0.1): return r.choice(('fatalError()', 'throw F.x'))
            if deep and self.maybe(0.15): return f'if b {{ {branch(False)} }} else {{ {branch(False)} }}'
            return v
        if self.maybe(0.6):
            c, bound = self.conditions()
            self.scopes.append(bound)
            first = branch()
            self.scopes.pop()
            text = f'if {c} {{ {first} }} else ' + (f'if i > 2 {{ {branch()} }} else ' if self.maybe(0.3) else '') + f'{{ {branch()} }}'
        else:
            by = self.r.choice(('tree', 'opt', 'num', 'int', 'err'))
            text, bound = self.pattern(by)
            self.scopes.append(bound)
            text = f'switch {self.simple(by)} {{ case {text}: {branch()}; default: {branch()} }}'
            self.scopes.pop()
        t = self.TYPES[kind]
        self.scopes[-1].append((n, kind, False))
        return r.choice((f'let {n} = {text}', f'let {n}: {t} = {text}', f'let {n}: {t}; {n} = {text}', f'let {n}: {t}? = {text}', f'let {n} = {{ {text} }}()', f'let {n} = {{ () -> {t} in {text} }}()', f'let {n}: Any = {text}', f'func {n}f() throws -> {t} {{ {text} }}; let {n} = try {n}f()', f'let {n}: {t} = try {text}'))
    def make_local(self, depth):
        n, t, p, kind = self.name(), self.name().upper(), self.name(), self.r.choice(('int', 'str', 'opt', 'arr', 'tree'))
        k, v = self.TYPES[kind], self.simple(kind)
        plain = self.r.choice({'int': ('1', 'N.b.rawValue'), 'str': ('"q"',), 'opt': ('nil', '2'), 'arr': ('[]', '[3]'), 'tree': ('.leaf', '.two(.leaf, .one(2))')}[kind])
        self.scopes[-1].append((n, kind if self.r.random() < 0 else 'x', False))
        return self.r.choice((f'lazy var {n}: {k} = {v}; _ = {n}', f'lazy var {n} = {v}; _ = {n}', f'var {n}: {k} = {v} {{ didSet {{ m.n += 1; _ = oldValue }} }}; {n} = {v}', f'var {n}: {k} = {v} {{ willSet {{ _ = newValue; inc(&m.n) }} }}; {n} = {v}', f'var {n}: {k} {{ {v} }}; _ = {n}',
                              f'struct {t} {{ var {p}: {k} = {plain}; func get() -> {k} {{ {p} }} }}; let {n} = {t}(); _ = {n}.get()', f'struct {t} {{ let {p}: {k}; mutating func set() {{ self = {t}({p}: {plain}) }} }}; var {n} = {t}({p}: {v}); {n}.set()',
                              f'enum {t} {{ case {p}({k}), other; var it: {k}? {{ if case .{p}(let x) = self {{ return x }}; return nil }} }}; let {n} = {t}.{p}({v}); _ = {n}.it', f'final class {t}: A {{ var {p}: {k} = {plain}; override init() {{ super.init(); {p} = {plain} }} }}; let {n} = {t}(); {n}.{p} = {v}',
                              f'struct {t}<X> {{ var {p}: X; func map<Y>(_ f: (X) -> Y) -> {t}<Y> {{ {t}<Y>({p}: f({p})) }} }}; let {n} = {t}({p}: {v}).map {{ [$0] }}; _ = {n}.{p}', f'typealias {t} = [{k}]; let {n}: {t} = [{v}]; _ = {n}.first'))
    def make_generic(self, depth):
        n, p, kind = self.name(), self.name(), self.r.choice(('int', 'str', 'obj', 'model'))
        v = self.simple(kind)
        return self.r.choice((f'func {n}<X>(_ {p}: X) -> X {{ let y = {p}; return y }}; _ = {n}({v})', f'func {n}<X: Equatable>(_ {p}: X, _ q: X) -> Bool {{ if {p} == q {{ return true }}; return [{p}].contains(q) }}; _ = {n}({v}, {v})',
                              f'func {n}<X: Sequence>(_ {p}: X) -> Int where X.Element == Int {{ var t = 0; for x in {p} {{ t += x }}; return t }}; _ = {n}({self.simple("arr")})', f'func {n}<X>(_ {p}: X, _ f: (X) throws -> Bool) rethrows -> X? {{ if try f({p}) {{ return {p} }}; return nil }}; _ = {n}({v}) {{ _ in b }}',
                              f'func {n}<X: Q>(_ {p}: X) -> Int {{ {p}.p + {p}.q }}; _ = {n}(aq)', f'func {n}(_ {p}: some P) -> Int {{ {p}.p }}; _ = {n}(ap) + {n}(c)', f'func {n}(_ {p}: {self.TYPES[kind]}...) -> Int {{ {p}.count }}; _ = {n}({v}, {v}) + {n}()',
                              f'func {n}<X, Y: Error>(_ {p}: () throws(Y) -> X) throws(Y) -> X {{ try {p}() }}; _ = {n} {{ {v} }}', f'_ = ia.lazy.map {{ {p} in ({p}, {v}) }}.filter {{ $0.0 > 1 }}.first', f'let {n} = ia.sorted {{ $0 > $1 }}.map {{ {p} in "\\({p}) \\({v})" }}; _ = {n}',
                              f'_ = ia.reduce(into: [:]) {{ $0[$1, default: 0] += {self.simple("int")} }} as [Int: Int]', f'let {n} = zip(ia, sa).map {{ {p}, q in q + "\\({p})" }}; _ = {n}', f'_ = ia.reduce(0) {{ {p}, q in if q > 1 {{ return {p} }}; return {p} + q }}'))
    def make_jump(self, depth):
        labels = [l for l, _ in self.loops if l]
        word = self.r.choice(('break', 'continue') if any(x for _, x in self.loops) else ('break',)) if self.loops else 'return'
        return f'if b {{ {word}{" " + self.r.choice(labels) if labels and word != "return" and self.maybe(0.7) else ""} }}'
    def make_throw(self, depth): return self.r.choice(('throw F.x', 'if b { throw F.y(i) }', 'if b { throw H() }', 'if b { throw f1 }', 'if b { throw F.z(a: i, nil) }'))


def bodies(seed, count=300):
    out = []
    for k in range(count):
        r = random.Random(seed * 100003 + k)
        body = Body(r)
        text = '; '.join(body.statement() for _ in range(r.choice((1, 2, 3, 4))))
        effect = r.choice(('throws',) * 8 + ('throws(F)', ''))
        out.append(f'func u{k}({PARAMETERS}) {effect} {{ var m = M(); let e = T.leaf, f1 = F.x, io2a: [Int?] = [1], ab: [A] = []; var dd2 = dd, ac2 = ac; _ = (m, e, f1, io2a, ab); dd2 = [:]; ac2 = []; {text} }}')
    return out


def program(form):
    if form[0] == 's':
        return PRELUDE + CHAIN_PRELUDE + STATEMENT_PRELUDE + '\n'.join(bodies(int(form[1:]))) + '\n'
    if form[0] == 'r':
        return PRELUDE + MIXED_PRELUDE + '\n'.join(mixed(int(form[1:]))) + '\n'
    if form[0] == 'o':
        sets, lines = overloaded(int(form[1:]))
        return PRELUDE + PAIR_PRELUDE + '\n'.join(sets + lines) + '\n'
    if form[0] == 'k':
        return PRELUDE + JOINED_PRELUDE + '\n'.join(joined(int(form[1:]))) + '\n'
    prelude, number = PRELUDE, int(form.lstrip('actvp'))
    if form[0] in 'vp':
        prelude += USE_PRELUDE
        rows = USED
        values, make = (PATTERNS, MATCHED[number]) if form[0] == 'p' else (USES[number], lambda t, u: used(number, t, u))
    elif form.startswith('t'):
        prelude += TYPE_PRELUDE
        rows, values, make = MATRIX, MATRIX, BETWEEN[number]
    elif form[0] == 'a':
        rows, values, make = DEPENDED, DEPENDING, lambda v, w: dependent(number, v, w)
    elif number in PAIRS:
        prelude += PAIR_PRELUDE
        rows, values, make = VALUES, VALUES, PAIRS[number]
    elif form.startswith('c'):
        prelude += CHAIN_PRELUDE
        rows, values, make = CHAIN_TYPES, CHAIN_VALUES, WANTED[number]
    else:
        rows, values, make = TYPES, VALUES, WANTED[number]
    around = '_ i: Int, _ b: Bool, _ c: C, _ oi: Int?, _ oc: C?' if form[0] in 'tvp' else PARAMETERS
    return prelude + '\n'.join(f'func u{r}_{k}({around}) throws {{ {make(row, v)} }}' for r, row in enumerate(rows) for k, v in enumerate(values)) + '\n'


HERE = os.path.dirname(os.path.abspath(__file__))
TARGET = ['-enable-experimental-feature', 'Embedded', '-target', 'x86_64-unknown-none-elf', '-parse-as-library']


def run(command, seconds):
    """Its output, or what there was of it when the time was up."""
    try:
        r = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=seconds)
        return r.stdout.decode(errors='replace'), r.stderr.decode(errors='replace')
    except subprocess.TimeoutExpired:
        sys.exit('more than %d s: %s' % (seconds, ' '.join(command[:3])))


def errors(text):
    out = {}
    for m in re.finditer(r'\.swift:(\d+):\d+: error: (.*)', text):
        out.setdefault(int(m[1]), m[2])
    return out


def statement(line):
    return line.split('ac2 = []; ' if 'ac2 = []; ' in line else ' throws { ', 1)[-1].rstrip(' }')


def compare(form, folder):
    path = os.path.join(folder, 'pairs.swift')
    lines = program(form).split('\n')

    def write():
        with open(path, 'w') as f:
            f.write('\n'.join(lines))
    facts = [os.environ.get('FACTS', 'build/oracle/swallow-facts'), '-D', 'SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', '-D', 'SWIFT_STDLIB_HAS_STDIN',
             '--expressions', '--facts', 'main', '--module', 'SwiftShims', 'lib/swallow/shims/SwiftShims.swift', '--module', 'Swift', '@build/oracle/Swift.list',
             '--module', 'main', path]
    print('== form', form, flush=True)
    write()
    while True:
        text = run(['swiftc', '-frontend', '-typecheck', '-diagnostic-style=llvm', *TARGET, path], 300)[1]
        crash = re.search(r'TypeCheckFunctionBodyRequest.*swift:(\d+):\d+\)', text)
        if not crash:
            break
        print('swiftc crashes on:', statement(lines[int(crash[1]) - 1]))
        lines[int(crash[1]) - 1] = ''
        write()
    slow = [n for n, e in errors(text).items() if 'in reasonable time' in e]
    if slow:
        # Then swiftc has no answer to compare with.
        print(len(slow), 'statements take swiftc too long')
        text = '\n'.join(t for t in text.split('\n') if not any('.swift:%d:' % n in t for n in slow))
        for n in slow:
            lines[n - 1] = ''
        write()
    said = run(facts + ['--quiet'], 300)[1]
    if said.count(': error: ') >= 10000:
        sys.exit('10,000 errors: Swallow reports no more, so this form has to be two')
    theirs, ours = errors(text), errors(said)
    if any(not lines[n - 1].startswith('func u') for n in theirs):
        sys.exit('swiftc refuses the declarations: ' + str(theirs))
    for n in sorted(set(theirs) - set(ours)):
        print('silent:', statement(lines[n - 1]), '|', theirs[n])
    def salvaged(n):
        """Whether swiftc finds an answer only in its second attempt, which looks for what to report."""
        with open(path, 'w') as f:
            f.write('\n'.join(t for k, t in enumerate(lines, 1) if k == n or not t.startswith('func u')))
        return 'Attempting to salvage' in ''.join(run(['swiftc', '-frontend', '-typecheck', '-debug-constraints', *TARGET, path], 300))
    only = sorted(set(ours) - set(theirs))
    for n in only:
        print('ours:', statement(lines[n - 1]), '|', ours[n] + (" (swiftc's second attempt)" if len(only) <= 40 and salvaged(n) else ''))
    print(f'{len(theirs)} refused by swiftc, {len(set(theirs) & set(ours))} of them by both, {len(set(ours) - set(theirs))} only by Swallow', flush=True)
    # The trees of what both accept, each line where it was.
    for n in set(theirs) | set(ours):
        lines[n - 1] = ''
    write()
    x, y, tool = path + '.x', path + '.y', os.path.join(HERE, 'expressions.py')
    run([sys.executable, tool, 'facts', x, '--usrs', 'build/oracle/Swift.usrs', '--module', 'main', '--flag=-parse-as-library', path], 600)
    with open(y, 'w') as f:
        f.write(run(facts, 300)[0])
    text = run([sys.executable, tool, 'diff', x, y, '--show', '100000', '--allow', os.path.join(HERE, 'allow-expressions.txt')], 300)[0].split('\n')
    source, seen = '\n'.join(lines).encode(), set()
    for k, line in enumerate(text):
        m = re.search(r'\.swift:(\d+)(?:-\d+)?\t(\w+)$', line)
        if not m:
            continue
        n = source.count(b'\n', 0, int(m[1]))
        if n not in seen:
            seen.add(n)
            print('differs: ' + statement(lines[n]), m[2], *(t.strip().replace(path, 'pairs.swift') for t in text[k + 1:k + 3]), sep=' | ')
    total = next((t for t in reversed(text) if t.endswith(' different')), 'no facts')
    print(total, 'facts, in', len(seen), 'statements', flush=True)
    return not seen and not set(theirs) ^ set(ours) and total != 'no facts'


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('forms', nargs='*')
    a.add_argument('--write', nargs=2, metavar=('FORM', 'OUT'))
    a.add_argument('--list', action='store_true')
    o = a.parse_args()
    if o.list:
        print('rN a statement with an expression of up to three levels')
        for n, f in {**WANTED, **{'c%d' % n: f for n, f in WANTED.items()}, **PAIRS, **{'a%d' % n: lambda v, w, n=n: dependent(n, v, w) for n in range(2 * len(DEPENDENT))}, **{'t%d' % n: f for n, f in BETWEEN.items()}, **{'p%d' % n: f for n, f in MATCHED.items()},
                     **{'v%d' % n: lambda t, u, n=n: used(n, t, u) for n in USES}}.items():
            print(n, f('TYPE', 'VALUE') if n not in PAIRS and str(n)[0] not in 'atpv' else f('VALUE', 'OTHER') if n in PAIRS else f('TYPE', 'OTHER'))
    elif o.write:
        with open(o.write[1], 'w') as f:
            f.write(program(o.write[0]))
    elif o.forms:
        os.environ['PATH'] = oracle.TOOLCHAIN + ':' + os.environ['PATH']
        os.chdir(os.path.join(HERE, '../../..'))
        with tempfile.TemporaryDirectory() as folder:
            sys.exit(0 if all([compare(f, folder) for f in o.forms]) else 1)
    else:
        a.error('forms, --write or --list')


main()
