#!/usr/bin/env python3
# Writes functions with random expressions and statements of every kind, for generated.sh:
# expressions.py FILE SEED [COUNT]. The same for a seed. An expression is made for the type
# that is wanted, so that most of them are right; generated.sh takes the others out.
import random, sys

DECLS = '''\
protocol P { var p: Int { get }; func q(_ x: Int) -> String; static func make() -> Self }
struct S: P { var p = 1, s = "", o: Int? = nil; var c = C(); var both: (Int, String) { get { (p, s) } set { (p, s) = newValue } }; func q(_ x: Int) -> String { s }; static func make() -> S { S() }; mutating func grow(_ n: Int = 1) -> Int { p += n; return p }; subscript(i: Int) -> String { get { s } set { s = newValue } } }
class C { var n = 0; var name: String? = nil; var kid: C? = nil; var box = S(); init() {}; init(_ n: Int) { self.n = n }; func f(_ x: Int = 2) -> Int { n + x }; func me() -> Self { self }; class func new() -> C { C() } }
final class D: C, P { var s = "", hook: ((Int) -> Int)? = nil; var p: Int { n }; func q(_ x: Int) -> String { s }; static func make() -> Self { fatalError() }; override func f(_ x: Int = 3) -> Int { super.f(x) } }
enum E { case a, b(Int), c(S), d(C?) }
enum F: Error { case x, y(Int) }
struct G<T> { var v: T; var w: T?; init(_ v: T) { self.v = v }; func map<U>(_ f: (T) throws(F) -> U) throws(F) -> U { try f(v) }; mutating func set(_ x: T) -> T { let o = v; v = x; return o } }
enum H<T> { case one(T), two(T, Int), none; var get: T? { if case .one(let x) = self { return x }; return nil }; func or(_ x: T) -> T { switch self { case .one(let y), .two(let y, _): return y; case .none: return x } } }
struct K<T> { var v: T, o: T?, t: (T, Int), l: [T], h: H<T>; init(_ x: T) { v = x; o = x; t = (x, 1); l = [x]; h = .one(x) }; var c: T { get { v } set { v = newValue } }; subscript(i: Int) -> T { get { l[i] } set { l[i] = newValue } }; func f(_ x: T) -> T { x }; func with(_ f: (T) -> T) -> T { f(v) } }
func mayFail(_ x: Int) throws(F) -> Int { if x > 3 { throw .y(x) }; return x }
func fails<T>(_ x: T) throws(F) -> T { throw .x }
func same<T>(_ x: T) -> T { x }
func pick<T>(_ a: T, _ b: @autoclosure () -> T, _ q: Bool = true) -> T { q ? a : b() }
func call<A, B>(_ x: A, _ f: (A) -> B) -> B { f(x) }
func keep(_ f: @escaping (Int) -> Int) -> (Int) -> Int { f }
func open<T: P>(_ x: T) -> Int { x.p }
func change<T>(_ x: inout T, _ y: T) -> Bool { x = y; return true }
func many(_ x: Int..., last: String = "l") -> Int { x.count }
'''
VARS = {'Int': 'i', 'String': 's', 'Bool': 'b', 'S': 'st', 'C': 'c', 'D': 'd', 'any P': 'p', 'E': 'e', 'X': 'x', 'Int?': 'oi', 'String?': 'os', 'S?': 'ost',
        'C?': 'oc', 'D?': 'od', 'X?': 'ox', '(any P)?': 'op', '[Int]': 'ai', '[String]': 'as_', 'G<X>': 'gx', 'G<Int>': 'gi', '(Int, String)': 't', '(X, C?)': 'tx',
        '(Int) -> Int': 'f', '[X]': 'ax', '(X) -> X': 'fx', '[String: Int]': 'dict',
        '((Int) -> Int)?': 'off', '[(Int) -> Int]': 'af', '(Int, (Int) -> Int)': 'tf', 'K<(Int) -> Int>': 'kf', 'H<(Int) -> Int>': 'hf', 'K<(X) -> X>': 'kx', '() -> (Int, String)': 'ft', 'K<() -> (Int, String)>': 'kt'}
def inner(t): return t[1:-2] if t.startswith('(') and t.endswith(')?') else t[:-1]

