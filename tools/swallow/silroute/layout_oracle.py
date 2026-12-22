#!/usr/bin/env python3
"""Compares lib/sillower's type layouts with those of swiftc, over the types of a real program.

    layout_oracle.py <silroute> <stdlib.decls> <file.sil[.zst]> <workdir> [swiftc flags...]

`silroute layouts` writes what it thinks (.expect) and the same questions in SIL (.query.sil):
size, stride, alignment and triviality of every type, offsets of all stored fields, and the
bits that `inject_enum_addr` stores for enum cases, among them enums made around each type to
show its spare bits and extra inhabitants. swiftc compiles the program's own type declarations
with those questions to LLVM IR; this evaluates the functions there and compares every answer.
Every type that couldn't be asked about is counted. Exit status 1 on any difference.
"""
import collections, os, re, subprocess, sys


def lines(path):
    """Of a .sil file, or a .sil.zst."""
    if not path.endswith('.zst'):
        yield from open(path, encoding='utf-8')
        return
    p = subprocess.Popen(['zstd', '-dcq', path], stdout=subprocess.PIPE, encoding='utf-8')
    yield from p.stdout
    p.wait()


def vtables(header, sil, more, unnamed, moved):
    """A vtable without methods for every class that the program declares: IRGen wants one."""
    out, nest = [], []
    for l in header.splitlines():
        m = re.match(r'( *)(?:@\w+(?:\(.*?\))? )*(?:(?:public|private|fileprivate|internal|open|final|indirect|package) )*(class|struct|enum|extension|actor|protocol) ([\w.]+)', l)
        if not m: continue
        depth = len(m[1]) // 2
        nest = nest[:depth] + [m[3]]
        if m[2] == 'class' and '<' not in l.split(m[3], 1)[1][:1]:
            out.append('.'.join(nest))
    for l in lines(sil):       # and for every instance of a generic one
        if l.startswith('sil_vtable $'): out.append(l[11:].rstrip(' {\n'))
    for n in moved: out = [re.sub(rf'(?<![\w.]){re.escape(n)}\b', n.rsplit('.', 1)[1], c) for c in out]
    out = [c for c in out + more if not any(re.search(rf'\b{u}\b', c) for u in unnamed)]
    member = lambda c: re.sub(r'<.*>', '', c.lstrip('$'))
    return ''.join(f'sil @dealloc{i} : $@convention(method) (@owned {c.lstrip("$")}) -> ()\n'
                   f'sil_vtable {c} {{\n  #{member(c)}.deinit!deallocator: @dealloc{i}\n}}\n' for i, c in enumerate(dict.fromkeys(out)))


def header(path):
    """The declarations of a printed SIL file, with what the printer writes wrongly repaired."""
    out = []
    drop = False
    for n, l in enumerate(lines(path)):
        if n > 6 and re.match(r'// [A-Za-z$_]|sil |sil_', l):
            break
        if drop:            # the accessors of a subscript that no parser takes
            drop = l.rstrip() != '  }' and l.rstrip() != '    }'
            continue
        if re.match(r' +.*\bsubscript\(.*\{$', l):
            drop = True
            continue
        if re.search(r'\bstatic (let|var)\b', l) and '@_hasStorage' in l:
            l = l.replace('@_hasStorage ', '').replace('@_hasInitialValue ', '').replace('static let', 'static var')
        out.append(l.replace(' = super', ''))
    # What the program declares inside functions, and the printer leaves out.
    local = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../silcorpus/local', os.path.basename(path).split('.')[0] + '.decls')
    if os.path.exists(local): out += ['\n'] + open(local, encoding='utf-8').readlines()
    return ''.join(out)


