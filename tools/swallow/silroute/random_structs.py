#!/usr/bin/env python3
"""random_structs.py <seed> [functions]: a random Swift program that moves large structs about, for answers.sh.

What it is after is a struct that stays in memory while it is a value: read late, after someone
has written to where it came from; rebuilt from pieces of several others; swapped or rotated at
the end of a loop, or its fields among each other, where the new values come from the places that
are being written; in arms of which only some change it. Each function prints a digest of everything it has.

The two boxes, which may be one, come from `pick`, as swiftc (6.5-dev) crashes on this with -O
and -Osize ("SIL verification failed: instruction isn't dominated by its operand"):

    struct S { var x: Int, y: Int }
    final class Box { var v: S; init(_ v: S) { self.v = v } }
    @inline(never) func make(_ n: Int) -> S { S(x: n, y: n &+ 1) }
    @inline(never) func run(_ n: Int) -> Int {
        let c = make(n)
        let p = Box(make(n &+ 1)), q = n & 1 == 0 ? p : Box(c)
        for _ in 0 ..< 3 { q.v = c }
        return n
    }
    print(run(3))
"""
import random
import re
import sys

R = random.Random(int(sys.argv[1]))
COUNT = int(sys.argv[2]) if len(sys.argv) > 2 else 8

PRELUDE = '''// random_structs.py %s: see there.
var made = 0, gone = 0
final class Ref { var n: Int; init(_ n: Int) { self.n = n; made += 1 }; deinit { gone += 1 } }
struct Pair { var a: Int, b: Bool, c: String }
struct Tiny { var x: UInt8, y: UInt16, z: Double }
enum Kind { case none, number(Int), name(String), both(Int, Ref) }
@inline(__always) func mix(_ h: inout Int, _ v: Int) { h = (h ^ v) &* 0x100_0000_01b3; h ^= Int(truncatingIfNeeded: UInt(bitPattern: h) >> 29) }
@inline(never) func text(_ h: inout Int, _ s: String) { for c in s.utf8 { mix(&h, Int(c)) } }
@inline(never) func list(_ h: inout Int, _ s: [Int]) { mix(&h, s.count); for c in s { mix(&h, c) } }
@inline(never) func kind(_ h: inout Int, _ k: Kind) {
    switch k {
    case .none: mix(&h, 1)
    case .number(let n): mix(&h, n)
    case .name(let s): text(&h, s)
    case .both(let n, let r): mix(&h, n); mix(&h, r.n)
    }
}
@inline(never) func word(_ n: Int) -> String { let k = abs(n %% 1000); return n & 1 == 0 ? "w" + String(k) : "a longer one, number " + String(k) }
enum Oops: Error { case at(Int) }
'''

TYPES = {
    'Int': ('{0}', 'mix(&h, {0})'),
    'Bool': ('{0} & 1 == 0', 'mix(&h, {0} ? 3 : 5)'),
    'UInt8': ('UInt8(truncatingIfNeeded: {0})', 'mix(&h, Int({0}))'),
    'Int32': ('Int32(truncatingIfNeeded: {0})', 'mix(&h, Int({0}))'),
    'Double': ('Double({0} & 0xffff) * 0.5', 'mix(&h, Int({0} * 2))'),
    'String': ('word({0})', 'text(&h, {0})'),
    '[Int]': ('[{0}, {0} &+ 1, {0} &* 3]', 'list(&h, {0})'),
    'Ref': ('Ref({0})', 'mix(&h, {0}.n)'),
    'Ref?': ('({0} & 3 == 0 ? nil : Ref({0}))', 'mix(&h, {0}?.n ?? 7)'),
    'Int?': ('({0} & 1 == 0 ? nil : {0})', 'mix(&h, {0} ?? 9)'),
    'Pair': ('Pair(a: {0}, b: {0} & 2 == 0, c: word({0}))', 'mix(&h, {0}.a); mix(&h, {0}.b ? 1 : 2); text(&h, {0}.c)'),
    'Tiny': ('Tiny(x: UInt8(truncatingIfNeeded: {0}), y: UInt16(truncatingIfNeeded: {0} &* 7), z: Double({0} & 0xfff))',
             'mix(&h, Int({0}.x)); mix(&h, Int({0}.y)); mix(&h, Int({0}.z))'),
    'Kind': ('({0} & 3 == 0 ? Kind.none : {0} & 3 == 1 ? .number({0}) : {0} & 3 == 2 ? .name(word({0})) : .both({0}, Ref({0})))', 'kind(&h, {0})'),
}
PLAIN = ['Int', 'Int', 'Int', 'Bool', 'UInt8', 'Int32', 'Double', 'Int?']


