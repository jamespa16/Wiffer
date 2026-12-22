#!/usr/bin/env python3
"""trim.py < printed.sil > small.sil: what `main` needs of a printed SIL file.

Keeps the declarations and the functions and globals that main leads to, without comments
and debug info. Witness tables and vtables go: the programs here need none."""
import re, sys

text = sys.stdin.read()

def bare(line):
    """The line without a comment (not inside a string literal)."""
    quoted, i = False, 0
    while i < len(line):
        c = line[i]
        if quoted and c == '\\':
            i += 1
        elif c == '"':
            quoted = not quoted
        elif not quoted and line.startswith('//', i):
            return line[:i].rstrip()
        i += 1
    return line.rstrip()

lines = [bare(l) for l in text.split('\n')]
items, i = [], 0
while i < len(lines):
    if lines[i].startswith(('sil ', 'sil_')):
        j = i + 1
        if lines[i].endswith('{'):
            while lines[j] != '}':
                j += 1
            j += 1
        items.append(lines[i:j])
        i = j
    elif lines[i]:
        j = i
        while j < len(lines) and not lines[j].startswith(('sil ', 'sil_')):
            j += 1
        items.append(lines[i:j])
        i = j
    else:
        i += 1

name = re.compile(r'@("[^"]*"|[\w$.]+)')
refs = re.compile(r'(?:function_ref|global_addr|global_value|alloc_global|dynamic_function_ref) @("[^"]*"|[\w$.]+)')
by_name = {}
for it in items:
    if it[0].startswith(('sil ', 'sil_global ')):
        by_name[name.search(re.sub(r'@convention\([^)]*\)', '', it[0])).group(1)] = it
# prelude.swift's C functions are called by code that isn't in the SIL.
c_names = re.compile(r'\[asmname "(memcpy|memset|trunc|swift_once|_swift_reportErrorAt)"\]')
queue = ['main'] + [n for n, it in by_name.items() if c_names.search(it[0]) and it[0].endswith('{')]
wanted = set(queue)
while queue:
    it = by_name[queue.pop()]
    for l in it:
        for r in refs.findall(l):
            if r not in wanted:
                wanted.add(r)
                queue.append(r)
keep = {id(by_name[w]) for w in wanted}
out = []
for it in items:
    if it[0].startswith(('sil ', 'sil_global ')):
        if id(it) not in keep:
            continue
    elif it[0].startswith('sil_') and not it[0].startswith('sil_stage'):
        continue
    nested = False
    for l in it:
        if nested:                              # the expression of a debug_value has a body of its own
            nested = not l.startswith('  }')
        elif re.match(r'\s+(debug_value|debug_step)\b', l):
            nested = l.endswith('{')
        elif l:
            out.append(l)
    out.append('')
print('\n'.join(out))