def hoist(header, questions):
    """Nested classes moved to the top level: swiftc's SIL parser has no way to write the vtable
    of one. Where a class is declared doesn't matter to its layout."""
    lines, moved, names = header.splitlines(), [], []
    nest, i = [], 0
    while i < len(lines):
        m = re.match(r'( *)((?:@\w+(?:\(.*?\))? |(?:public|private|fileprivate|internal|open|final|indirect|package) )*)(class|struct|enum|extension|actor|protocol) ([\w.]+)', lines[i])
        if m:
            nest = nest[:len(m[1]) // 2] + [m[4]]
            if m[3] == 'class' and m[1] and lines[i].endswith('{'):
                j = i
                while lines[j] != m[1] + '}': j += 1
                if len(re.findall(rf'\b(?:class|struct|enum|protocol|typealias) {m[4]}\b', header)) != 1:
                    raise SystemExit(f'{".".join(nest)}: cannot be moved, the name is there twice')
                moved += [l[len(m[1]):] for l in lines[i:j + 1]]
                names.append('.'.join(nest))
                del lines[i:j + 1]
                nest.pop()
                continue
        i += 1
    header = '\n'.join(lines + moved) + '\n'
    for n in names:
        print('moved to the top level:', n)
        short = n.rsplit('.', 1)[1]
        header, questions = (re.sub(rf'(?<![\w.]){re.escape(n)}\b', short, t) for t in (header, questions))
    return header, questions, names


class Unknown(Exception):
    pass


def width(t):
    if t == 'ptr': return 64
    if t in ('float',): return 32
    if t in ('double',): return 64
    m = re.fullmatch(r'i(\d+)', t)
    if m: return int(m[1])
    m = re.fullmatch(r'<(\d+) x (.*)>', t)
    if m: return int(m[1]) * width(m[2])
    raise Unknown('type ' + t)


def split(s):
    """At commas outside brackets."""
    out, depth, cur = [], 0, ''
    for c in s:
        if c in '(<{[': depth += 1
        if c in ')>}]': depth -= 1
        if c == ',' and depth == 0:
            out.append(cur.strip()); cur = ''
        else: cur += c
    if cur.strip(): out.append(cur.strip())
    return out


def const(t, v, env):
    v = v.strip()
    if v in env: return env[v]
    if v in ('null', 'zeroinitializer', 'undef', 'poison', 'false'): return 0
    if v == 'true': return 1
    if re.fullmatch(r'-?\d+', v): return int(v) & ((1 << width(t)) - 1)
    m = re.fullmatch(r'inttoptr \(i64 (-?\d+) to ptr\)', v)
    if m: return int(m[1]) & (2**64 - 1)
    m = re.fullmatch(r'getelementptr (?:inbounds )?(?:nuw )?\(i8, ptr (.*), i64 (-?\d+)\)', v)
    if m: return const('ptr', m[1], env) + int(m[2])
    m = re.fullmatch(r'<(.*)>', v)
    if m:
        r = at = 0
        for e in split(m[1]):
            et, ev = typed(e)
            r |= const(et, ev, env) << at
            at += width(et)
        return r
    m = re.fullmatch(r'splat \((\S+) (.*)\)', v)
    if m:
        n = width(t) // width(m[1])
        return sum(const(m[1], m[2], env) << (i * width(m[1])) for i in range(n))
    raise Unknown('constant ' + v)


ATTR = r'(?:noundef|nonnull|nofree|readnone|captures\(.*?\)|noalias|writeonly|readonly|captures\(none\)|align \d+|dereferenceable\(\d+\)|initializes\(.*?\)\)|range\(.*?\)|nocapture|returned|swiftself|local_unnamed_addr) '


def typed(e):
    """`i8 noundef %x` -> type, value"""
    m = re.match(r'(<\d+ x [^>]*>|\{.*?\}|\S+) (.*)', e)
    v = m[2]
    while True:
        n = re.sub('^' + ATTR, '', v)
        if n == v: return m[1], v
        v = n


STACK = 1 << 16


def run(functions, name, args, mem, depth=0):
    if depth > 5: raise Unknown('recursion')
    env = dict(args)
    body = functions[name]
    for l in body:
        l = re.sub(r', ![a-z.]+ ![0-9]+', '', l.split(' ;')[0]).strip()
        m = re.match(r'(%\S+) = (.*)', l)
        dst, op = (m[1], m[2]) if m else (None, l)
        op = re.sub(r', align \d+$', '', op)
        w = op.split(' ')
        if w[0] == 'ret':
            if op == 'ret void': return None
            t, v = typed(op[4:])
            m = re.fullmatch(r'\{(.*)\}', v)
            if m: return [const(*typed(x), env) for x in split(m[1])]
            return const(t, v, env)
        if w[0] == 'store':
            a = split(op[6:])
            t, v = typed(a[0]); p = const('ptr', typed(a[1])[1], env)
            n = (width(t) + 7) // 8
            mem[p:p + n] = const(t, v, env).to_bytes(n, 'little')
        elif w[0] == 'load':
            a = split(op[5:]); p = const('ptr', typed(a[1])[1], env); n = (width(a[0]) + 7) // 8
            env[dst] = int.from_bytes(mem[p:p + n], 'little')
        elif w[0] == 'getelementptr':
            m = re.fullmatch(r'getelementptr (?:inbounds )?(?:nuw )?(?:nusw )?(?:nuw )?i8, ptr (.*), i64 (-?\d+)', op)
            if not m: raise Unknown(op)
            env[dst] = const('ptr', m[1], env) + int(m[2])
        elif w[0] in ('and', 'or', 'xor', 'shl', 'lshr', 'add', 'sub'):
            m = re.match(r'\w+ (?:nuw |nsw |exact |disjoint )*(<.*?>|\S+) (.*)', op)
            t = m[1]; a, b = [const(t, x, env) for x in split(m[2])]
            r = {'and': a & b, 'or': a | b, 'xor': a ^ b, 'shl': a << (b if w[0] == 'shl' else 0), 'lshr': a >> b, 'add': a + b, 'sub': a - b}[w[0]]
            env[dst] = r & ((1 << width(t)) - 1)
        elif w[0] in ('trunc', 'zext', 'ptrtoint', 'inttoptr', 'bitcast'):
            m = re.match(r'\w+ (?:nneg |nuw |nsw )*(<.*?>|\S+) (.*) to (.*)', op)
            env[dst] = const(m[1], m[2], env) & ((1 << width(m[3])) - 1)
        elif 'llvm.memset' in op:
            a = split(re.search(r'\((.*)\)', op)[1])
            p = const('ptr', typed(a[0])[1], env); v = const('i8', typed(a[1])[1], env); n = const('i64', typed(a[2])[1], env)
            mem[p:p + n] = bytes([v]) * n
        elif w[0] == 'alloca':
            m = re.fullmatch(r'alloca (.*?)(?:, i64 (\d+))?', op)
            env[dst] = (len(mem) + 15) & ~15
            mem.extend(bytes(env[dst] - len(mem) + STACK))
        elif 'llvm.memcpy' in op or 'llvm.memmove' in op:
            a = split(re.search(r'\((.*)\)', op)[1])
            d, f, n = const('ptr', typed(a[0])[1], env), const('ptr', typed(a[1])[1], env), const('i64', typed(a[2])[1], env)
            mem[d:d + n] = mem[f:f + n]
        elif 'llvm.lifetime' in op or 'noalias.scope' in op: pass
        elif re.search(r'\bcall ', op):
            # LLVM merges equal functions, and swiftc outlines some operations.
            m = re.search(r'@"?([^"(]+)"?\((.*)\)(?: #\d+)?$', op)
            if not m or m[1] not in functions: raise Unknown('call ' + op)
            a = {f'%{i}': const(*typed(x), env) for i, x in enumerate(split(m[2]))}
            env[dst] = run(functions, m[1], a, mem, depth + 1)
        elif op.endswith(':') or op.startswith('br '): raise Unknown('control flow')
        else: raise Unknown(op)
    raise Unknown('no return')


def main():
    tool, decls, sil, work, *flags = sys.argv[1:]
    name = re.sub(r'\W', '_', sil.split('/')[-1].split('.')[0])
    out = f'{work}/{name}'
    if subprocess.run([tool, 'layouts', decls, sil, out]).returncode: return 2
    query = f'{out}.oracle.sil'
    h = header(sil)
    questions = open(f'{out}.query.sil', encoding='utf-8').read()
    h, questions, moved = hoist(h, questions)
    # Classes that nothing in the file mentions, found by what swiftc misses.
    more = ['$' + m for m in re.findall(r'^// class (.*)', questions, re.M)]
    unnamed = []        # types that are local to a function: no declaration, so no class of them
    for _ in range(60):
        with open(query, 'w', encoding='utf-8') as f:
            f.write(h + '\n' + vtables(h, sil, more, unnamed, moved) + questions)
        r = subprocess.run(['swiftc', '-frontend', '-emit-ir', '-O', '-target', 'x86_64-unknown-none-elf',
                            '-enable-experimental-feature', 'Embedded', '-enable-experimental-feature', 'Extern', '-parse-as-library',
                            '-module-name', name, *flags, query, '-o', f'{out}.ll'], capture_output=True, text=True)
        m = re.search(r"emitting lazy specialized class metadata for type '(.*)'", r.stderr)
        local = sorted(set(re.findall(r"error: cannot find type '(\w+)' in scope", r.stderr)) - set(unnamed))
        if local:
            print('classes of these types left out, swiftc cannot name them:', *local)
            unnamed += local
            continue
        if not m: break
        more.append('$' + m[1])
    errors = [l for l in r.stderr.splitlines() if 'error:' in l]
    if r.returncode:
        print(f'swiftc failed: {r.returncode}, {len(errors)} errors')
        for l in errors[:20] or [l for l in r.stderr.splitlines() if 'While' in l or 'Assert' in l] or r.stderr.splitlines()[:20]: print(' ', l[:300])
        return 2
    functions, cur = {}, None
    for l in open(f'{out}.ll', encoding='utf-8'):
        if l.startswith('define '):
            m = re.search(r'@"?([^"(]+)"?\((.*)', l)
            cur = functions[m[1]] = []
        elif l.startswith('}'): cur = None
        elif cur is not None and l.strip() and l.strip() != 'entry:': cur.append(l)
    counts, bad, unknown = collections.Counter(), [], collections.Counter()
    for l in open(f'{out}.expect', encoding='utf-8'):
        kind, fn, rest = l.rstrip('\n').split(' ', 2)
        if fn not in functions:
            unknown['no function'] += 1
            continue
        try:
            if kind == 'S':
                *want, what = rest.split(' ', 4)
                got = run(functions, fn, {}, bytearray())
                ok = got == [int(x) for x in want]
                bits = f'size, stride, align, trivial: {got}, not {want}'
            elif kind == 'O':
                want, what = rest.split(' ', 1)
                got = run(functions, fn, {'%0': 0}, bytearray())
                ok = got == int(want)
                bits = f'offset {got}, not {want}'
            else:
                size, a, b, free, what = rest.split(' ', 4)
                free = bytes.fromhex(free) if free != '-' else b''
                size = int(size)
                res = []
                for fill in (0, 0xFF):
                    mem = bytearray([fill]) * (size + 16)
                    run(functions, fn, {'%0': 8}, mem)
                    if mem[:8] != bytes([fill]) * 8 or mem[8 + size:16 + size] != bytes([fill]) * 8: res.append('outside ' + mem.hex())
                    res.append(mem[8:8 + size].hex() or '-')
                if len(res) == 2 and free:      # bits of the payload that mean nothing
                    res[1] = bytes(p & ~q | r & q for p, q, r in zip(bytes.fromhex(res[1]), free, bytes.fromhex(b))).hex()
                ok = res == [a, b]
                # Padding that an empty case needn't write.
                if not ok and len(res) == 2 and res[0] == a and a == b:
                    x, y = bytes.fromhex(res[1]), bytes.fromhex(a)
                    if all(p == q or (p == 0xFF and q == 0) for p, q in zip(x, y)):
                        counts['P, some bytes not written'] += 1
                        continue
                bits = f'stores {res}, not {[a, b]}'
            counts[kind] += 1
            if not ok: bad.append((kind, fn, what, bits))
        except Unknown as e:
            unknown[re.sub(r'%\w+|\d+', 'N', str(e))[:100]] += 1
    names = {'S': 'sizes', 'O': 'field offsets', 'P': 'enum cases'}
    print(', '.join(f'{n} {names.get(k, k)}' for k, n in sorted(counts.items())), 'compared;', len(bad), 'differ;', sum(unknown.values()), 'not evaluated')
    for k, n in unknown.most_common(12): print(f'  not evaluated: {n}  {k}')
    for k, fn, what, bits in bad[:40]: print(f'  {fn} {what}: {bits}')
    return 1 if bad else 0


sys.exit(main())
