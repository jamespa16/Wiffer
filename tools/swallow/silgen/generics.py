#!/usr/bin/env python3
# Writes generic functions and types, and code that uses them with function types, tuples,
# optionals and noncopyable types, for generated.sh: generics.py FILE SEED [COUNT]. The same for
# a seed. What a value is made of (`T`, `(T, Int)?`, `(T) -> U`) is a tree, so that every
# parameter, result, field and payload can be of any shape.
import random, sys

DECLS = '''\
enum F: Error { case x }
struct S { var s = "", n = 1 }
class C { var s = "", n = 1 }
protocol P { var n: Int { get } }
extension S: P {}
extension C: P {}
struct G<T> { var v: T; init(_ v: T) { self.v = v } }
final class R<T> { var v: T; let w: T; init(_ v: T) { self.v = v; w = v } }
class Q<T> { var v: T; init(_ v: T) { self.v = v }; func m(_ x: T) -> T { x }; var c: T { get { v } set { v = newValue } }; subscript(i: Int) -> T { get { v } set { v = newValue } } }
enum E<T> { case a(T), b(T, Int), c; var some: T? { switch self { case .a(let x), .b(let x, _): x; case .c: nil } } }
struct N: ~Copyable { var c = C(), n = 1; deinit { } }
struct M: ~Copyable { var s = "" }
enum B<T: ~Copyable>: ~Copyable { case some(T), none }
struct A<T: ~Copyable>: ~Copyable { var v: T; init(_ v: consuming T) { self.v = v }; consuming func take() -> T { v }; borrowing func see<R>(_ f: (borrowing T) -> R) -> R { f(v) }; mutating func change<R>(_ f: (inout T) throws(F) -> R) throws(F) -> R { try f(&v) } }
final class H<T: ~Copyable> { var v: T; init(_ v: consuming T) { self.v = v } }
func same<T>(_ x: T) -> T { x }
func give<T: ~Copyable>(_ x: consuming T) -> T { x }
func look<T: ~Copyable>(_ x: borrowing T) -> Int { 1 }
func set<T>(_ x: inout T, _ y: T) { x = y }
func swp<T: ~Copyable>(_ x: inout T, _ y: consuming T) { x = y }
func end<T: ~Copyable>(_ x: consuming T) {}
'''

# Shapes: a string is a type without parts; ('?', a), ('[', a), ('(', a, b), ('>', a, b),
# ('!', a, b) a function that throws F, ('0', b) one without parameters, ('G', a) and so on for the types above.
def text(t):
    if isinstance(t, str): return t
    k = t[0]
    if k == '?': return (f'({text(t[1])})?' if t[1][0] in '>!0' or t[1] == 'any P' else text(t[1]) + '?')
    if k == '[': return f'[{text(t[1])}]'
    if k == '(': return f'({text(t[1])}, {text(t[2])})'
    if k == '>': return f'({param(t[1])}) -> {text(t[2])}'
    if k == '!': return f'({param(t[1])}) throws(F) -> {text(t[2])}'
    if k == '0': return f'() -> {text(t[1])}'
    return f'{k}<{text(t[1])}>'
def param(t): return ('@escaping ' if not isinstance(t, str) and t[0] in '>!0' else '') + text(t)
def put(t, m):
    if isinstance(t, str): return m.get(t, t)
    return (t[0],) + tuple(put(x, m) for x in t[1:])
# Swiftc stops with an assertion when a tuple of a function and something else that needs a
# release is read from a generic field, so there are none.
def kind(t):
    if isinstance(t, str): return 0 if t in ('Int', 'S', 'Bool', '()', 'T', 'U') or t.endswith('.Type') else 2
    if t[0] in '>!0': return 1
    if t[0] in '[Q': return 2
    k = [kind(x) for x in t[1:]]
    return max(k) if t[0] == '(' else 2 if max(k) else 0
def isMixed(t):
    if isinstance(t, str): return False
    if t[0] == '(':
        k = {kind(x) for x in t[1:]} - {0}
        if len(k) == 2: return True
    return any(isMixed(x) for x in t[1:])

