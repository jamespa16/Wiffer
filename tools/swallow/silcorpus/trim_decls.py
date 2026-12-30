#!/usr/bin/env python3
"""trim_decls.py Swift.decls out.decls

Reduces the standard library's header (from stdlib.sh) to what lib/siltext reads from it:
types, extensions that say something, stored properties, cases, typealiases, associated
types and deinits, without attributes and access levels. lib/silload/fixtures/Swift.decls
is the result; siltext's reader finds the same in both.
"""
import re
import sys

ATTRIBUTE = re.compile(r'^@(?!_hasStorage|_rawLayout|_eagerMove|_addressableForDependencies|_alignment|sil_|unchecked)\w+(\((?:[^()"]|"[^"]*"|\([^()]*\))*\))? ?')
MODIFIER = re.compile(r'^(public|internal|private|fileprivate|open|package|final|override|nonisolated|frozen)(\(\w+\))? ')
TYPE = re.compile(r'^(indirect )?(struct|enum|class|protocol|extension|actor) ')
MEMBER = re.compile(r'^(indirect )?(case|typealias|associatedtype|deinit)\b')


def strip(s):
    """Without the attributes and access levels in front; what stays is put back."""
    kept = ''
    while True:
        m = ATTRIBUTE.match(s) or MODIFIER.match(s)
        if m:
            s = s[m.end():]
            continue
        m = re.match(r'(@_hasStorage|@_eagerMove|@_addressableForDependencies|@_alignment\(\d+\)|@_rawLayout\([^)]*\)|static|weak|unowned(\(\w+\))?|indirect) ', s)
        if not m:
            return kept + s
        kept += m.group(0)
        s = s[m.end():]


def main():
    source = open(sys.argv[1], encoding='utf-8').read().split('\n')
    out, open_types, pending = [], [], ''
    for line in source:
        # Attributes of a declaration can be on the lines before it.
        s = strip(line.strip())
        if s.startswith('@_rawLayout') and s.endswith(')'):
            pending = s + ' '
            continue
        if not s:
            continue
        bare = re.sub(r'^(@_rawLayout\([^)]*\) |@_eagerMove |@_addressableForDependencies |@_alignment\(\d+\) )+', '', s)
        if TYPE.match(bare) and s.endswith('{'):
            open_types.append(len(out))
            out.append(pending + s)
        elif s == '}' and line[:1] in ('}', ' ') and open_types and len(line) - len(line.lstrip()) == 2 * (len(open_types) - 1):
            i = open_types.pop()
            if len(out) == i + 1 and out[i].startswith('extension') and ' : ' not in out[i].split(' where ')[0]:
                out.pop()
            else:
                out.append('}')
        elif '@_hasStorage' in s and 'static ' not in s:
            out.append(re.sub(r' \{ get.*', '', s))
        elif MEMBER.match(s):
            out.append(s)
        pending = ''
    if open_types:
        sys.exit('unbalanced braces')
    open(sys.argv[2], 'w', encoding='utf-8').write('\n'.join(out) + '\n')


main()
