#!/usr/bin/env python3
# Writes a program of random `switch`, `if case`, `guard case`, `for case` and `catch` over
# values of every kind, for generated.sh: patterns.py FILE SEED [COUNT]. The same for a seed.
import random, sys

DECLS = '''\
class C { var n = 0 }; final class D: C { var s = "" }
protocol P { var p: Int { get } }; struct S: P { var p = 1, s = "" }; extension C: P { var p: Int { n } }
enum E { case a, b(Int), c(String, Int), d(S?), e(C) }
indirect enum T { case leaf(String), pair(T, T), none }
enum G<X> { case one(X), two(X, Int), zero }
enum F: Error { case x, y(Int), z(String) }
struct Z: Equatable { var a = 0; static func == (a: Z, b: Z) -> Bool { a.a == b.a } }
func use(_ x: Int) -> Int { x }
func ok(_ x: Int) -> Bool { x > 0 }
'''
# Of a type: how it is written, and patterns; those with a name give it with its type.
class Gen:
    def __init__(self, r): self.r, self.names, self.k = r, [], 0
    def name(self, t):
        self.k += 1; n = f'v{self.k}'; self.names.append((n, t)); return n
    def bind(self, t):
        return f'{self.r.choice(["let", "let", "let", "var"])} {self.name(t)}'
    def pattern(self, t, depth, plain=False):
        r = self.r
        if plain or r.random() < .16: return '_'
        if r.random() < .2: return self.bind(t)
        if isinstance(t, tuple): return '(' + ', '.join(self.pattern(x, depth + 1) for x in t) + ')'
        if t.endswith('?'):
            k = r.randrange(5)
            if k == 0: return 'nil'
            if k == 1: return '.none'
            if k == 2: return '.some(' + self.pattern(t[:-1], depth + 1) + ')'
            if t[:-1] in ('Int', 'String') and k == 3: return r.choice(['1', '7']) if t == 'Int?' else r.choice(['"x"', '"y"'])
            return self.optional(t, depth)
        if t == 'Bool': return r.choice(['true', 'false'])
        if t == 'Int': return r.choice(['0', '1...3', '..<9', '-1', '100...'])
        if t == 'String': return r.choice(['"a"', '"b"', '""'])
        if t == 'Z': return 'Z(a: 1)'
        if t == 'C': return r.choice([lambda: f'{self.bind("D")} as D', lambda: 'is D', lambda: self.bind('C')])()
        if t == 'any P':
            k = r.randrange(4)
            return 'is S' if k == 0 else 'is C' if k == 1 else f'{self.bind("S" if k == 2 else "D")} as {"S" if k == 2 else "D"}'
        if t == 'E':
            k = r.randrange(6)
            if k == 0: return '.a'
            if k == 1: return '.b(' + self.pattern('Int', depth + 1) + ')'
            if k == 2: return '.c(' + self.pattern('String', depth + 1) + ', ' + self.pattern('Int', depth + 1) + ')'
            if k == 3: return '.d(' + self.pattern('S?', depth + 1) + ')'
            if k == 4: return '.e(' + self.pattern('C', depth + 1) + ')'
            return r.choice(['.b', '.c', 'E.a'])
        if t == 'T':
            if depth > 2: return r.choice(['.none', '.leaf(_)', '_'])
            return r.choice([lambda: '.leaf(' + self.pattern('String', depth + 1) + ')', lambda: '.pair(' + self.pattern('T', depth + 1) + ', ' + self.pattern('T', depth + 1) + ')', lambda: '.none'])()
        if t == 'F': return r.choice([lambda: '.x', lambda: '.y(' + self.pattern('Int', depth + 1) + ')', lambda: '.z(' + self.pattern('String', depth + 1) + ')'])()
        if t.startswith('G<'):
            x = t[2:-1]
            return r.choice([lambda: '.one(' + self.pattern(x, depth + 1) + ')', lambda: '.two(' + self.pattern(x, depth + 1) + ', ' + self.pattern('Int', depth + 1) + ')', lambda: '.zero'])()
        return self.bind(t)
    def optional(self, t, depth):
        n = len(self.names); p = self.pattern(t[:-1], depth + 1)
        if ' as ' not in p and not p.startswith(('is ', '-', '..<')) and not p.endswith('...'): return p + '?'
        del self.names[n:]
        return '_'