class Maker:
    def __init__(self, r, env):
        self.r, self.env, self.next = r, dict(env), 0
        self.isTyped = False
    def name(self, p='v'): self.next += 1; return f'{p}{self.next}'
    def shape(self, d, leaves):
        r = self.r
        if d <= 0 or r.random() < .25: return r.choice(leaves)
        k = r.choice('??[((>>>>!0GRQE')
        if k in '(>!': return (k, self.shape(d - 1, leaves), self.shape(d - 1, leaves))
        return (k, self.shape(d - 1, leaves))
    def pure(self, d, leaves):
        while True:
            t = self.shape(d, leaves)
            if not isMixed(t): return t
    # Ways to get a `t` out of what is there.
    def found(self, t):
        out = []
        def walk(e, have, d):
            if have == t: out.append(e)
            if d == 0 or isinstance(have, str): return
            k = have[0]
            if k == '(': walk(e + '.0', have[1], d - 1); walk(e + '.1', have[2], d - 1)
            elif k == '[': walk(e + '[0]', have[1], d - 1)
            elif k == '?': walk(e + '!', have[1], d - 1)
            elif k in 'GRQ': walk(e + '.v', have[1], d - 1)
            elif k == 'E': walk(e + '.some!', have[1], d - 1)
            elif k == '0': walk(e + '()', have[1], d - 1)
            if k in 'Q': walk(e + '.c', have[1], d - 1); walk(e + '[1]', have[1], d - 1)
            if k == 'R': walk(e + '.w', have[1], d - 1)
            if k == '>' and d == 3 and have[2] == t and self.depth > 0: out.append((e, have[1]))
        for n, h in self.env.items(): walk(n, h, 3)
        return out
    def make(self, t, d):
        r = self.r; self.depth = d; have = self.found(t); isTyped = self.isTyped; self.isTyped = False
        if have and (d <= 0 or t in ('T', 'U') or r.random() < (.75 if isinstance(t, str) else .5)):
            x = r.choice(have)
            if not isinstance(x, str): x = f'{x[0]}({self.make(x[1], d - 1)})'
            w = r.random()
            if w < .12: return f'same({x})'
            if w < .17: return f'G({x}).v'
            if w < .2 and d > 0: return f'(({self.make("Bool", 0)}) ? {x} : {self.make(t, d - 1)})'
            if w < .23: return f'({x}, 1).0'
            return x
        if isinstance(t, str):
            if t == 'Int': return r.choice(['1', '2 + 1', 'S().n'])
            if t == 'String': return '"a"'
            if t == 'Bool': return r.choice(['true', '(1 < 2)'])
            if t in 'SC': return t + '()'
            if t == 'any P': return r.choice(['(S() as any P)', '(C() as any P)'])
            if t == '()': return '()'
            if t.endswith('.Type'): return t[:-5] + '.self'
            return '{ fatalError() }()'
        k = t[0]
        if k == '?': return 'nil' if r.random() < .1 else self.make(t[1], d - 1)
        if k == '[': return '[' + ', '.join(self.make(t[1], d - 1) for _ in range(r.randint(1, 2))) + ']'
        if k == '(': return f'({self.make(t[1], d - 1)}, {self.make(t[2], d - 1)})'
        if k in '>!':
            n = self.name('p'); self.env[n] = t[1]
            body = self.make(t[2], d - 1); del self.env[n]
            head = f'({n}: {param(t[1])})' + (' throws(F)' if k == '!' else '') + f' -> {text(t[2])}'
            # One with `throws(F)` written out crashes swiftc as the argument for an opaque parameter.
            return '{ ' + f'{head} in {body}' + ' }' if (isTyped or k != '!') and r.random() < .85 else '{ ' + f'{n} in {body}' + ' }'
        if k == '0': return '{ ' + self.make(t[1], d - 1) + ' }'
        if k == 'E': return r.choice([f'E.a({self.make(t[1], d - 1)})', f'E.b({self.make(t[1], d - 1)}, 1)', f'{text(t)}.c'])
        return f'{k}({self.make(t[1], d - 1)})'
    def statement(self, d):
        r = self.r; w = r.random(); names = list(self.env)
        n = r.choice(names); t = self.env[n]
        if w < .3:
            t = r.choice([t, self.pure(1, self.leaves)]); v = self.name(); self.isTyped = True
            s = f'{r.choice(["let", "var"])} {v}: {text(t)} = {self.make(t, d)}'; self.env[v] = t
            if s.startswith('var'): self.vars.append(v)
            return s
        if w < .65 and self.vars:
            v = r.choice(self.vars); t = self.env[v]; e = v
            for _ in range(3):
                if isinstance(t, str) or r.random() < .3: break
                if t[0] == '(': i = r.randint(0, 1); e += f'.{i}'; t = t[1 + i]
                elif t[0] == '[': e += '[0]'; t = t[1]
                elif t[0] == '?': e += '!'; t = t[1]
                elif t[0] == 'Q': e += r.choice(['.v', '.c', '[2]']); t = t[1]
                elif t[0] in 'GR': e += '.v'; t = t[1]
                else: break
            x = self.make(t, d)
            return r.choice([f'{e} = {x}' if x != e else f'{e} = same({e})', f'set(&{e}, {x})'])
        if w < .75: return f'_ = {self.make(t, d)}'
        if w < .85 and [x for x in names if self.env[x][0] == '?']:
            n = r.choice([x for x in names if self.env[x][0] == '?']); v = self.name(); t = self.env[n][1]
            self.env[v] = t; s = self.statement(d - 1) if d > 0 else f'_ = {v}'; self.env.pop(v, None)
            for x in [x for x in self.env if x not in names]: del self.env[x]
            self.vars = [x for x in self.vars if x in self.env]
            return f'if let {v} = {n} {{ {s} }}'
        if w < .93 and [x for x in names if self.env[x][0] == 'E']:
            n = r.choice([x for x in names if self.env[x][0] == 'E']); v = self.name(); t = self.env[n][1]; self.env[v] = t
            a = f'_ = {self.make(t, d - 1)}'; del self.env[v]
            return f'switch {n} {{ case .a(let {v}): {a}; case .b(let {v}, _): _ = {v}; case .c: break }}'
        return f'_ = {n}'
    def body(self, result, count, d, leaves):
        self.vars, self.leaves = [], leaves
        s = [self.statement(d) for _ in range(count)]
        return '; '.join(s + [f'return {self.make(result, d)}'])

