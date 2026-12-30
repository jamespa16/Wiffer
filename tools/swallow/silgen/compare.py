#!/usr/bin/env python3
"""Compares our raw SIL with swiftc's, function by function.

  compare.py ours.sil theirs.sil [-v NAME] [--list] [--limit N] [--facts OUT]

Both texts lose what isn't instructions: comments, the numbers of values and blocks (new
ones are given in the order of the text, so the order of the blocks counts). The formal types
that members are named with (in tables, `class_method` and `witness_method`) lose their
sugar: `[X]` is `Array<X>`, `X?` is `Optional<X>`, `X...` is `Array<X>`, `@autoclosure` is left
out (NativeSIL has neither of the last two, and nothing reads them); and a generic table's parameters are
called by their numbers. Everything else counts.
A function is `equal`, or its first difference is put under a cause: the opcodes on both
sides. Functions of only one side are counted too.
--facts writes a line for each function and table of ours, for lib/silgen's tests, and only
if everything is equal."""

import argparse, collections, difflib, hashlib, re, sys

VALUE = re.compile(r'%\d+')
OPCODE = re.compile(r'^(?:\(?%[\d, %]+\)? = )?([a-z_0-9]+)')

SELF = ('$es5ErrorP7_domainSSvgTS', '$es5ErrorP5_codeSivgTS')


def strip(line):
    out, quoted, i = [], False, 0
    while i < len(line):
        c = line[i]
        if c == '\\' and quoted:
            out.append(line[i:i + 2]); i += 2; continue
        if c == '"':
            quoted = not quoted
        if not quoted and line.startswith('//', i):
            break
        out.append(c); i += 1
    return ''.join(out).rstrip()


class Function:
    def __init__(self, head):
        self.head, self.blocks, self.args, self.order = head, {}, {}, []


def read(path):
    functions, tables, current, block, table = {}, {}, None, None, None
    for line in open(path, encoding='utf-8', errors='replace'):
        line = strip(line)
        if not line.strip():
            continue
        if current is not None:
            if line.startswith('}'):
                current = None
            elif re.match(r'^bb\d+', line):
                m = re.match(r'^(bb\d+)(?:\((.*)\))?:', line)
                block = m.group(1)
                current.blocks[block] = []
                if in_self and m.group(2) == '%0 : $*Error':
                    m = re.match(r'(bb\d+)\((.*)\)', block + '(%0 : $*any Error)')
                current.args[block] = re.findall(r'(%\d+) : ((?:[^%]|%(?!\d))*?)(?:, (?=%)|$)', m.group(2) or '')
                current.order.append(block)
            elif not current.order:
                # `[%0: noescape]` and the like, before the first block.
                current.head += (line.strip(),)
            else:
                current.blocks[block].append(line.strip())
            continue
        if table is not None:
            if line.startswith('}'):
                table = None
            else:
                tables[table].append(line.strip())
            continue
        m = re.match(r'^sil (.*?)@(\S+) : (.*?)( \{)?$', line)
        if m:
            # swiftc leaves out the `any` of the type itself in the thunks of `any Error: Error`.
            own = m.group(3).replace('(@in_guaranteed Error)', '(@in_guaranteed any Error)') if m.group(2) in SELF else m.group(3)
            f = Function((m.group(1), own))
            functions[m.group(2)], in_self = f, m.group(2) in SELF
            if m.group(4):
                current = f
            continue
        m = re.match(r'^(sil_vtable|sil_witness_table|sil_global|sil_moveonlydeinit|sil_default_witness_table) (.*?)( \{)?$', line)
        if m:
            tables[m.group(1) + ' ' + m.group(2)] = []
            if m.group(3):
                table = m.group(1) + ' ' + m.group(2)
    return functions, numbered(tables)


def grouped(t):
    """`(() -> X)`: parentheses only around a function."""
    depth, arrow = 0, False
    for i, c in enumerate(t):
        depth += (c in '(<[') - (c in ')]' or c == '>' and t[i - 1] != '-')
        if depth == 0 and i < len(t) - 1 or depth == 1 and c == ',':
            return False
        arrow |= depth == 1 and t.startswith('->', i)
    return arrow


