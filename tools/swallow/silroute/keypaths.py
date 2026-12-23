#!/usr/bin/env python3
"""keypaths.py <swiftc's .ll> <our .o>: the key path objects of both, word for word.

A program can't see all of an object: `==` looks at where the reference prefix ends, but only
`appending`, which Embedded Swift doesn't have, makes objects that could differ there. Words
that are addresses only have to be addresses. Ours have one more word at the end
(lib/sillower/slw_keypaths.swift)."""
import re
import struct
import sys


def swiftc(path):
    """Each `@keypath` constant as bytes, None where an address goes."""
    for line in open(path):
        m = re.match(r'@keypath[.\d]* = .*?constant (.*), align \d+', line)
        if not m:
            continue
        body, depth, k = m[1], 0, 0
        for k, c in enumerate(body):
            depth += (c in '{<[') - (c in '}>]')
            if depth == 0:
                break
        s, out = body[k + 1:], []

        def add(v, n):
            out.extend([0] * (-len(out) % n))
            out.extend([None] * n if v is None else (v & (1 << 8 * n) - 1).to_bytes(n, 'little'))
        while True:
            s = s.lstrip(' ,{}')
            if not s:
                break
            if s.startswith('%swift.refcounted {'):
                s = s[len('%swift.refcounted {'):]
            elif m := re.match(r'i(8|32|64) (-?\d+)', s):
                add(int(m[2]), int(m[1]) // 8)
                s = s[m.end():]
            elif m := re.match(r'\[(\d+) x i8\] (?:zeroinitializer|undef)', s):
                out.extend([0] * int(m[1]))
                s = s[m.end():]
            elif m := re.match(r'ptr (?:null|inttoptr \(i64 (-?\d+) to ptr\))', s):
                add(int(m[1] or 0), 8)
                s = s[m.end():]
            elif s.startswith('ptr '):
                add(None, 8)
                depth = 0
                for k, c in enumerate(s):
                    if depth == 0 and c in ',}':
                        break
                    depth += (c in '([') - (c in ')]')
                s = s[k:]
            else:
                sys.exit('keypaths.py: a constant of another form: ' + s[:80])
        yield out


def ours(path):
    d = open(path, 'rb').read()
    at, count = struct.unpack_from('<Q', d, 40)[0], struct.unpack_from('<H', d, 60)[0]
    sections = [struct.unpack_from('<IIQQQQIIQQ', d, at + 64 * k) for k in range(count)]
    addresses = {}
    for h in sections:
        if h[1] == 4:
            for q in range(h[4], h[4] + h[5], 24):
                offset, info, _ = struct.unpack_from('<QQq', d, q)
                if info & 0xFFFFFFFF == 1:
                    addresses.setdefault(h[7], set()).add(offset)
    for h in sections:
        if h[1] != 2:
            continue
        names = sections[h[6]][4]
        for q in range(h[4], h[4] + h[5], 24):
            name, _, _, x, at, n = struct.unpack_from('<IBBHQQ', d, q)
            name = d[names + name:d.index(b'\0', names + name)]
            # What captured arguments need has the same names, and four words.
            if not name.startswith(b'.Lslw.keypath.') or n == 32:
                continue
            out = list(d[sections[x][4] + at:sections[x][4] + at + n])
            for r in addresses.get(x, ()):
                if at <= r < at + n:
                    out[r - at:r - at + 8] = [None] * 8
            yield out[:-8]


def show(b):
    return ' '.join('address' if b[k] is None else f"{int.from_bytes(bytes(b[k:k + 8]), 'little'):x}" for k in range(0, len(b), 8))


a, b = ({tuple(x + [0] * (-len(x) % 8)) for x in f} for f in (swiftc(sys.argv[1]), ours(sys.argv[2])))
for x in a - b:
    print("only swiftc's:", show(x))
for x in b - a:
    print('only ours:    ', show(x))
print(f'{len(a)} kinds of key path objects')
sys.exit(a != b)
