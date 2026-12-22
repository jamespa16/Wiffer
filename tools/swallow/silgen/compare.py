#!/usr/bin/env python3
"""Compares our raw SIL with swiftc's, function by function.

  compare.py ours.sil theirs.sil [-v NAME] [--list] [--limit N]

Both texts lose what isn't instructions: comments, the numbers of values and blocks (new
ones are given in the order in which control reaches them), and one more thing: a block with
one predecessor that ends in an unconditional `br` to it is joined to that one, because
upstream leaves such blocks where it guessed wrong about needing them. The formal types
that members are named with (in tables, `class_method` and `witness_method`) lose their
sugar: `[X]` is `Array<X>`, `X?` is `Optional<X>`; and a generic table's parameters are
called by their numbers. Everything else counts.
A function is `equal`, or its first difference is put under a cause: the opcodes on both
sides. Functions of only one side are counted too."""

import argparse, collections, difflib, re, sys

VALUE = re.compile(r'%\d+')
OPCODE = re.compile(r'^(?:\(?%[\d, %]+\)? = )?([a-z_0-9]+)')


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
            f = Function((m.group(1), m.group(3)))
            functions[m.group(2)] = f
            if m.group(4):
                current = f
            continue
        m = re.match(r'^(sil_vtable|sil_witness_table|sil_global|sil_moveonlydeinit|sil_default_witness_table) (.*?)( \{)?$', line)
        if m:
            tables[m.group(1) + ' ' + m.group(2)] = []
            if m.group(3):
                table = m.group(1) + ' ' + m.group(2)
    return functions, numbered(tables)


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
            out = out[:atom] + 'Optional<' + out[atom:] + '>'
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
    return m.group(1) + desugar(m.group(2)) + m.group(3) if m else line


def associated(line):
    """`associated_conformance (T: P): [X]: specialize <X> (<Element> Array<Element>: ...)`"""
    if not line.startswith('associated_conformance'):
        return line
    m = re.search(r'\(<([A-Z]\w*(?:, [A-Z]\w*)*)(?= where |>)', line)
    if m:
        names = {n: 'τ_0_%d' % i for i, n in enumerate(m.group(1).split(', '))}
        line = line[:m.start()] + re.sub(r'(?<![\w.])(%s)(?!\w)' % '|'.join(names), lambda x: names[x.group(1)], line[m.start():])
    return desugar(line)


def numbered(tables):
    out = {}
    for title, lines in tables.items():
        m = re.match(r'^sil_witness_table (?:\w+ )*<([\w, ]+?)(?: where .*?)?> ', title)
        names = {n.strip(): 'τ_0_%d' % i for i, n in enumerate(m.group(1).split(','))} if m else {}
        if names and not title.count('τ_'):
            change = lambda s: re.sub(r'(?<![\w.#$@"])(%s)(?!\w)' % '|'.join(names), lambda x: names[x.group(1)], s)
            title, lines = change(title), [l if l.startswith(('method', 'base_protocol')) else change(l) for l in lines]
        lines = [associated(l) for l in lines]
        # NativeSIL has no variadic parameters: `Int...` is an array there.
        out[title] = [re.sub(r'([\w.]+)\.\.\.', r'Array<\1>', member(l)) for l in lines]
    return out


def successors(ins):
    return re.findall(r'\bbb\d+\b', ins)


def flat(f):
    """The function's lines in a normal form."""
    if not f.blocks:
        return []
    preds = collections.Counter()
    for b in f.order:
        for s in successors(f.blocks[b][-1]) if f.blocks[b] else []:
            preds[s] += 1
    names, lines = {}, []

    def value(m):
        return names.setdefault(m.group(0), '%' + str(len(names)))
    seen, queue, where = set(), [f.order[0]], {f.order[0]: 0}
    alias = {}
    while queue:
        b = queue.pop(0)
        if b in seen:
            continue
        seen.add(b)
        head = True
        while True:
            args = f.args[b]
            if head:
                lines.append(('bb%d(' % where[b]) + ', '.join(VALUE.sub(value, a) + ' : ' + t for a, t in args) + '):')
            stop = True
            for ins in f.blocks[b]:
                m = re.match(r'^br (bb\d+)(?:\((.*)\))?$', ins)
                if m and preds[m.group(1)] == 1 and m.group(1) not in seen:
                    for (a, _), v in zip(f.args[m.group(1)], re.findall(r'(%\d+) : ', m.group(2) or '') or re.findall(r'%\d+', m.group(2) or '')):
                        alias[a] = alias.get(v, v)
                    b, stop, head = m.group(1), False, False
                    seen.add(b)
                    break
                ins = VALUE.sub(lambda m: alias.get(m.group(0), m.group(0)), ins)
                ins = VALUE.sub(value, ins)

                def target(m):
                    t = m.group(0)
                    if t not in where:
                        where[t] = len(where)
                        queue.append(t)
                    return 'bb%d' % where[t]
                ins = re.sub(r'\bbb\d+\b', target, ins)
                lines.append(member(ins) if '_method ' in ins else ins)
            if stop:
                break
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


def main():
    p = argparse.ArgumentParser()
    p.add_argument('ours'); p.add_argument('theirs')
    p.add_argument('-v', action='append', default=[], help='show the differences of functions whose name contains this')
    p.add_argument('--list', action='store_true', help='each function with its cause')
    p.add_argument('--limit', type=int, default=40)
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


if __name__ == '__main__':
    main()
