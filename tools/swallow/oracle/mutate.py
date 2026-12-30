#!/usr/bin/env python3
"""Programs with a slip of the pen: copies of the functions and types of a valid file, each with
one or two tokens changed. Does Swallow refuse the copies that swiftc refuses, and have the
others the same typed tree?

  mutate.py FILE SEED...            a line for each copy that differs; FILE as everyday, a file
                                    of lib/swallow/tests/expr, or a path
  mutate.py FILE SEED --write OUT   writes the program

After compare.sh build; FACTS=another binary. Seconds for a seed.
"""
import argparse
import os
import random
import re
import subprocess
import sys
import tempfile

import oracle

HERE = os.path.dirname(os.path.abspath(__file__))
TARGET = ['-enable-experimental-feature', 'Embedded', '-target', 'x86_64-unknown-none-elf', '-parse-as-library']
TOKEN = re.compile(r'"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*[\s\S]*?\*/|0x[0-9a-fA-F_]+|\d[\d_]*(?:\.\d+)?|`?[A-Za-z_]\w*`?|\$\d+|#\w+|@\w+|[-+*/%=<>!&|^~?.]+|\s+|.')
TYPES = ['Int', 'String', 'Double', 'Bool', 'UInt8', '[Int]', 'Int?', 'Any', 'Character', '()']
LITERALS = ['0', '1', '-1', '2.5', '"a"', 'nil', 'true', '[]', '[1]', '[:]', '(1, 2)', '{ $0 }', '{ }', '.init()', '.some(1)', '""']
OPERATORS = [['+', '-', '*', '/', '%', '&+', '&', '|', '<<', '??', '==', '...', '..<', '&&'], ['==', '!=', '<', '>', '<=', '>=', '===', '~=', '&&', '||', '='],
             ['=', '+=', '-=', '*=', '|=', '=='], ['&&', '||', '==', '+'], ['...', '..<', '+', '=='], ['??', '||', '+', '==']]
KEYWORDS = {'let': ['var'], 'var': ['let'], 'try': ['', 'try?', 'try!'], 'inout': ['', 'borrowing', 'consuming'], 'some': ['any', ''], 'any': ['some', ''], 'as': ['is'], 'is': ['as'], 'self': ['Self', 'super', '$0'],
            'Self': ['self'], 'struct': ['class', 'enum'], 'class': ['struct', 'final class'], 'static': ['', 'mutating'], 'mutating': ['', 'static'], 'throws': ['', 'rethrows'], 'rethrows': ['throws', ''],
            'break': ['continue', 'return'], 'continue': ['break'], 'return': ['', 'throw'], 'true': ['1', 'false'], 'false': ['nil'], 'nil': ['0', '.none'], 'if': ['guard', 'while'], 'while': ['if'],
            'override': [''], 'final': [''], 'lazy': [''], 'weak': ['unowned', ''], 'private': ['fileprivate', 'public'], 'get': ['set'], 'where': [',', '&&'], 'throw': ['return', 'try'], 'indirect': ['']}
WORDS = set(KEYWORDS) | set('func init deinit subscript extension protocol enum case switch default for in repeat do catch guard else import typealias associatedtype defer convenience required operator infix prefix postfix'.split())


def blocks(text):
    """The top-level functions and types: their names and texts."""
    out, at, depth, start = [], 0, 0, None
    for m in TOKEN.finditer(text):
        t = m[0]
        if depth == 0 and (m.start() == 0 or text[m.start() - 1] == '\n') and not t.isspace():
            start = m.start()
        if t in '({[' and len(t) == 1:
            depth += 1
        if t in ')}]' and len(t) == 1:
            depth -= 1
            if depth == 0 and t == '}' and start is not None and (m.end() == len(text) or text[m.end()] == '\n'):
                whole = text[start:m.end()]
                head = re.match(r'(?:@\w+(?:\([^)\n]*\))? )*(?:final |indirect |public |private )*(func|struct|class|enum) (\w+)', whole)
                if head:
                    out.append((head[1], head[2], whole))
                start = None
    return out


def beside(whole):
    """What else is declared on a block's lines: `struct A { }; enum B { }` has B."""
    out, depth, last = [], 0, ''
    for m in TOKEN.finditer(whole):
        t = m[0]
        if depth == 0 and last == ';' and not t.isspace():
            head = re.match(r'(?:final |indirect |public |private )*(func|struct|class|enum|protocol|typealias) (\w+)', whole[m.start():])
            if head:
                out.append((head[1], head[2]))
        depth += (t in '({[') - (t in ')}]')
        last = last if t.isspace() else t
    return out


