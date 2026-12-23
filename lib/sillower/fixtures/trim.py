#!/usr/bin/env python3
"""trim.py [--tables] < printed.sil > small.sil: what `main` needs of a printed SIL file.

Keeps the declarations and the functions and globals that main leads to, without comments
and debug info, and the vtables of the classes that this code names. Witness tables
and the runtime for existentials, weak references and casts stay with `--tables`: the tables
of the program's own module, and what they lead to."""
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
refs = re.compile(r'(?:function_ref|id|getter|setter|indices_equals|indices_hash|global_addr|global_value|alloc_global|dynamic_function_ref) @("[^"]*"|[\w$.]+)')
by_name = {}
for it in items:
    if it[0].startswith(('sil ', 'sil_global ')):
        by_name[name.search(re.sub(r'@convention\([^)]*\)', '', it[0])).group(1)] = it
# prelude.swift's C functions are called by code that isn't in the SIL.
c_names = re.compile(r'\[asmname "(memcpy|memmove|memset|trunc|swift_once|_swift_reportErrorAt|_swift_allocate|_swift_deallocate|_swift_generateRandomHashSeed)"\]')
# And the runtime, which no SIL names.
runtime = re.compile(r'\[asmname "swift_(?:retain|release|allocObject|initStackObject|setDeallocating|dealloc\w*|isUniquely\w*|dynamicCastClass\w*|bridgeObject\w*|slow\w*)"\]')
if '--tables' in sys.argv:
    runtime = re.compile(r'\[asmname "_?swift_(?!once|report|allocate"|deallocate"|write)\w*"\]|^sil \[export_implementation\] @swift_(?:allocBox|allocError|makeBoxUnique) ')
    c_names = re.compile(c_names.pattern.replace('trunc', '_swift_typedDeallocate|_swift_writeToStandardOutput|_swift_(?:un)?lockStandardOutput|trunc'))
own = [it for it in items if '--tables' in sys.argv and (it[0].startswith('sil_moveonlydeinit') or
       it[0].startswith('sil_witness_table') and ' module Swift ' not in it[0])]
tables = {re.sub(r'^sil_vtable (?:\[\w+\] )*', '', it[0]).rstrip(' {').lstrip('$'): it for it in items if it[0].startswith('sil_vtable')}
kept = {}
entry = re.compile(r': @("[^"]*"|[\w$.]+)')
queue = [n for n, it in by_name.items() if runtime.search(it[0]) and it[0].endswith('{')] + ['main'] + [n for n, it in by_name.items() if c_names.search(it[0]) and it[0].endswith('{')]
wanted = set(queue)
own_refs = re.compile(r'(?::|^\s*) @("[^"]*"|[\w$.]+)(?=\s*(?://|$))')
def follow(it, refs):
    for l in it:
        for r in refs.findall(l):
            if r not in wanted:
                wanted.add(r)
                queue.append(r)
for t in own:
    follow(t[1:], own_refs)
while queue:
    it = by_name[queue.pop()]
    follow(it, refs)
    if queue: continue
    text = '\n'.join(l for w in wanted for l in by_name[w])
    for c, t in tables.items():
        if c not in kept and re.search(r'(?<![\w.])' + re.escape(c) + r'(?![\w<])', text):
            kept[c] = t
            follow(t[1:], entry)
    # What superclasses the library's array storage has, no text here says.
    if any('_ContiguousArrayStorage<' in c for c in kept):
        for c in tables:
            if c not in kept and re.fullmatch(r'__(SwiftNativeNSArray\w*|ContiguousArrayStorageBase)', c):
                kept[c] = tables[c]
                follow(tables[c][1:], entry)
    # Nor those of key paths.
    for c in list(kept):
        m = re.fullmatch(r'(Reference|)(Writable|)KeyPath<(.*)>', c)
        if m:
            depth = [k for k, x in enumerate(m[3]) if x == ',' and m[3][:k].count('<') == m[3][:k].count('>') and m[3][:k].count('(') == m[3][:k].count(')')]
            for s in (f'WritableKeyPath<{m[3]}>' if m[1] else f'KeyPath<{m[3]}>', f'PartialKeyPath<{m[3][:depth[0]]}>', 'AnyKeyPath'):
                if s in tables and s not in kept:
                    kept[s] = tables[s]
                    follow(tables[s][1:], entry)
keep = {id(by_name[w]) for w in wanted} | {id(t) for t in list(kept.values()) + own}
out = []
for it in items:
    if it[0].startswith(('sil ', 'sil_global ')):
        if id(it) not in keep:
            continue
    elif it[0].startswith('sil_') and not it[0].startswith('sil_stage') and id(it) not in keep:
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