class Gen:
    def __init__(self, r): self.r, self.k, self.locals, self.muts, self.throws, self.depth = r, 0, [], [], False, 0
    def new(self): self.k += 1; return f'l{self.k}'
    def leaf(self, t):
        own = [n for n, x in self.locals if x == t]
        if own and self.r.random() < .5: return self.r.choice(own)
        return VARS[t]
    def e(self, t, d=3):
        'An expression of the type.'
        r = self.r
        if d <= 0 or r.random() < .18: return self.leaf(t)
        e = lambda x: self.e(x, d - 1)
        q = lambda x: self.quiet(x, d - 1) # where nothing can be thrown
        c = [lambda: self.leaf(t), lambda: f'same({e(t)})', lambda: f'({e("Bool")} ? {e(t)} : {e(t)})', lambda: f'pick({e(t)}, {q(t)})', lambda: f'pick({e(t)}, {q(t)}, {e("Bool")})',
             lambda: f'G({e(t)}).v', lambda: self.call(t, d)]
        if self.throws: c += [lambda: f'(try fails({e(t)}))']
        if t + '?' in VARS:
            o = t + '?'
            c += [lambda: f'({e(o)} ?? {q(t)})', lambda: f'{self.chain(o, d - 1)}!', lambda: f'(try? fails({e(t)}))!']
        if t.endswith('?'):
            u = inner(t)
            c += [lambda: e(u), lambda: 'nil as ' + t, lambda: f'(try? fails({e(u)}))', lambda: f'{self.paren(e(t))}.map {{ same($0) }}', lambda: f'G({e(u)}).w']
            c += [lambda: e(u)]
        more = {
            'Int': [lambda: str(r.randrange(9)), lambda: f'({e("Int")} + {e("Int")})', lambda: f'{e("S")}.p', lambda: f'{e("C")}.n', lambda: f'{e("any P")}.p', lambda: f'open({e("S")})', lambda: f'open({e("D")})',
                    lambda: f'{e("C")}.f()', lambda: f'{e("D")}.f({e("Int")})', lambda: f'{self.paren(e("(Int) -> Int"))}({e("Int")})', lambda: f'{e("(Int, String)")}.0', lambda: f'{e("[Int]")}.count',
                    lambda: f'many({e("Int")}, {e("Int")})', lambda: f'many(last: {e("String")})', lambda: f'keep {{ $0 + {q("Int")} }}({e("Int")})', lambda: f'st.grow({e("Int")})', lambda: 'st.grow()', lambda: f'{e("C")}.box.p', lambda: f'{e("S")}.c.f()', lambda: f'{e("C")}.box.both.0', lambda: f'{e("K<(Int) -> Int>")}.v({e("Int")})', lambda: f'{e("K<(Int) -> Int>")}.t.0({e("Int")})', lambda: f'kf[{e("Int")}]({e("Int")})']
                   + ([lambda: f'(try mayFail({e("Int")}))', lambda: f'(try gi.map {{ (y) throws(F) in try mayFail(y) }})'] if self.throws else []),
            'String': [lambda: r.choice(['"a"', '""']), lambda: f'{e("S")}.s', lambda: f'{e("D")}.s', lambda: f'{e("S")}[{e("Int")}]', lambda: f'{e("any P")}.q({e("Int")})', lambda: f'"<\\({e("Int")})>"', lambda: f'({e("String")} + {e("String")})', lambda: f'{e("(Int, String)")}.1', lambda: f'{e("S")}.both.1'],
            'Bool': [lambda: r.choice(['true', 'false']), lambda: f'({e("Int")} > {e("Int")})', lambda: f'({e("String?")} == nil)', lambda: f'({e("Bool")} && {q("Bool")})', lambda: f'!{e("Bool")}', lambda: f'({e("C")} is D)', lambda: f'({e("any P")} is S)', lambda: f'({e("C?")} === {e("C?")})', lambda: f'({e("String")} == {e("String")})', lambda: f'change(&st.s, {e("String")})', lambda: f'change(&c.kid, {e("C?")})', lambda: f'change(&ox, {e("X?")})', lambda: f'change(&t.1, {e("String")})', lambda: f'({e("X?")} == nil)', lambda: f'({e("((Int) -> Int)?")} == nil)', lambda: f'change(&kf.v, {e("(Int) -> Int")})', lambda: f'change(&kf.c, {e("(Int) -> Int")})', lambda: f'change(&kf.t.0, {e("(Int) -> Int")})', lambda: f'change(&kf[{e("Int")}], {e("(Int) -> Int")})', lambda: f'change(&off, {e("((Int) -> Int)?")})', lambda: f'change(&tf.1, {e("(Int) -> Int")})'],
            'S': [lambda: 'S()', lambda: f'S(p: {e("Int")})', lambda: f'S(s: {e("String")}, o: {e("Int?")})', lambda: f'{e("C")}.box', lambda: 'S.make()', lambda: f'({e("any P")} as! S)', lambda: f'S(c: {e("C")})'],
            'C': [lambda: 'C()', lambda: f'C({e("Int")})', lambda: f'{e("S")}.c', lambda: e('D'), lambda: 'C.new()', lambda: f'{e("C")}.me()', lambda: f'{e("C")}.kid!'],
            'D': [lambda: 'D()', lambda: f'D({e("Int")})', lambda: f'({e("C")} as! D)', lambda: f'{e("D")}.me()'],
            'any P': [lambda: e('S'), lambda: e('D')],
            'E': [lambda: 'E.a', lambda: f'E.b({e("Int")})', lambda: f'E.c({e("S")})', lambda: f'E.d({e("C?")})', lambda: f'call({e("Int")}, E.b)'],
            'X': [lambda: f'{e("G<X>")}.v', lambda: f'{self.paren(e("(X) -> X"))}({e("X")})', lambda: f'gx.set({e("X")})', lambda: f'{e("(X, C?)")}.0', lambda: f'{e("[X]")}[{e("Int")}]'],
            'Int?': [lambda: f'{e("S")}.o', lambda: f'{self.chain("C?", d - 1)}?.n', lambda: f'{self.chain("S?", d - 1)}?.p', lambda: f'{self.chain("C?", d - 1)}?.kid?.box.o', lambda: f'{self.chain("(any P)?", d - 1)}?.p', lambda: f'{e("[String: Int]")}[{e("String")}]', lambda: f'{e("D")}.hook?({e("Int")})', lambda: f'oc?.box.grow()', lambda: f'{e("K<(Int) -> Int>")}.o?({e("Int")})', lambda: f'{self.chain("((Int) -> Int)?", d - 1)}?({e("Int")})', lambda: f'hf.get?({e("Int")})'],
            'String?': [lambda: f'{e("C")}.name', lambda: f'{self.chain("C?", d - 1)}?.name', lambda: f'{self.chain("S?", d - 1)}?.s', lambda: f'{self.chain("D?", d - 1)}?.kid?.name', lambda: f'{self.chain("S?", d - 1)}?[{e("Int")}]'],
            'S?': [lambda: f'({e("any P")} as? S)', lambda: f'{self.chain("C?", d - 1)}?.box'],
            'C?': [lambda: f'{e("C")}.kid', lambda: f'{self.chain("C?", d - 1)}?.kid', lambda: e('D?'), lambda: f'{e("(X, C?)")}.1'],
            'D?': [lambda: f'({e("C")} as? D)', lambda: f'({e("C?")} as? D)', lambda: f'({e("any P")} as? D)'],
            'X?': [lambda: f'{e("G<X>")}.w', lambda: f'{e("[X]")}.first'],
            '(any P)?': [lambda: e('S?'), lambda: e('D?')],
            '[Int]': [lambda: f'[{e("Int")}, {e("Int")}]', lambda: '[]', lambda: f'{e("[Int]")}.map {{ $0 + {q("Int")} }}', lambda: f'({e("[Int]")} + {e("[Int]")})'],
            '[String]': [lambda: f'[{e("String")}]', lambda: f'{e("[Int]")}.map {{ _ in {q("String")} }}'],
            '[X]': [lambda: f'[{e("X")}, {e("X")}]', lambda: f'{e("[X]")}.filter {{ _ in {q("Bool")} }}'],
            '[String: Int]': [lambda: f'[{e("String")}: {e("Int")}]', lambda: '[:]'],
            'G<X>': [lambda: f'G({e("X")})', lambda: f'G<X>({e("X")})'], 'G<Int>': [lambda: f'G({e("Int")})'],
            '(Int, String)': [lambda: f'({e("Int")}, {e("String")})', lambda: f'{e("S")}.both', lambda: f'c.box.both', lambda: f'{self.paren(e("() -> (Int, String)"))}()', lambda: f'{e("K<() -> (Int, String)>")}.v()'],
            '(X, C?)': [lambda: f'({e("X")}, {e("C?")})', lambda: f'({e("X")}, {e("C")})'],
            '((Int) -> Int)?': [lambda: f'{e("D")}.hook', lambda: f'{e("K<(Int) -> Int>")}.o', lambda: f'{e("H<(Int) -> Int>")}.get', lambda: f'{e("[(Int) -> Int]")}.first', lambda: f'{self.chain("D?", d - 1)}?.hook'],
            '[(Int) -> Int]': [lambda: f'[{e("(Int) -> Int")}, {e("(Int) -> Int")}]', lambda: f'{e("K<(Int) -> Int>")}.l', lambda: f'{e("[Int]")}.map {{ (y) -> (Int) -> Int in {{ $0 + y }} }}'],
            '(Int, (Int) -> Int)': [lambda: f'({e("Int")}, {e("(Int) -> Int")})'],
            'K<(Int) -> Int>': [lambda: f'K({e("(Int) -> Int")})'], 'K<(X) -> X>': [lambda: f'K({e("(X) -> X")})'], 'K<() -> (Int, String)>': [lambda: f'K({e("() -> (Int, String)")})'],
            'H<(Int) -> Int>': [lambda: f'{e("K<(Int) -> Int>")}.h', lambda: f'H.one({e("(Int) -> Int")})', lambda: f'H.two({e("(Int) -> Int")}, {e("Int")})', lambda: 'H<(Int) -> Int>.none'],
            '() -> (Int, String)': [lambda: f'{{ {q("(Int, String)")} }}', lambda: f'{e("K<() -> (Int, String)>")}.v', lambda: f'{e("K<() -> (Int, String)>")}.t.0'],
            '(Int) -> Int': [lambda: f'{e("K<(Int) -> Int>")}.v', lambda: f'{e("K<(Int) -> Int>")}.c', lambda: f'{e("K<(Int) -> Int>")}.t.0', lambda: f'{e("K<(Int) -> Int>")}[{e("Int")}]', lambda: f'kf.f({e("(Int) -> Int")})', lambda: f'kf.with {{ f in {{ f($0) + 1 }} }}', lambda: f'{e("H<(Int) -> Int>")}.or({e("(Int) -> Int")})', lambda: f'{e("(Int, (Int) -> Int)")}.1', lambda: f'{e("[(Int) -> Int]")}[{e("Int")}]', lambda: f'kf.h.get!',
                lambda: f'{{ $0 + {q("Int")} }}', lambda: f'keep {{ (y: Int) in y + {q("Int")} }}', lambda: f'{e("C")}.f', lambda: f'({e("D")}.hook ?? {q("(Int) -> Int")})', lambda: 'same', lambda: f'{{ [n = {e("Int")}, weak c] y in n + y + (c?.n ?? 0) }}'],
            '(X) -> X': [lambda: f'{e("K<(X) -> X>")}.v', lambda: f'kx.f({e("(X) -> X")})', lambda: f'{e("K<(X) -> X>")}.t.0', lambda: '{ $0 }', lambda: f'{{ _ in {q("X")} }}', lambda: 'same'],
        }.get(t, [])
        return r.choice(c + more * 2)()
    def quiet(self, t, d):
        old, self.throws = self.throws, False
        x = self.e(t, d); self.throws = old
        return x
    def chain(self, t, d):
        'An expression that is optional by itself.'
        x = self.e(t, d); u = t[:-1]
        return f'({x} as {t})'
    def paren(self, x): return x if x.replace('_', 'a').isalnum() else f'({x})'
    def call(self, t, d):
        a = self.r.choice(list(VARS))
        if '->' in a or '->' in t: return f'same({self.e(t, d - 1)})'
        n = self.new(); self.locals.append((n, a)); body = self.quiet(t, d - 1); self.locals.pop()
        return f'call({self.e(a, d - 1)}) {{ ({n}: {a}) -> {t} in {body} }}'
    def statements(self, d, inLoop=False):
        r, out, had = self.r, [], len(self.locals)
        for _ in range(r.randrange(1, 4)):
            t = r.choice(list(VARS)); k = r.randrange(16)
            if k < 4:
                n = self.new(); x = self.e(t); out.append(f'{r.choice(["let", "let", "var"])} {n}: {t} = {x}'); self.locals.append((n, t))
            elif k < 6:
                x = self.e(t); out.append(f'{VARS[t]} = {x if x != VARS[t] else "same(" + x + ")"}')
            elif k == 6: out.append(self.r.choice([lambda: f'st.both = {self.e("(Int, String)")}', lambda: f'c.kid?.name = {self.e("String?")}', lambda: f'c.box[{self.e("Int")}] = {self.e("String")}', lambda: f'{self.e("C", 2)}.n += {self.e("Int")}',
                lambda: f'(i, s) = {self.e("(Int, String)")}', lambda: f'ax[{self.e("Int")}] = {self.e("X")}', lambda: f'dict[{self.e("String")}] = {self.e("Int?")}', lambda: f'oc?.box.c.n = {self.e("Int")}', lambda: f'gx.w = {self.e("X?")}', lambda: f'swap(&ox, &gx.w)', lambda: f'od?.hook = {self.e("(Int) -> Int")}', lambda: f'kf.v = {self.e("(Int) -> Int")}', lambda: f'kf.o = {self.e("((Int) -> Int)?")}', lambda: f'kf.t = ({self.e("(Int) -> Int")}, 1)', lambda: f'kf[{self.e("Int")}] = {self.e("(Int) -> Int")}', lambda: f'kf.h = {self.e("H<(Int) -> Int>")}', lambda: f'kt.v = {self.e("() -> (Int, String)")}', lambda: f'switch {self.e("H<(Int) -> Int>")} {{ case .one(let q): i = q(i); case .two(let q, 3): i = q(1); case let .two(q, w): f = q; i += w; case .none: break }}', lambda: f'if case .two(let q, let w) = {self.e("H<(Int) -> Int>")} {{ i = q(w) }}'])())
            elif k == 7: out.append(f'_ = ({self.e(t)}) as {t}')
            elif k < 10 and d > 0:
                o = r.choice([x for x in VARS if x.endswith('?')]); n = self.new(); x = self.e(o, 2); u = inner(o)
                self.locals.append((n, u)); a = self.statements(d - 1, inLoop); self.locals.pop()
                out.append(f'if let {n} = ({x} as {o}), ({self.e("Bool", 2)}) {{ {a} }}' + (f' else {{ {self.statements(d - 1, inLoop)} }}' if r.random() < .5 else ''))
            elif k == 10 and d > 0: out.append(f'if ({self.e("Bool")}) {{ {self.statements(d - 1, inLoop)} }} else {{ {self.statements(d - 1, inLoop)} }}')
            elif k == 11 and d > 0:
                n = self.new(); a, u = r.choice([('[Int]', 'Int'), ('[X]', 'X'), ('[String]', 'String')]); x = self.e(a, 2)
                self.locals.append((n, u)); out.append(f'for {n} in ({x} as {a}) {{ {self.statements(d - 1, True)} }}'); self.locals.pop()
            elif k == 12 and d > 0:
                old, self.throws = self.throws, True; a = self.statements(d - 1, inLoop); self.throws = old
                out.append(f'do throws(F) {{ {a}; i = try mayFail(i) }} catch {{ {self.statements(d - 1, inLoop)} }}')
            elif k == 13 and d > 0: out.append(f'defer {{ i += {self.quiet("Int", 2)} }}')
            elif k == 14 and d > 0:
                n = self.new(); out.append(f'func {n}() -> {t} {{ {self.quiet(t, 2)} }}; {VARS[t]} = {n}()')
            elif k == 15:
                o = r.choice([x for x in VARS if x.endswith('?')]); n = self.new(); x = self.e(o, 2); u = inner(o)
                out.append(f'guard let {n} = ({x} as {o}) else {{ {"continue" if inLoop else "RETURN"} }}'); self.locals.append((n, u))
        del self.locals[had:]
        return '; '.join(out or ['i += 1'])

def function(r, i):
    g = Gen(r); t = r.choice(list(VARS)); g.throws = r.random() < .3
    def text(x): return '@escaping ' + x if x.startswith('(') and x.split(' -> ')[0].count('(') == x.split(' -> ')[0].count(')') and ' -> ' in x else x
    names = '; '.join(f'var {n} = {n}' for n in VARS.values())
    head = f'func f{i}<X>(' + ', '.join(f'_ {n}: {text(x)}' for x, n in VARS.items()) + f'){" throws(F)" if g.throws else ""} -> {t if "->" not in t else "(" + t + ")"}'
    a = g.statements(2); back = f'return {g.e(t)}'
    a = a.replace('RETURN', f'return {VARS[t]}')
    return f'{head} {{ {names}; {a}; {back} }}'

def main():
    out, seed = sys.argv[1], int(sys.argv[2]); count = int(sys.argv[3]) if len(sys.argv) > 3 else 200
    r = random.Random(seed)
    with open(out, 'w') as f:
        f.write(DECLS)
        for i in range(count): f.write(function(r, i) + '\n')
main()