CONCRETE = ['Int', 'String', 'S', 'C', 'any P', '()', ('?', 'S'), ('(', 'Int', 'S'), ('>', 'Int', 'Int'), ('>', 'S', 'C'), ('>', 'C', ('?', 'S')), ('0', 'S'), ('0', '()'), ('!', 'Int', 'S'),
            ('?', ('>', 'Int', 'Int')), ('(', ('>', 'Int', 'Int'), 'S'), ('(', 'C', 'S'), ('(', 'Int', ('0', 'S')), ('[', ('>', 'S', 'S')), ('>', ('>', 'Int', 'S'), 'S'), ('>', ('(', 'Int', 'S'), 'S'), ('>', 'S', ('(', 'Int', 'S')),
            ('0', ('>', 'S', 'S')), ('G', ('0', 'S')), ('E', ('>', 'S', 'S')), 'S.Type']

def generic(r, i):
    m = Maker(r, {}); leaves = ['T', 'T', 'U', 'Int']
    shapes = [m.pure(r.randint(0, 2), leaves) for _ in range(r.randint(1, 3))]
    env = {'t': 'T', 'u': 'U'}; env.update({f'a{k}': s for k, s in enumerate(shapes)})
    result = m.pure(2, leaves); m.env = env
    head = '(' + ', '.join(['_ t: T', '_ u: U'] + [f'_ a{k}: {param(s)}' for k, s in enumerate(shapes)]) + ')'
    out = [f'func f{i}<T, U>{head} -> {text(result)} {{ {m.body(result, r.randint(1, 3), 2, leaves)} }}']
    for j in range(2):
        for _ in range(100):
            sub = {'T': r.choice(CONCRETE), 'U': r.choice(CONCRETE)}
            if not any(isMixed(put(t, sub)) for t in ['T', 'U', result] + shapes): break
        else: sub = {'T': 'S', 'U': 'Int'}
        c = Maker(r, {'x': sub['T'], 'y': sub['U'], 's': 'S', 'c': 'C'}); a = [put(s, sub) for s in ['T', 'U'] + shapes]; res = put(result, sub)
        call = f'f{i}(' + ', '.join(c.make(s, 2) for s in a) + ')'
        c.env['z'] = res
        out.append(f'func f{i}{"ab"[j]}(_ x: {param(sub["T"])}, _ y: {param(sub["U"])}, _ s: S, _ c: C) {{ var z: {text(res)} = {call}; ' + c.body_of(r) + ' }')
    return out