def slip(r, tokens):
    """Changes a token, if there is something to change it to."""
    places = [i for i, t in enumerate(tokens) if not t.isspace() and not t.startswith(('//', '/*'))]
    names = [t for t in tokens if re.fullmatch(r'[a-z_]\w*', t) and t not in WORDS]
    types = [t for t in tokens if re.fullmatch(r'[A-Z]\w*', t) and t not in WORDS]
    i = r.choice(places[2:])
    t = tokens[i]
    if i > 1 and tokens[i - 2] in ('struct', 'class', 'enum', 'protocol', 'typealias', 'associatedtype'):
        return False  # The others would mean something else by `Int`.
    if t in KEYWORDS:
        tokens[i] = r.choice(KEYWORDS[t])
    elif t in WORDS or t in '(){}[],;:' or t[0] in '#@':
        # Two neighbours of a comma change places, a label goes, or an argument does.
        if t == ',' and 0 < i < len(tokens) - 2:
            tokens[i - 1], tokens[i + 2] = tokens[i + 2], tokens[i - 1]
            return tokens[i - 1] not in '(){}[]' and tokens[i + 2] not in '(){}[]'
        if t == ':' and tokens[i - 1] in names:
            tokens[i - 1] = r.choice(['', '_ ' + tokens[i - 1], r.choice(names)])
            if not tokens[i - 1]:
                tokens[i] = ''
        elif t == '(' and tokens[i + 1] != ')':
            tokens[i] = r.choice(['(&', '(try ', '(b: ', '(1, '])
        elif t == ')' and tokens[i - 1] != '(':
            tokens[i] = r.choice([')!', ')?', ', 1)', ')()', ' as Any)', ').self', '.0)', '?)'])
        elif t == ']':
            tokens[i] = r.choice([']?', ']!', '].first', ', 1]', '][0]'])
        else:
            return False
    elif t[0].isdigit() or t[0] == '"':
        tokens[i] = r.choice(LITERALS)
    elif re.fullmatch(r'[-+*/%=<>!&|^~?.]+', t):
        if t in ('?', '!', '&', '-', '?.', '!.', '~'):
            tokens[i] = r.choice({'?': ['', '!', '??'], '!': ['', '?'], '&': [''], '-': ['', '!', '~'], '?.': ['.', '!.'], '!.': ['.', '?.'], '~': ['-', '!']}[t])
        elif t == '.':
            tokens[i] = r.choice(['?.', '!.', ''])
        elif t == '->':
            tokens[i] = r.choice(['throws ->', '-> () ->', 'async ->'])
        else:
            group = [g for g in OPERATORS if t in g]
            if not group:
                return False
            tokens[i] = r.choice(r.choice(group))
    elif t in types:
        tokens[i] = r.choice(types + TYPES + [t + '?', '[' + t + ']', 'any ' + t, t + '.Type', 'inout ' + t])
    elif t in names or t[0] == '$':
        tokens[i] = r.choice([r.choice(names or [t])] * 4 + [r.choice(LITERALS), t + '?', t + '!', t + '.count', t + '.first', '&' + t, 'try ' + t, t + '()', t + '[0]', '(' + t + ' as Any)', t + '.0', '-' + t, '!' + t, '$0', 'self.' + t])
    else:
        return False
    return True


def program(name, seed, count=150):
    path = name if os.path.exists(name) else os.path.join(HERE, '../../../lib/swallow/tests/expr', name + '.swift')
    r = random.Random(f'{os.path.basename(path)} {seed}')
    text = open(path).read()
    all = blocks(text)
    lines = text.rstrip().split('\n')
    unit = [-1] * len(lines)
    for k in range(count):
        kind, own, whole = r.choice(all)
        for _ in range(20):
            tokens = TOKEN.findall(whole)
            if all_of(slip(r, tokens) for _ in range(r.choice((1, 1, 1, 2)))) and ''.join(tokens) != whole:
                break
        # What uses its own name means the copy, but in a function.
        new = ''.join(tokens)
        for kind, own in [(kind, own)] + beside(whole):
            new = re.sub(r'\b(func )' + own + r'\b' if kind == 'func' else r'\b()' + own + r'\b', lambda m: f'{m[1]}{own}_m{k}', new, count=1 if kind == 'func' else 0)
        added = new.split('\n')
        lines += added
        unit += [k] * len(added)
    return lines, unit


def all_of(changes):
    return all(list(changes))


def run(command, seconds=300):
    r = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=seconds)
    return r.stdout.decode(errors='replace'), r.stderr.decode(errors='replace'), r.returncode


def errors(text):
    out = {}
    for m in re.finditer(r'\.swift:(\d+):\d+: error: (.*)', text):
        # This one is after the class.
        out.setdefault(int(m[1]) - (m[2].startswith("'required' initializer") and 'must be provided by subclass' in m[2]), m[2])
    return out


