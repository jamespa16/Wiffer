#!/usr/bin/env python3
# Writes functions and types that leave with values alive: calls that throw in every position
# (arguments, receivers, literals, tuples, assignments, conditions), initialisers left half
# done, `defer`, loops with labels, noncopyable and generic values. For generated.sh:
# cleanups.py FILE SEED [COUNT]. The same for a seed.
import random, sys

DECLS = '''\
protocol P { var s: String { get set }; init(_ x: Int) throws; func m() throws -> Self; func eat() throws -> String }
struct S: P { var s = "", c = C(); init() {}; init(_ x: Int) throws { s = try th("a") }; init(s: String, c: C) { self.s = s; self.c = c }; init?(o: String?) { guard let o else { return nil }; s = o }; func m() throws -> S { self }; func eat() throws -> String { s }; mutating func put(_ x: String, _ y: C) throws -> S { s = x; return self }; subscript(x: String) -> C { get throws { c } }; subscript(i: Int, x: String) -> String { get { x } set { s = newValue } } }
class C { var s = "", k: C? = nil, l: [S] = []; init() {}; init(_ x: String) throws { s = try th(x) }; convenience init(o: String) throws { try self.init(o) }; func m(_ x: S, _ y: String = "d") throws -> C { self }; var t: S { get throws { S() } } }
enum F: Error { case x, y(String), z(C) }
struct G: Error { var c = C(), n = 0 }
struct N: ~Copyable { var s = "", c = C(); init() {}; init(_ x: String) throws { s = try th(x) }; init(s: String, c: C) { self.s = s; self.c = c }; deinit { }; consuming func eat() throws -> String { "" }; borrowing func look(_ x: S) throws -> Int { 1 }; mutating func put(_ x: consuming N) throws { self = x } }
enum M: ~Copyable { case a(N), b(S), c }
struct B<T: ~Copyable>: ~Copyable { var v: T, n = N(); init(_ v: consuming T) { self.v = v }; consuming func out() -> T { v }; func with<R, Z>(_ f: (borrowing T) throws(Z) -> R) throws(Z) -> R { try f(v) } }
struct K<T> { var v: T, w: T?; init(_ v: T) { self.v = v }; init(t: T, _ s: String) throws { v = t; w = try th(t) }; func with<R, Z>(_ f: (T) throws(Z) -> R) throws(Z) -> R { try f(v) }; mutating func set(_ x: T) throws -> T { v = x; return v } }
func th<T: ~Copyable>(_ x: consuming T) throws -> T { x }
func tf<T: ~Copyable>(_ x: consuming T) throws(F) -> T { x }
func two<T, U>(_ x: T, _ y: U) -> T { x }
func same<T: ~Copyable>(_ x: consuming T) -> T { x }
func has<T: ~Copyable>(_ x: consuming T?) -> T { x! }
func opt<T: ~Copyable>(_ x: consuming T) -> T? { x }
func eat<T: ~Copyable>(_ x: consuming T) {}
func note<T>(_ x: T) {}
func see<T: ~Copyable>(_ x: borrowing T) throws -> Bool { true }
func swp<T: ~Copyable>(_ x: inout T, _ y: consuming T) throws { x = y }
func many(_ x: S..., y: C) throws -> S { S() }
func lazily(_ x: S, _ y: @autoclosure () throws -> S) rethrows -> S { try y() }
func run<T: ~Copyable, Z>(_ f: () throws(Z) -> T) throws(Z) -> T { try f() }
func keep(_ f: @escaping () throws -> S) -> () throws -> S { f }
'''
VARS = {'S': 's', 'C': 'c', 'X': 'x', 'any P': 'p', 'String': 't', 'Int': 'i', 'S?': 'os', 'X?': 'ox', 'C?': 'oc', '[S]': 'ls', '[X]': 'lx', '(S, C)': 'sc', '(X, S)': 'xs', 'K<X>': 'kx', 'K<S>': 'ks', '[String: C]': 'd', '() throws -> S': 'h', 'Bool': 'q',
        'N': 'n', 'M': 'mm', 'B<N>': 'bn', 'B<S>': 'bs', 'N?': 'on'}
ONLY = {'N', 'M', 'B<N>', 'B<S>', 'N?'} # ~Copyable
COPY = [t for t in VARS if t not in ONLY]

