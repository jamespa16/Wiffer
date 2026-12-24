#!/usr/bin/env python3
"""Every value where every type is wanted, and every pair of values, in many places: does
Swallow refuse what swiftc refuses, and are the typed trees of the rest the same?

  pairs.py FORM...             compares those forms, one line for each statement that differs
  pairs.py --write FORM OUT    writes a form's program, one function a line
  pairs.py --list              the forms: 0-15, c0-c15 (optional chains), 20-39 (pairs) and
                               t0-t9 (every type where every other one is wanted)

There is nothing random in it: a form's number is its seed. After compare.sh build and a run
of compare.sh x:... (for build/oracle/Swift.usrs); FACTS=another binary. About a minute and
250 MB for a form. `silent` is what only swiftc refuses, `ours` what only Swallow does.
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile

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


def bracketed(t):
    return '(' + t + ')' if '->' in t else t


def escaping(t):
    return '@escaping ' + t if '->' in t and not t.endswith('?') else t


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


def program(form):
    prelude, number = PRELUDE, int(form.lstrip('ct'))
    if form.startswith('t'):
        prelude += TYPE_PRELUDE
        rows, values, make = MATRIX, MATRIX, BETWEEN[number]
    elif number in PAIRS:
        prelude += PAIR_PRELUDE
        rows, values, make = VALUES, VALUES, PAIRS[number]
    elif form.startswith('c'):
        prelude += CHAIN_PRELUDE
        rows, values, make = CHAIN_TYPES, CHAIN_VALUES, WANTED[number]
    else:
        rows, values, make = TYPES, VALUES, WANTED[number]
    return prelude + '\n'.join(f'func u{r}_{k}({PARAMETERS}) throws {{ {make(row, v)} }}' for r, row in enumerate(rows) for k, v in enumerate(values)) + '\n'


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
    return line.split(' throws { ', 1)[-1].rstrip(' }')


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
    theirs, ours = errors(text), errors(run(facts + ['--quiet'], 300)[1])
    if any(not lines[n - 1].startswith('func u') for n in theirs):
        sys.exit('swiftc refuses the declarations: ' + str(theirs))
    for n in sorted(set(theirs) - set(ours)):
        print('silent:', statement(lines[n - 1]), '|', theirs[n])
    for n in sorted(set(ours) - set(theirs)):
        print('ours:', statement(lines[n - 1]), '|', ours[n])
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
            print('differs:', statement(lines[n]), '|', m[2], text[k + 1].strip(), '|', text[k + 2].strip())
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
        for n, f in {**WANTED, **{'c%d' % n: f for n, f in WANTED.items()}, **PAIRS, **{'t%d' % n: f for n, f in BETWEEN.items()}}.items():
            print(n, f('TYPE', 'VALUE') if n not in PAIRS and str(n)[0] != 't' else f('VALUE', 'OTHER') if n in PAIRS else f('TYPE', 'OTHER'))
    elif o.write:
        with open(o.write[1], 'w') as f:
            f.write(program(o.write[0]))
    elif o.forms:
        os.chdir(os.path.join(HERE, '../../..'))
        with tempfile.TemporaryDirectory() as folder:
            sys.exit(0 if all([compare(f, folder) for f in o.forms]) else 1)
    else:
        a.error('forms, --write or --list')


main()