class Struct:
    def __init__(self, name, trivial):
        self.name = name
        n = R.choice([6, 12, 17, 18, 20, 24, 33])
        kinds = PLAIN if trivial else list(TYPES)
        self.fields = [('f%d' % k, R.choice(kinds)) for k in range(n)]

    def make(self, seed):
        return '%s(%s)' % (self.name, ', '.join('%s: %s' % (f, value(t, '(%s &+ %d)' % (seed, k * 11))) for k, (f, t) in enumerate(self.fields)))

    def text(self):
        s = 'struct %s {\n' % self.name + ''.join('    var %s: %s\n' % x for x in self.fields) + '}\n'
        s += 'final class %sBox { var v: %s; var n = 0; init(_ v: %s) { self.v = v } }\n' % ((self.name,) * 3)
        s += '@inline(never) func digest(_ s: %s) -> Int {\n    var h = 17\n' % self.name
        s += ''.join('    %s\n' % TYPES[t][1].format('s.' + f) for f, t in self.fields) + '    return h\n}\n'
        # In pieces: one expression of that size is too much for the type checker.
        s += '@inline(never) func make%s(_ n: Int) -> %s {\n' % (self.name, self.name)
        s += ''.join('    let %s: %s = %s\n' % (f, t, value(t, '(n &+ %d)' % (k * 11))) for k, (f, t) in enumerate(self.fields))
        s += '    return %s(%s)\n}\n' % (self.name, ', '.join('%s: %s' % (f, f) for f, _ in self.fields))
        s += '@inline(never) func pick(_ n: Int, _ p: %sBox, _ s: %s) -> %sBox { n & 1 == 0 ? p : %sBox(s) }\n' % ((self.name,) * 4)
        # Writes to a box that others have read from.
        s += '@inline(never) func touch(_ b: %sBox, _ n: Int) {\n    b.n &+= n\n' % self.name
        for f, t in R.sample(self.fields, min(5, len(self.fields))):
            s += '    b.v.%s = %s\n' % (f, value(t, 'n'))
        s += '    if n & 7 == 5 { b.v = make%s(n) }\n}\n' % self.name
        f, t = R.choice(self.fields)
        s += '@inline(never) func changed(_ s: %s, _ n: Int) throws(Oops) -> %s {\n    if n & 15 == 11 { throw .at(n) }\n    var r = s; r.%s = %s; return r\n}\n' % (self.name, self.name, f, value(t, 'n'))
        return s


def value(t, seed):
    return TYPES[t][0].format(seed)