def desugar(t):
    """`[X]`, `[K: V]` and `X?` written out."""
    out, atom, i = '', 0, 0
    while i < len(t):
        c = t[i]
        if c in '[(<':
            depth, j = 0, i
            while j < len(t):
                if t[j] in '[(<':
                    depth += 1
                elif t[j] in '])' or t[j] == '>' and t[j - 1] != '-':
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            inner = desugar(t[i + 1:j])
            if c == '[':
                atom = len(out)
                parts, depth = [''], 0
                for k, x in enumerate(inner):
                    depth += (x in '(<') - (x == ')' or x == '>' and inner[k - 1] != '-')
                    if x == ':' and depth == 0 and len(parts) == 1:
                        parts.append('')
                    else:
                        parts[-1] += x
                out += 'Dictionary<%s, %s>' % (parts[0].strip(), parts[1].strip()) if len(parts) == 2 else 'Array<%s>' % inner
            else:
                if c == '(':
                    atom = len(out)
                out += c + inner + t[j:j + 1]
            i = j + 1
            continue
        if c == '?':
            inner = out[atom:]
            # `(any P)?` is the sugar for `Optional<any P>`.
            if grouped(inner) or re.match(r'^\((any|some) [^(),]*\)$', inner):
                inner = inner[1:-1]
            out = out[:atom] + 'Optional<' + inner + '>'
        else:
            if not (c.isalnum() or c in '_.$'):
                out += c
                atom = len(out)
            else:
                out += c
        i += 1
    return out


def member(line):
    """A table's entry or an instruction with a member's type in it."""
    m = re.match(r'^((?:%\d+ = (?:class_method|super_method|witness_method) .*?|method )?#\S+? ?: |method #.*?: )(.*?)( : @.*|, \$@.*| : \$@.*)$', line)
    if not m:
        return line
    # NativeSIL has no variadic parameters (`Int...` is an array there), and no autoclosures.
    t = re.sub(r'(\([^()]*\)|[\w.]+)\.\.\.', r'Array<\1>', m.group(2).replace('@autoclosure ', ''))
    return m.group(1) + desugar(t) + m.group(3)


def associated(line):
    """`associated_conformance (T: P): [X]: specialize <X> (<Element> Array<Element>: ...)`"""
    if not line.startswith('associated_conformance'):
        return line
    m = re.search(r'\(<([A-Z]\w*(?:, [A-Z]\w*)*)(?= where |>)', line)
    if m:
        names = {n: 'τ_0_%d' % i for i, n in enumerate(m.group(1).split(', '))}
        line = line[:m.start()] + re.sub(r'(?<![\w.])(%s)(?!\w)' % '|'.join(names), lambda x: names[x.group(1)], line[m.start():])
    return desugar(line)


def own(line, change):
    """`associated_type Element: Element`: the first is the requirement's name."""
    m = re.match(r'^associated_type \w+', line)
    return m.group(0) + change(line[m.end():]) if m else change(line)


def numbered(tables):
    out = {}
    for title, lines in tables.items():
        m = re.match(r'^sil_witness_table (?:[\w\[\]]+ )*((?:<[^<>]*>)+) ', title)
        names = {}
        for depth, part in enumerate(re.findall(r'<([\w, ]+?)(?: where [^<>]*)?>', m.group(1)) if m else []):
            names.update({n.strip(): 'τ_%d_%d' % (depth, i) for i, n in enumerate(part.split(','))})
        if names and not title.count('τ_'):
            change = lambda s: re.sub(r'(?<![\w.#$@"])(%s)(?!\w)' % '|'.join(names), lambda x: names[x.group(1)], s)
            title, lines = change(title), [l if l.startswith('method') else own(l, change) for l in lines]
        lines = [associated(l) for l in lines]
        out[title] = [member(l) for l in lines]
    return out