TYPES = ['Int', 'Bool', 'String', 'E', 'T', 'Z', 'C', 'any P', 'F', 'X', 'Int?', 'Bool?', 'String?', 'E?', 'C?', 'X?', '(any P)?', 'G<X>', 'G<String>', 'G<X>?', 'S', 'G<Int?>']
def text(t): return '(' + ', '.join(text(x) for x in t) + ')' if isinstance(t, tuple) else t
def value(n, t):
    'An Int that needs the variable.'
    if t == 'Int': return n
    if t == 'String': return f'{n}.count'
    if t == 'Bool': return f'({n} ? 1 : 2)'
    if t in ('S', 'any P', 'C', 'D'): return f'{n}.p'
    if isinstance(t, str) and t.endswith('?'): return f'({n} == nil ? 1 : 2)' if t in ('Int?', 'Bool?', 'String?') else f'some({n})'
    return f'some({n})'

def subject(r):
    k = r.randrange(10)
    if k < 2: return r.choice(TYPES)
    if k < 7: return tuple(r.choice(TYPES) for _ in range(2))
    if k < 9: return tuple(r.choice(TYPES) for _ in range(3))
    return (tuple(r.choice(TYPES) for _ in range(2)), r.choice(TYPES))

def function(r, i):
    t = subject(r); g = Gen(r); kind = r.randrange(10)
    how = r.choice(['', '', '', 'inout ', 'mine'])
    head = f'func f{i}<X>(_ a: {"inout " if how == "inout " else ""}{text(t)}, _ q: Bool)'
    first = 'var a = a; if q { change(&a) }; ' if how == 'mine' else ''
    parts = isinstance(t, tuple) and not how and r.random() < .4
    if parts:
        head = f'func f{i}<X>(' + ', '.join(f'_ a{k}: {text(x)}' for k, x in enumerate(t)) + ', _ q: Bool)'
    sub = '(' + ', '.join(f'a{k}' for k in range(len(t))) + ')' if parts else 'a'
    def case():
        for _ in range(5):
            g.names = []
            p = g.pattern(t, 0)
            if p != '_' and not (p.startswith(('let ', 'var ')) and ' ' not in p[4:]): break
        names = list(g.names)
        where = ''
        ints = [n for n, x in names if x == 'Int']
        if r.random() < .3: where = f' where {"ok(" + r.choice(ints) + ")" if ints and r.random() < .7 else "q"}'
        used = [value(n, x) for n, x in names if r.random() < .8]
        return p, where, ' + '.join(['1'] + used)
    if kind < 6:
        rows, n = [], r.randrange(1, 6)
        for _ in range(n):
            p, w, e = case()
            if r.random() < .12:
                o = Gen(r); q = o.pattern(t, 0)
                if not o.names and not g.names: p = f'{p}{w}, {q}'; w = ''
            body = r.choice([f'return {e}', f'n += {e}', f'n += {e}', f'n = {e}; if q {{ break }}; n += 1'])
            rows.append(f'case {p}{w}: {body}')
        rows.append(r.choice(['default: n -= 1', 'default: return 0', 'case _: break']))
        return f'{head} -> Int {{ {first}var n = 0; switch {sub} {{ ' + '; '.join(rows) + ' }; return n }'
    if kind == 6:
        p, w, e = case(); return f'{head} -> Int {{ {first}if case {p} = {sub}{w.replace(" where", ",")} {{ return {e} }} else {{ return 0 }} }}'
    if kind == 7:
        p, w, e = case(); return f'{head} -> Int {{ {first}guard case {p} = {sub}{w.replace(" where", ",")} else {{ return 0 }}; return {e} }}'
    if kind == 8:
        p, w, e = case(); return f'func f{i}<X>(_ a: [{text(t)}], _ q: Bool) -> Int {{ var n = 0; for case {p} in a{w} {{ n += {e} }}; return n }}'
    rows = []
    for _ in range(r.randrange(1, 4)):
        p, w, e = case(); rows.append(f'case {p}{w}: {e}')
    return f'{head} -> Int {{ {first}return switch {sub} {{ ' + '; '.join(rows) + '; default: 0 } }'

def main():
    out, seed = sys.argv[1], int(sys.argv[2]); count = int(sys.argv[3]) if len(sys.argv) > 3 else 400
    r = random.Random(seed)
    with open(out, 'w') as f:
        f.write(DECLS + 'func some<V>(_ x: V) -> Int { 1 }\nfunc change<V>(_ x: inout V) {}\n')
        for i in range(count):
            s = function(r, i)
            f.write((s if 'X' in s[s.index('('):s.index('->')] else s.replace('<X>', '', 1)) + '\n')
main()