def body_of(self, r):
    self.vars, self.leaves = ['z'], ['S', 'Int', 'C']
    return '; '.join([self.statement(1) for _ in range(r.randint(1, 3))] + ['z = ' + self.make(self.env['z'], 1).replace('z', 'same(z)', 1), '_ = z'])
Maker.body_of = body_of

def noncopyable(r, i):
    # Values that are moved, lent and changed in place, in generic code and with types put in.
    kinds = ['N', 'M', 'A<N>', 'B<M>', 'A<S>', 'A<(S) -> S>', 'A<() -> N>', 'C', 'S', '(Int) -> Int', '(S) -> S', '(Int, S)']
    make = {'N': 'N()', 'M': 'M()', 'A<N>': 'A(N())', 'B<M>': 'B.some(M())', 'A<S>': 'A(S())', 'A<(S) -> S>': 'A({ (x: S) in x })', 'A<() -> N>': 'A({ N() })', 'C': 'C()', 'S': 'S()',
            '(Int) -> Int': '{ $0 + 1 }', '(S) -> S': '{ $0 }', '(Int, S)': '(1, S())'}
    def value(t, have, n=0):
        o = [make[t]] + ([have] * 3 if have else [])
        x = r.choice(o)
        for _ in range(r.randint(0, 2)):
            x = r.choice([f'give({x})', f'A({x}).take()', f'A({x}).v', f'B.some({x}).get()', f'H({x}).swap({make[t]})', f'pick({x}, {make[t]}, q)', f'give({x})'])
        return x
    out = []; t = r.choice(kinds)
    g = [f'a.v = x', 'swp(&a.v, x)', 'let o = a.take(); a = A(x); end(o)', '_ = a.see { look($0) }; end(x)', 'if q { a.v = x } else { end(x) }', 'var y = x; swp(&y, a.take()); a = A(y)',
         'do throws(F) { try a.change { (z: inout T) throws(F) in throw F.x } } catch {}; a.v = x', 'let b = B.some(x); switch consume b { case .some(let z): a.v = z; case .none: break }',
         'let b = B.some(x); switch b { case .some(let z): _ = look(z); case .none: break }', 'var b = B.some(x); b = .none; _ = consume b', 'let h = H(x); swp(&h.v, a.take()); a = A(h.swap(give(make())))',
         'defer { _ = look(a) }; a.v = x', 'for _ in 0..<2 { if q { break }; a.v = make() }; end(x)', 'guard q else { a.v = x; return a.take() }; end(x)']
    out.append(f'func f{i}<T: ~Copyable>(_ x: consuming T, _ a: consuming A<T>, _ q: Bool, _ make: () -> T) -> T {{ var a = a; {r.choice(g)}; {r.choice(["return a.take()", "return a.v", "if q { return a.v }; return make()", "return give(a.take())"])} }}')
    for j in range(2):
        t = r.choice(kinds)
        s = [f'var v = {value(t, None)}', f'v = f{i}(v, A({value(t, None)}), q, {{ {make[t]} }})', f'let w = f{i}({value(t, None)}, A(v), !q) {{ {value(t, None)} }}; _ = look(w)']
        r2 = r.choice([f'let h = H({value(t, None)}); h.v = w; return h.swap({make[t]})', 'if q { return w }; return ' + value(t, None), 'return w', f'var k = A(w); swp(&k.v, {value(t, None)}); return k.take()', f'let k = B.some(w); return k.get()'])
        out.append(f'func f{i}{"ab"[j]}(_ q: Bool) -> {t} {{ {"; ".join(s)}; {r2} }}')
    return out

MORE = '''\
extension B where T: ~Copyable { consuming func get() -> T { switch consume self { case .some(let x): return x; case .none: fatalError() } } }
extension H where T: ~Copyable { func swap(_ x: consuming T) -> T { let o = A(x); return o.take() } }
func pick<T: ~Copyable>(_ a: consuming T, _ b: consuming T, _ q: Bool) -> T { if q { return a }; return b }
'''

def main():
    r = random.Random(int(sys.argv[2])); count = int(sys.argv[3]) if len(sys.argv) > 3 else 100
    out = [DECLS + MORE]
    for i in range(count): out += generic(r, i) if i % 3 else noncopyable(r, i)
    open(sys.argv[1], 'w').write('\n'.join(out) + '\n')
main()