def flat(f):
    """The function's lines with its values and blocks numbered in the order of the text."""
    names, opened, where, lines = {}, {}, {b: 'bb%d' % i for i, b in enumerate(f.order)}, []

    def value(m):
        return names.setdefault(m.group(0), '%' + str(len(names)))
    for b in f.order:
        lines.append(where[b] + '(' + ', '.join(VALUE.sub(value, a) + ' : ' + t for a, t in f.args[b]) + '):')
        for ins in f.blocks[b]:
            ins = re.sub(r'\bbb\d+\b', lambda m: where[m.group(0)], VALUE.sub(value, ins))
            ins = re.sub(r'@opened\((\d+),', lambda m: '@opened(%s,' % opened.setdefault(m.group(1), len(opened)), ins)
            # A parameter's type `some P` prints as `(τ_0_0)` before a dot; NativeSIL only has the parameter.
            ins = re.sub(r'\((τ_\d+_\d+)\)(?=\.\w)', r'\1', ins)
            lines.append(member(ins) if '_method ' in ins else re.sub(r'(?<= : )\(.*?(?=, getter @)', lambda m: desugar(m.group(0)), ins) if ' = keypath ' in ins else ins)
    return lines


def opcode(line):
    if line.startswith('bb'):
        return 'block'
    m = OPCODE.match(line)
    return m.group(1) if m else '?'


def cause(a, b):
    """The first difference, by opcodes; by text if they are the same."""
    x, y = [opcode(l) for l in a], [opcode(l) for l in b]
    if x == y:
        for l, m in zip(a, b):
            if l != m:
                return 'text of ' + opcode(l), l, m
    for tag, i, j, k, l in difflib.SequenceMatcher(None, x, y, autojunk=False).get_opcodes():
        if tag != 'equal':
            return 'ours %s / theirs %s' % (' '.join(x[i:j][:4]) or '-', ' '.join(y[k:l][:4]) or '-'), a[i] if i < len(a) else '', b[k] if k < len(b) else ''
    return '?', '', ''


def facts(path):
    """Lines and FNV-1a of each item, as silgen_tests.swift's silgenFacts has them."""
    out = []
    for line in open(path, 'rb').read().split(b'\n'):
        if not line or line.startswith(b'//'):
            continue
        if line.startswith(b'sil'):
            words = line.split(b' ')
            name = next((w for w in words if w.startswith(b'@')), words[1])
            out.append([name.decode(), 0, 0xcbf29ce484222325])
        if out:
            out[-1][1] += 1
            for c in line + b'\n':
                out[-1][2] = (out[-1][2] ^ c) * 0x100000001b3 & 0xffffffffffffffff
    return ''.join('%016x %d %s\n' % (h, n, name) for name, n, h in out)