def compare(name, seed, folder):
    lines, unit = program(name, seed)
    path = os.path.join(folder, 'mutate.swift')

    def write():
        with open(path, 'w') as f:
            f.write('\n'.join(lines) + '\n')

    def drop(units):
        for i, k in enumerate(unit):
            if k in units:
                lines[i] = ''
        write()

    def swiftc(mode):
        return run(['swiftc', '-frontend', mode, '-diagnostic-style=llvm', *TARGET, path])[1:]
    facts = [os.environ.get('FACTS', 'build/oracle/swallow-facts'), '-D', 'SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', '-D', 'SWIFT_STDLIB_HAS_STDIN',
             '--expressions', '--facts', 'main', '--module', 'SwiftShims', 'lib/swallow/shims/SwiftShims.swift', '--module', 'Swift', '@build/oracle/Swift.list', '--module', 'main', path]
    print('==', name, seed, flush=True)
    write()
    # What isn't even Swift can change what the lines after it are.
    broken = set()
    for _ in range(30):
        said = {n: e for n, e in errors(swiftc('-parse')[0]).items() if n <= len(unit)}
        bad = {unit[n - 1] for n in said}
        if not bad - broken:
            break
        broken |= bad
        if -1 in bad:
            print('a copy spoils the others:', [e for n, e in said.items() if unit[n - 1] == -1][:2])
        drop(bad - {-1})
    crashes = set()
    while True:
        text, code = swiftc('-typecheck')
        where = [int(n) for n in re.findall(r'\.swift:(\d+):\d+', text[text.find('Stack dump'):])] if 'Stack dump' in text else []
        k = next((unit[n - 1] for n in reversed(where) if unit[n - 1] >= 0 and unit[n - 1] not in crashes), None)
        if k is None:
            break
        crashes.add(k)
        drop({k})
    if 'Stack dump' in text:
        print('swiftc crashes: this is no comparison')
        return False
    slow = {unit[n - 1] for n, e in errors(text).items() if 'in reasonable time' in e}
    drop(slow)
    theirs = {n: e for n, e in errors(text).items() if unit[n - 1] not in slow}
    said = run(facts + ['--quiet'])
    ours = errors(said[1])
    if said[2] not in (0, 1):
        print('Swallow ends with', said[2])
    x, y = {unit[n - 1] for n in theirs}, {unit[n - 1] for n in ours}
    if -1 in x | y:
        print('a copy spoils the others:', next((theirs if -1 in x else ours)[n] for n in (theirs if -1 in x else ours) if unit[n - 1] == -1))
    for k in sorted(x ^ y):
        n = min(n for n in (theirs if k in x else ours) if unit[n - 1] == k)
        print('silent:' if k in x else 'ours:', (theirs if k in x else ours)[n], '|', lines[n - 1].strip()[:700])
    print(f'{max(unit) + 1} copies, {len(broken)} no Swift, {len(slow) + len(crashes)} too much for swiftc, {len(x)} refused by it, {len(x & y)} of them by both, {len(y - x)} only by Swallow', flush=True)
    drop((x | y) - {-1})
    a, b, tool = path + '.x', path + '.y', os.path.join(HERE, 'expressions.py')
    run([sys.executable, tool, 'facts', a, '--usrs', 'build/oracle/Swift.usrs', '--module', 'main', '--flag=-parse-as-library', path], 600)
    with open(b, 'w') as f:
        f.write(run(facts)[0])
    text = run([sys.executable, tool, 'diff', a, b, '--show', '100000', '--allow', os.path.join(HERE, 'allow-expressions.txt')])[0].split('\n')
    source, seen = '\n'.join(lines).encode(), set()
    for k, line in enumerate(text):
        m = re.search(r'\.swift:(\d+)(?:-\d+)?\t(\w+)$', line)
        if m:
            n = source.count(b'\n', 0, int(m[1]))
            if unit[n] not in seen:
                seen.add(unit[n])
                print('differs: ' + lines[n].strip()[:700], m[2], *(t.strip() for t in text[k + 1:k + 3]), sep=' | ')
    print(next((t for t in reversed(text) if t.endswith(' different')), 'no facts'), flush=True)
    return not seen and x == y


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('file')
    a.add_argument('seeds', nargs='*')
    a.add_argument('--write', metavar='OUT')
    o = a.parse_args()
    if o.write:
        with open(o.write, 'w') as f:
            f.write('\n'.join(program(o.file, o.seeds[0])[0]) + '\n')
        return
    os.environ['PATH'] = oracle.TOOLCHAIN + ':' + os.environ['PATH']
    os.chdir(os.path.join(HERE, '../../..'))
    with tempfile.TemporaryDirectory() as folder:
        sys.exit(0 if all_of(compare(o.file, s, folder) for s in o.seeds) else 1)


main()