class Function:
    def __init__(self, k, s):
        self.k, self.s, self.out, self.level, self.names, self.budget = k, s, [], 1, 0, 26
        self.lets = []

    def line(self, x):
        # Swift refuses to assign something to itself.
        x = re.sub(r'(?<![\w.])([\w.]+) = \1(?![\w.])', 'mix(&h, 2)', x)
        self.out.append('    ' * self.level + x)

    def name(self, p):
        self.names += 1
        return '%s%d' % (p, self.names)

    def var(self):
        return R.choice(['a', 'b', 'c'])

    def source(self):
        """Something of the struct's type that is only read."""
        return R.choice(['a', 'b', 'c', 'p.v', 'q.v'] + self.lets[-4:])

    def seed(self):
        return '(k &+ %d)' % R.randrange(1000)

    def field(self):
        return R.choice(self.s.fields)

    def rebuilt(self):
        """All fields, in runs from different places."""
        parts, at = [], 0
        while at < len(self.s.fields):
            n, src = R.choice([1, 1, 2, 5, 9, 30]), self.source()
            for f, t in self.s.fields[at:at + n]:
                parts.append('%s: %s' % (f, value(t, self.seed()) if n == 1 and R.random() < 0.5 else '%s.%s' % (src, f)))
            at += n
        return '%s(%s)' % (self.s.name, ', '.join(parts))

    def permuted(self, a):
        """Fields of one type trade places."""
        to = {f: f for f, _ in self.s.fields}
        for t in sorted({t for _, t in self.s.fields}):
            same = [f for f, u in self.s.fields if u == t]
            if len(same) > 1 and R.random() < 0.7:
                by = R.randrange(1, len(same))
                to.update(zip(same, same[by:] + same[:by]))
        return '%s(%s)' % (self.s.name, ', '.join('%s: %s.%s' % (f, a, to[f]) for f, _ in self.s.fields))

    def condition(self):
        return R.choice(['k & 1 == 0', 'k %% 3 == %d' % R.randrange(3), 'h & 4 == 0', 'digest(%s) & 1 == 0' % self.var(), 'p === q', 'p.n > q.n'])

    def block(self, n):
        self.level += 1
        lets = len(self.lets)
        for _ in range(n):
            self.statement()
        del self.lets[lets:]
        self.level -= 1

    def statement(self):
        self.budget -= 1
        deep = self.level > 4 or self.budget < 0
        k = R.randrange(23 if not deep else 11)
        a, b = self.var(), self.var()
        f, t = self.field()
        if k == 0:
            self.line('%s.%s = %s.%s' % (a, f, self.source(), f))
        elif k == 1:
            self.line('%s.%s = %s' % (a, f, value(t, self.seed())))
        elif k == 2:
            self.line(R.choice(['(a, b) = (b, a)', '(a, b, c) = (b, c, a)', 'swap(&a, &c)', '%s = %s' % (a, self.source())]))
        elif k == 3:
            self.line('%s.v = %s' % (R.choice('pq'), self.source()))
        elif k in (4, 5):
            # Read, then written where it came from, then used.
            old, box = self.name('old'), R.choice('pq')
            self.line('let %s = %s.v' % (old, box))
            self.line(R.choice(['touch(%s, k)' % box, '%s.v.%s = %s' % (box, f, value(t, self.seed())), '%s.v = %s' % (box, self.var())]))
            self.line('%s.%s = %s.%s' % (a, f, old, f))
            self.lets.append(old)
        elif k == 6:
            self.line('%s = %s' % (a, self.rebuilt()))
        elif k == 7:
            self.line('mix(&h, digest(%s))' % self.source())
        elif k == 8:
            self.line('do throws(Oops) { %s = try changed(%s, k) } catch { %s.%s = %s }' % (a, self.source(), b, f, value(t, self.seed())))
        elif k == 9:
            self.line('%s = make%s(%s)' % (a, self.s.name, self.seed()))
        elif k == 10:
            opt = self.name('o')
            self.line('let %s: %s? = %s ? %s : nil' % (opt, self.s.name, self.condition(), self.source()))
            self.line('if let x = %s { %s = x; mix(&h, digest(x)) } else { %s.%s = %s.%s }' % (opt, a, b, f, self.source(), f))
        elif k in (11, 12):
            self.line('if %s {' % self.condition())
            self.block(R.randrange(1, 4))
            if R.random() < 0.7:
                self.line('} else {')
                self.block(R.randrange(1, 4))
            self.line('}')
        elif k in (13, 14):
            i = self.name('i')
            self.line('for %s in 0 ..< %d {' % (i, R.randrange(1, 5)))
            self.level += 1
            self.line('k = (k &* 5 &+ %s &+ 1) & 0xffff' % i)
            self.level -= 1
            self.block(R.randrange(1, 4))
            if R.random() < 0.5:
                self.level += 1
                self.line(R.choice(['(a, b) = (b, a)', '(a, b, c) = (c, a, b)', 'if %s { %s = %s } else { %s = %s }' % (self.condition(), a, b, b, self.var())]))
                self.level -= 1
            self.line('}')
        elif k in (17, 18, 19):
            # Whole at the top of the loop, and its fields elsewhere the next time.
            i = self.name('i')
            self.line('var %s = 0' % i)
            self.line('repeat {')
            self.level += 1
            self.line('mix(&h, digest(%s)); %s += 1' % (a, i))
            self.level -= 1
            if R.random() < 0.5:
                self.block(1)
            self.level += 1
            self.line(R.choice(['%s = %s', 'if k & 1 == 1 { %s = %s }']) % (a, self.permuted(a)))
            if R.random() < 0.4:
                self.line('%s.%s = %s' % (a, f, value(t, self.seed())))
            self.level -= 1
            self.line('} while %s < %d' % (i, R.randrange(2, 6)))
        elif k in (20, 21, 22):
            # The fields are variables, and the struct is made of them at the top of the loop: as
            # arguments of a block they can stay in that struct's memory.
            i, v = self.name('i'), self.name('v')
            fields = [f for f, _ in self.s.fields]
            self.line('var %s = 0, %s' % (i, ', '.join('%s%s = %s.%s' % (v, f, a, f) for f in fields)))
            self.line('repeat {')
            self.level += 1
            self.line('%s = %s(%s)' % (a, self.s.name, ', '.join('%s: %s%s' % (f, v, f) for f in fields)))
            self.line('mix(&h, digest(%s)); %s += 1' % (a, i))
            cond = R.random() < 0.4
            if cond:
                self.line('if %s {' % self.condition())
                self.level += 1
            for t in sorted({t for _, t in self.s.fields}):
                same = [v + f for f, u in self.s.fields if u == t]
                if len(same) > 1 and R.random() < 0.8:
                    by = R.randrange(1, len(same))
                    self.line('(%s) = (%s)' % (', '.join(same), ', '.join(same[by:] + same[:by])))
            if cond:
                self.level -= 1
                self.line('}')
            self.line('%s%s = %s' % (v, f, value(t2, self.seed())) if (t2 := dict(self.s.fields)[f]) else '')
            self.level -= 1
            self.line('} while %s < %d' % (i, R.randrange(2, 6)))
        elif k == 15:
            self.line('switch k & 3 {')
            for c in ('case 0', 'case 1', 'default'):
                self.line(c + ':')
                self.block(R.randrange(1, 3))
            self.line('}')
        else:
            self.line('defer { %s.%s = %s.%s; mix(&h, digest(%s)) }' % (a, f, b, f, a))

    def text(self):
        s = self.s.name
        self.line('var a = make%s(n), b = make%s(n &+ 1), c = make%s(n &* 3), h = n, k = n' % (s, s, s))
        self.line('let p = %sBox(b), q = pick(n, p, c)' % s)
        for _ in range(R.randrange(5, 11)):
            self.statement()
        self.line('mix(&h, digest(a)); mix(&h, digest(b)); mix(&h, digest(c)); mix(&h, digest(p.v)); mix(&h, digest(q.v))')
        result = R.random() < 0.5
        head = '@inline(never) func run%d(_ n: Int, _ out: inout Int) -> %s {\n' % (self.k, s if result else 'Int')
        return head + '\n'.join(self.out) + '\n    out = h\n    return %s\n}\n' % ('a' if result else 'k'), result


structs = [Struct('S%d' % k, k == 1) for k in range(3)]
print(PRELUDE % ' '.join(sys.argv[1:]))
for s in structs:
    print(s.text())
calls = []
for k in range(COUNT):
    body, result = Function(k, R.choice(structs)).text()
    print(body)
    calls.append('    do { var h = 0; let r = run%d(n, &h); print("%d " + String(n) + " " + String(h) + " " + String(%s)) }' % (k, k, 'digest(r)' if result else 'r'))
print('for n in 0 ..< 12 {\n' + '\n'.join(calls) + '\n}')
print('print("made " + String(made) + " gone " + String(gone))')