class Gen:
    def __init__(self, r, types, how): self.r, self.k, self.locals, self.vars, self.how, self.loops = r, 0, [], {t: VARS[t] for t in types}, how, []
    def new(self, p='l'): self.k += 1; return f'{p}{self.k}'
    def leaf(self, t):
        own = [n for n, x in self.locals if x == t]
        if own and self.r.random() < .5: return self.r.choice(own)
        return self.vars[t]
    def fails(self, x):
        'x, by way of something that may throw.'
        if not self.how: return x
        return f'(try {"tf" if self.how == "throws(F)" or self.r.random() < .3 else "th"}({x}))'
    def any(self): return self.r.choice([t for t in self.vars])
    def e(self, t, d=2):
        r = self.r; x = self.e0(t, d)
        return self.fails(x) if r.random() < .35 else x
    def e0(self, t, d):
        r = self.r
        if t not in self.vars: return {'X': 'x'}.get(t, 'fatalError()')
        if d <= 0 or r.random() < .15: return self.leaf(t)
        e = lambda x: self.e(x, d - 1)
        w = self.how == 'throws' # anything may be thrown
        y = 'try ' if w else ''
        o = lambda: r.choice([u for u in COPY if u in self.vars])
        c = [lambda: self.leaf(t)]
        if t not in ONLY:
            c += [lambda: f'two({e(t)}, {e(o())})', lambda: f'({e("Bool")} ? {e(t)} : {e(t)})', lambda: f'({e(t)}, {e(o())}).0', lambda: f'K({e(t)}).v']
            if t + '?' in self.vars: c += [lambda: f'({y}{e(t + "?")} ?? {e(t) if w else self.quiet(t)})', lambda: f'({e(t + "?")} as {t}?)!', lambda: f'(try? th({e(t)}))!']
            if t.endswith('?') and '->' not in t: c += [lambda: e(t[:-1]), lambda: 'nil as ' + t, lambda: f'(try? th({e(t[:-1])}))']
        elif t.endswith('?'): c += [lambda: f'opt({e(t[:-1])})', lambda: 'nil as ' + t]
        if self.how: c += [lambda: f'(try run {{ () throws({"F" if self.how == "throws(F)" else "any Error"}) -> {t} in {self.fails(self.leaf(t))} }})']
        more = {
            'Bool': [lambda: 'true', lambda: f'({y}{e("Bool")} && {e("Bool") if w else self.quiet("Bool")})', lambda: f'({e("C")} === {e("C")})', lambda: f'({e("String")} == {e("String")})'] + ([lambda: f'(try see({self.leaf(self.any())}))', lambda: f'(try n.look({e("S")}) > {e("Int")})'] if w else []),
            'Int': [lambda: '1', lambda: f'({e("Int")} + {e("Int")})', lambda: f'{e("[S]")}.count'] + ([lambda: f'(try n.look({e("S")}))'] if w else []),
            'String': [lambda: '"b"', lambda: f'"<\\({e("String")}) \\({e("Int")})>"', lambda: f'({e("String")} + {e("String")})', lambda: f'{e("S")}.s', lambda: f'{e("C")}.s', lambda: f'{e("any P")}.s', lambda: f'{e("S")}[{e("Int")}, {e("String")}]'] + ([lambda: f'(try {e("any P")}.eat())', lambda: f'(try {self.leaf("N")}.eat())', lambda: f'(try {e("S")}.eat())'] if w else []),
            'S': [lambda: f'S(s: {e("String")}, c: {e("C")})', lambda: f'S(o: {e("String")})!', lambda: f'{e("[S]")}[{e("Int")}]', lambda: f'{e("(S, C)")}.0', lambda: f'({e("any P")} as! S)']
                 + ([lambda: f'(try S({e("Int")}))', lambda: f'(try {e("S")}.m())', lambda: f'(try s.put({e("String")}, {e("C")}))', lambda: f'(try many({e("S")}, {e("S")}, y: {e("C")}))', lambda: f'(try lazily({e("S")}, {self.fails(self.leaf("S"))}))', lambda: f'(try {e("C")}.t)', lambda: f'(try {self.leaf("() throws -> S")}())', lambda: f'(try keep {{ {self.fails(self.leaf("S"))} }}())', lambda: f'(try ks.with {{ try th($0) }})', lambda: f'(try ks.set({e("S")}))'] if w else []),
            'C': [lambda: 'C()', lambda: f'{e("(S, C)")}.1', lambda: f'{e("S")}.c'] + ([lambda: f'(try C({e("String")}))', lambda: f'(try C(o: {e("String")}))', lambda: f'(try {e("C")}.m({e("S")}))', lambda: f'(try {e("C")}.m({e("S")}, {e("String")}))', lambda: f'(try {e("S")}[{e("String")}])'] if w else []),
            'X': [lambda: f'{e("[X]")}[{e("Int")}]', lambda: f'{e("(X, S)")}.0', lambda: f'{e("K<X>")}.v'] + ([lambda: f'(try kx.with {{ try th($0) }})', lambda: f'(try kx.set({e("X")}))'] if w else []),
            'any P': [lambda: e('S')] + ([lambda: f'(try {e("any P")}.m())'] if w else []),
            'C?': [lambda: f'{e("C")}.k', lambda: f'{e("[String: C]")}[{e("String")}]'] + ([lambda: f'(try oc?.m({e("S")}, {e("String")}))'] if w else []),
            'S?': [lambda: f'({e("any P")} as? S)', lambda: f'S(o: {e("String")})', lambda: f'{e("[S]")}.first'] + ([lambda: f'(try os?.put({e("String")}, {e("C")}))'] if w else []),
            'X?': [lambda: f'{e("K<X>")}.w'],
            '[S]': [lambda: f'[{e("S")}, {e("S")}, {e("S")}]', lambda: '[]', lambda: f'{e("C")}.l'], '[X]': [lambda: f'[{e("X")}, {e("X")}]'],
            '[String: C]': [lambda: f'[{e("String")}: {e("C")}, {e("String")}: {e("C")}]'],
            '(S, C)': [lambda: f'({e("S")}, {e("C")})'], '(X, S)': [lambda: f'({e("X")}, {e("S")})'],
            'K<X>': [lambda: f'K({e("X")})'] + ([lambda: f'(try K(t: {e("X")}, {e("String")}))'] if w else []), 'K<S>': [lambda: f'K({e("S")})'],
            '() throws -> S': [lambda: f'{{ [a = {e("S")}, b = {e("C")}] in try th(S(s: a.s, c: b)) }}', lambda: '{ S() }', lambda: f'{self.leaf("S")}.m'],
            'N': [lambda: 'N()', lambda: f'N(s: {e("String")}, c: {e("C")})', lambda: f'{self.leaf("B<N>")}.out()', lambda: f'{self.leaf("B<N>")}.v', lambda: f'has({e("N?")})'] + ([lambda: f'(try N({e("String")}))'] if w else []),
            'M': [lambda: f'M.a({e("N")})', lambda: f'M.b({e("S")})', lambda: 'M.c'], 'B<N>': [lambda: f'B({e("N")})'], 'B<S>': [lambda: f'B({e("S")})'],
        }.get(t, [])
        return r.choice(c + more * 2)()
    def leave(self):
        'A way out.'
        r = self.r; c = [f'return {self.e(self.back, 1)}' if self.back else 'return']
        if self.how: c += [f'throw {r.choice(["F.x", "F.y(" + self.e("String", 1) + ")", "F.z(" + self.e("C", 1) + ")"] + (["G()", "G(c: " + self.e("C", 1) + ")"] if self.how == "throws" else []))}']
        if self.loops: c += [r.choice(['break', 'continue']) + ' ' + r.choice(self.loops), 'continue']
        return r.choice(c)
    def block(self, d, extra=None):
        had = len(self.locals); self.locals += extra or []
        x = self.statements(d); del self.locals[had:]
        return x
    def statements(self, d):
        r, out, had = self.r, [], len(self.locals)
        for _ in range(r.randrange(1, 4)):
            t = self.any(); k = r.randrange(18); v = self.vars[t]
            if k < 4:
                n = self.new(); out.append(f'{r.choice(["let", "var"])} {n}: {t} = {self.e(t)}'); self.locals.append((n, t))
            elif k < 6: out.append(f'{v} = {self.other(t)}')
            elif k == 6: out.append(f'_ = {self.e(t)} as {t}' if t not in ONLY else f'eat({self.e(t)})')
            elif k == 7:
                if self.how == 'throws': out.append(r.choice([lambda: f'try swp(&{v}, {self.e(t)})', lambda: f'try n.put({self.e("N")})', lambda: f's[{self.e("Int")}, {self.e("String")}] = {self.e("String")}', lambda: f'c.l[{self.e("Int")}] = {self.e("S")}', lambda: f'oc?.k = {self.e("C?")}', lambda: f'sc.0.s = {self.e("String")}', lambda: f'(s, c) = {self.e("(S, C)")}', lambda: f'd[{self.e("String")}] = {self.e("C?")}', lambda: f'n.c = {self.e("C")}', lambda: f'bn.v.s += {self.e("String")}', lambda: f'kx.w = {self.e("X?")}'])())
                else: out.append(f'c.k = same({self.e("C?")})')
            elif d <= 0: out.append(f'_ = {self.e("S")}')
            elif k == 8: out.append(f'if {self.e("Bool")} {{ {self.block(d - 1)}; {self.leave()} }}')
            elif k == 9:
                n = self.new(); u = r.choice(['S', 'X', 'C'] if 'X' in self.vars else ['S', 'C'])
                out.append(f'guard let {n} = {self.e(u + "?")}, {self.e("Bool", 1)} else {{ {self.leave()} }}' if not self.loops else f'if let {n} = {self.e(u + "?")}, {self.e("Bool", 1)} {{ {self.block(d - 1, [(n, u)])}; {self.leave()} }}')
                if not self.loops: self.locals.append((n, u))
            elif k == 10:
                n, l = self.new(), self.new('o'); a, u = r.choice([('[S]', 'S'), ('[X]', 'X')] if 'X' in self.vars else [('[S]', 'S')])
                x = f'{self.e(a)} as {a}'; self.loops.append(l); out.append(f'{l}: for {n} in {x} {{ {self.block(d - 1, [(n, u)])} }}'); self.loops.pop()
            elif k == 11:
                l = self.new('o'); x = self.e('Bool'); self.loops.append(l); b = self.block(d - 1)
                out.append(f'{l}: while {x} {{ {b} }}' if r.random() < .6 else f'{l}: repeat {{ {b} }} while {self.e("Bool")}'); self.loops.pop()
            elif k < 14:
                # `one`: a plain `do` with errors of F only, or no other error than the last line's; `error` is `any Error` unless only calls throw.
                inner = r.choice(['throws', 'throws(F)', 'one']); old, self.how = self.how, inner if inner != 'one' else r.choice(['', 'throws(F)']); a = self.block(d - 1)
                last = r.choice([lambda: 'throw F.x', lambda: f'throw F.y({self.e("String", 1)})', lambda: f'if {self.e("Bool", 1)} {{ throw F.z({self.e("C", 1)}) }}', lambda: 'throw G()', lambda: '_ = try tf(1)', lambda: '_ = 1'])() if inner == 'one' else ''
                self.how = old
                if inner == 'one': out.append(f'do {{ {a}; {last} }} catch ' + r.choice([lambda: f'{{ note(error); {self.block(d - 1)} }}', lambda: f'F.y(let z) {{ t = z }} catch {{ note(error); {self.leave()} }}', lambda: f'let z {{ note(z); {self.block(d - 1)} }}'])())
                elif inner == 'throws': out.append(f'do {{ {a}; _ = try th(1) }} catch F.y(let z) {{ t = z; {self.block(d - 1)} }} catch let g as G {{ c = g.c }} catch {{ {self.block(d - 1)} }}' if r.random() < .6 else f'do {{ {a}; _ = try th(1) }} catch {{ {self.leave()} }}')
                else: out.append(f'do throws(F) {{ {a}; _ = try tf(1) }} catch {{ {self.block(d - 1)} }}')
            elif k == 14:
                old, self.how, loops, self.loops = self.how, '', self.loops, []; x = self.e(t, 1); self.how, self.loops = old, loops
                out.append(f'defer {{ {v} = {x if x != v else "same(" + x + ")"} }}')
            elif k == 15: out.append(f'switch {self.e("S?")} as S? {{ case let z? where {self.quiet("Bool")}: s = z; case .some(let z): {self.block(d - 1, [("z", "S")])}; case nil: {self.leave()} }}')
            elif k == 16: out.append(f'switch consume mm {{ case .a(let z): eat(z); {self.leave()}; case .b(let z): s = z; case .c: {self.block(d - 1)} }}; mm = {self.other("M")}')
            elif k == 17 and 'X' in self.vars: out.append(f'switch ({self.e("X?")} as X?, {self.e("Bool")}) {{ case (let z?, true): x = z; case (_, false): {self.leave()}; default: {self.block(d - 1)} }}')
        del self.locals[had:]
        return '; '.join(out)
    def other(self, t):
        x = self.e(t); return x if x != self.vars[t] else f'same({x})'
    def quiet(self, t):
        old, self.how = self.how, ''; x = self.e(t, 1); self.how = old
        return x