def tableDifferences(ours, theirs, path):
    """Each global and table that differs must be in the file with the hash of its difference:
    a line `hash title` below a `# reason`. One that changed, is new or is gone is an error."""
    found = {}
    for t in list(theirs) + [t for t in ours if t not in theirs]:
        if ours.get(t) != theirs.get(t):
            text = '\n'.join(difflib.unified_diff(theirs.get(t, ['(not there)']), ours.get(t, ['(not there)']), lineterm='', n=0))
            found[t] = hashlib.sha256(text.encode()).hexdigest()[:16]
    explained, reasons, reason = {}, collections.Counter(), None
    for line in open(path, encoding='utf-8'):
        line = line.rstrip('\n')
        if line.startswith('# '):
            reason = line[2:]
        elif line and not line.startswith('= '):  # (stdlib.sh reads those)
            if reason is None:
                sys.exit('%s: a difference without a reason: %s' % (path, line))
            h, t = line.split(' ', 1)
            explained[t] = h
            if found.get(t) == h:
                reasons[reason] += 1
    bad = [('not explained', t) for t in found if t not in explained] + [('differs in another way', t) for t in found if t in explained and explained[t] != found[t]]
    bad += [('explained, but equal or gone', t) for t in explained if t not in found]
    for r, n in reasons.items():
        print('explained: %d: %s' % (n, r))
    print('tables and globals that differ: %d, not as explained: %d' % (len(found), len(bad)))
    for why, t in bad:
        print('  %s: %s %s' % (why, found.get(t, explained.get(t)), t))
    if bad:
        sys.exit(1)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('ours'); p.add_argument('theirs')
    p.add_argument('-v', action='append', default=[], help='show the differences of functions whose name contains this')
    p.add_argument('--list', action='store_true', help='each function with its cause')
    p.add_argument('--limit', type=int, default=40)
    p.add_argument('--facts')
    p.add_argument('--explained', help='exit 1 for a global or table that differs and is not in this file as it differs now')
    o = p.parse_args()
    (ours, ourTables), (theirs, theirTables) = read(o.ours), read(o.theirs)
    equal = same = 0
    causes = collections.defaultdict(list)
    heads = []
    mine, wanted = {n for n in ours if ours[n].blocks}, {n for n in theirs if theirs[n].blocks}
    for n in sorted(mine & wanted):
        a, b = flat(ours[n]), flat(theirs[n])
        if ours[n].head != theirs[n].head:
            heads.append(n)
        if a == b:
            equal += 1
        else:
            if [opcode(l) for l in a] == [opcode(l) for l in b]:
                same += 1
            c, l, m = cause(a, b)
            causes[c].append((n, l, m))
        if any(v in n for v in o.v) and (a != b or ours[n].head != theirs[n].head):
            print('\n'.join(difflib.unified_diff([str(theirs[n].head)] + b, [str(ours[n].head)] + a, 'swiftc ' + n, 'ours', lineterm='', n=3)))
    print('%d of %d functions made; %d equal, %d with equal instructions, %d with another head' % (len(mine & wanted), len(wanted), equal, same, len(heads)))
    for title, names in (('missing', wanted - mine), ('only ours', mine - wanted), ('declarations missing', set(theirs) - set(ours)), ('declarations only ours', set(ours) - set(theirs)), ('declared as another type', {n for n in set(ours) & set(theirs) if n not in mine & wanted and ours[n].head != theirs[n].head}), ('another head', set(heads))):
        if names:
            print('%s: %d' % (title, len(names)))
            for n in sorted(names)[:o.limit]:
                print('  ' + n + ('' if title[:7] not in ('another', 'declare') else '\n    theirs %s\n    ours   %s' % (theirs[n].head, ours[n].head)))
    good = sum(1 for t in ourTables if theirTables.get(t) == ourTables[t])
    print('tables and globals: %d equal of %d' % (good, len(theirTables)))
    # For key paths of other modules, which SILGen doesn't make: counted, not compared.
    said = [l for l in open(o.theirs, errors='replace') if l.startswith('sil_property ')]
    if said:
        print('property descriptors not made: %d, %d of them with contents' % (len(said), sum(1 for l in said if not l.rstrip().endswith('()'))))
    for t in [t for t in theirTables if theirTables[t] != ourTables.get(t)][:o.limit]:
        print('  ' + t)
        for l in difflib.unified_diff(theirTables[t], ourTables.get(t, ['(missing)']), lineterm='', n=0):
            if l[:2] not in ('--', '++', '@@'):
                print('    ' + l)
    for t in [t for t in ourTables if t not in theirTables][:o.limit]:
        print('  only ours: ' + t)
    for c, list_ in sorted(causes.items(), key=lambda x: -len(x[1])):
        print('%5d  %s' % (len(list_), c))
        for n, l, m in list_ if o.list else list_[:1]:
            print('         %s\n           ours   %s\n           theirs %s' % (n, l[:200], m[:200]))
    if o.explained:
        tableDifferences(ourTables, theirTables, o.explained)
    if o.facts:
        if not wanted or wanted != mine or equal != len(wanted) or heads or theirTables != ourTables:
            sys.exit('not equal: %s is not written' % o.facts)
        open(o.facts, 'w').write(facts(o.ours))


if __name__ == '__main__':
    main()
