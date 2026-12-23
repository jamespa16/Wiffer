#!/usr/bin/env python3
"""boxes.py <list> <object>...: do the destroyers of boxes and closures release what they should?

<list> is what `SILROUTE_BOXES=<list> silroute object ...` writes: for each allocation the
function, the metadata, the size and the references in it. The object's machine code says
which destroyer the metadata has, what that one releases, at which offsets, and how many
bytes it frees. Nothing of silroute's own tables is in that second half.
"""
import collections
import re
import subprocess
import sys

REGISTERS = {}
for names in ('rax eax', 'rbx ebx', 'rcx ecx', 'rdx edx', 'rsi esi', 'rdi edi', 'rbp ebp') + tuple('r%d r%dd' % (k, k) for k in range(8, 16)):
    for n in names.split():
        REGISTERS['%' + n] = names.split()[0]
SAVED = ('rbx', 'rbp', 'r12', 'r13', 'r14', 'r15')


def destroyers(path):
    """By symbol: (what is released, bytes freed, whether all calls were understood)."""
    text = subprocess.run(['llvm-objdump', '-dr', '--no-show-raw-insn', '--show-all-symbols', path], capture_output=True, text=True, check=True).stdout
    out, names, at_label, state = {}, [], False, {}
    for line in text.split('\n'):
        m = re.match(r'[0-9a-f]+ <(.*)>:$', line)
        if m:
            if not at_label:
                names = []
            at_label = True
            names.append(m[1])
            state = {'r13': ('object', 0)}
            if m[1].startswith('.Lslw.unbox.'):
                for n in names:
                    if n.startswith('.Lslw.unbox.'):
                        out[n] = [[], None, True]
            continue
        if line.strip():
            at_label = False
        mine = [n for n in names if n in out]
        if not mine or not line.strip():
            continue
        m = re.search(r'R_X86_64_PLT32\s+(\S+?)[-+]0x', line)
        if m:
            for n in mine:
                r = out[n]
                a = state.get('rdi')
                if m[1] == 'swift_deallocObject':
                    size = state.get('rsi')
                    r[1] = size[1] if size and size[0] == 'number' else None
                    if a != ('object', 0):
                        r[2] = False
                elif a and a[0] in ('loaded', 'object'):
                    r[0].append((a[1], m[1], a[0]))
                else:
                    r[0].append((-1, m[1], 'unknown'))
                    r[2] = False
            state = {k: v for k, v in state.items() if k in SAVED}
            continue
        m = re.match(r'\s*[0-9a-f]+:\s+(\S+)\s*(.*?)\s*(#.*)?$', line)
        if not m:
            continue
        op, args = m[1], [a.strip() for a in re.split(r',\s*(?![^()]*\))', m[2])]
        if op.startswith('call') or op.startswith('jmp') or op.startswith('test') or op.startswith('cmp'):
            continue
        target = REGISTERS.get(args[-1])
        if target is None:
            continue
        value = None
        source = re.match(r'(-?0x[0-9a-f]+)?\((%\w+)\)$', args[0])
        if op.startswith('mov') and args[0].startswith('$'):
            value = ('number', int(args[0][1:], 0))
        elif op.startswith('mov') and args[0] in REGISTERS:
            value = state.get(REGISTERS[args[0]])
        elif source and state.get(REGISTERS.get(source[2]), ('', 0))[0] == 'object':
            offset = state[REGISTERS[source[2]]][1] + int(source[1] or '0', 0)
            value = ('object', offset) if op.startswith('lea') else ('loaded', offset) if op.startswith('mov') else None
        elif op.startswith('push'):
            continue
        state[target] = value
    return out


def main():
    expected = [l.rstrip('\n').split('\t') for l in open(sys.argv[1])]
    code = {}
    for path in sys.argv[2:]:
        code.update(destroyers(path))
    count, seen, shown = collections.Counter(), {}, 0
    for function, metadata, size, releases in expected:
        count['allocations'] += 1
        d = code.get(metadata.replace('.box.', '.unbox.'))
        if d is None:
            count['without a destroyer in the object'] += 1
            print('no destroyer %s for %s' % (metadata, function))
            continue
        want = [(int(x.split(':')[0]), x.split(':')[1]) for x in releases.split()]
        plain = [x for x in want if x[1].startswith('swift_')]
        have = [x for x in d[0]]
        got = [(o, n) for o, n, how in have if how == 'loaded' and n.startswith('swift_') and n.endswith('elease')]
        others = len(want) - len(plain)
        wrong = d[1] != int(size)
        if others == 0:
            wrong |= not d[2] or sorted(plain) != sorted(got) or len(have) != len(got)
            count['compared in full'] += 1
        else:
            # An enum, an array or a deinit has code of its own: the plain ones must all be there.
            wrong |= bool(collections.Counter(plain) - collections.Counter(got))
            count['with an enum, an array or a deinit in it: the size and the plain references compared'] += 1
        if wrong:
            count['WRONG'] += 1
            if shown < 20:
                shown += 1
                print('WRONG %s in %s: %s bytes, releases %s; its destroyer frees %s, releases %s' % (metadata, function, size, want, d[1], have))
    print('%s: %s' % (sys.argv[2].split('/')[-1], ', '.join('%d %s' % (v, k) for k, v in count.items()) or 'no boxes'))
    return 1 if count['WRONG'] or count['without a destroyer in the object'] else 0


sys.exit(main())