def text(t): return ('consuming ' if t in ONLY else '@escaping ' if '->' in t else '') + t
def function(r, i):
    g = Gen(r, VARS, r.choice(['', 'throws', 'throws', 'throws(F)']))
    g.back = r.choice(list(VARS)); how = g.how
    head = f'func f{i}<X>(' + ', '.join(f'_ {n}: {text(t)}' for t, n in VARS.items()) + f') {how} -> {g.back if "->" not in g.back else "(" + g.back + ")"}'
    names = '; '.join(f'var {n} = {n}' for n in VARS.values())
    return f'{head} {{ {names}; {g.statements(2)}; return {g.e(g.back)} }}'

FIELDS = ['S', 'C', 'String', 'any P', 'S?', '[S]', '(S, C)', 'N', 'C?', 'Int', 'M']
def type_(r, i):
    'A type with initialisers that end early.'
    kind = r.choice(['struct', 'class', 'sub', 'enum']); only = kind != 'enum' and r.random() < .5
    fields = [(f'f{k}', r.choice([t for t in FIELDS if only or kind != 'struct' or t not in ONLY])) for k in range(r.randrange(2, 5))]
    preset = {f for f, t in fields if t in ('S', 'C', 'String', 'Int', 'S?', '[S]', 'N') and r.random() < .3}
    value = {'S': 'S()', 'C': 'C()', 'String': '"p"', 'Int': '1', 'S?': 'nil', '[S]': '[S()]', 'N': 'N()'}
    def initialiser(k):
        g = Gen(r, {t: VARS[t] for t in VARS if 'X' not in t}, r.choice(['', 'throws', 'throws', 'throws(F)'])); g.back = None
        optional = r.random() < .4; out = []
        def early():
            c = ['return nil'] if optional else []
            if g.how: c += ['throw F.x', f'throw F.y({g.e("String", 1)})']
            if c and r.random() < .5: out.append(f'if {g.e("Bool", 1)} {{ {r.choice(c)} }}')
        todo = [f for f in fields if f[0] not in preset]; r.shuffle(todo)
        for f, t in todo: early(); out.append(f'{f if r.random() < .5 else "self." + f} = {g.e(t)}')
        early()
        if kind == 'sub': out.append(r.choice(['super.init()', f'try super.init({g.e("String")})']) if g.how == 'throws' else 'super.init()'); early()
        if r.random() < .5: f, t = r.choice(fields); out.append(f'self.{f} = {g.e(t)}')
        names = ', '.join(f'_ {n}: {text(t)}' for t, n in g.vars.items()); mine = '; '.join(f'var {n} = {n}' for n in g.vars.values())
        return f'init{"?" if optional else ""}(a{k}: Int, {names}) {g.how} {{ {mine}; {"; ".join(out)} }}', optional, g.how, g.vars
    made = [initialiser(k) for k in range(2)]
    body = '; '.join(f'var {f}: {t}' + (f' = {value[t]}' if f in preset else '') for f, t in fields)
    if kind == 'enum':
        g = Gen(r, {t: VARS[t] for t in VARS if 'X' not in t}, 'throws'); g.back = None
        names = ', '.join(f'_ {n}: {text(t)}' for t, n in g.vars.items()); mine = '; '.join(f'var {n} = {n}' for n in g.vars.values())
        return f'enum T{i} {{ case a(S), b(C, String), c; init?(_ z: Int, {names}) throws {{ {mine}; if {g.e("Bool")} {{ self = .a({g.e("S")}); return }}; if {g.e("Bool")} {{ return nil }}; self = .b({g.e("C")}, {g.e("String")}); if {g.e("Bool")} {{ self = .c }} }} }}'
    # One that calls the other.
    _, optional, how, names = made[0]
    g = Gen(r, names, 'throws'); g.back = None
    call = f'{"try " if how else ""}self.init(a0: {g.e("Int")}, {", ".join(g.e(t, 1) for t in names)})'
    third = f'{"convenience " if kind != "struct" else ""}init{"?" if optional else ""}(b: Int, {", ".join(f"_ {n}: {text(t)}" for t, n in names.items())}) throws {{ {"; ".join(f"var {n} = {n}" for n in names.values())}; {g.statements(1)}; {call}; if {g.e("Bool")} {{ throw F.x }} }}'
    head = {'struct': f'struct T{i}{": ~Copyable" if only else ""}', 'class': f'class T{i}', 'sub': f'class T{i}: C'}[kind]
    return f'{head} {{ {body}; {made[0][0]}; {made[1][0]}; {third} }}'

def main():
    out, seed = sys.argv[1], int(sys.argv[2]); count = int(sys.argv[3]) if len(sys.argv) > 3 else 200
    r = random.Random(seed)
    with open(out, 'w') as f:
        f.write(DECLS)
        for i in range(count): f.write((type_ if i % 4 == 3 else function)(r, i) + '\n')
main()
