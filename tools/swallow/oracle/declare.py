#!/usr/bin/env python3
"""Random protocols and types that conform to them: does Swallow refuse what swiftc refuses,
and are the signatures, associated types and witnesses of the rest the same?

  declare.py SEED...           compares a program for each seed, a line for what differs
  declare.py --write SEED OUT  writes the program

A program is made of units that know nothing of each other, one to four protocols and a few
types each. After compare.sh build; FACTS=another binary. Seconds for a seed.
"""
import argparse
import os
import random
import re
import subprocess
import sys
import tempfile

NAMES = ['A', 'B', 'E']
CONCRETE = ['Int', 'String', '[Int]', 'Int?', 'Bool', '(Int, String)', '[String: Int]']


class Unit:
    def __init__(self, r, k):
        self.r, self.k, self.lines, self.protocols, self.defaults = r, k, [], [], set()
        for i in range(r.choice((1, 1, 2, 2, 3))):
            self.protocol(i)
        for i in range(r.choice((1, 2, 2, 3))):
            self.type(i)

    def maybe(self, p):
        return self.r.random() < p

    def use(self, names):
        """A type that a requirement mentions."""
        r = self.r
        a = r.choice(names + ['Self', 'Int']) if names else r.choice(('Self', 'Int', 'String'))
        return r.choice([a] * 5 + [f'[{a}]', f'{a}?', f'({a}, Int)', f'({a}) -> Int', f'[String: {a}]'])

    def requirement(self, n, names):
        r, use = self.r, lambda: self.use(names)
        kind = r.choice(('func', 'func', 'func', 'two', 'var', 'var', 'set', 'static', 'init', 'subscript', 'generic', 'mutating', 'throws', 'op'))
        t, u = use(), use()
        esc = lambda x: '@escaping ' + x if '->' in x else x
        return {'func': ('', f'func f{n}(_ x: {esc(t)}) -> {u}'), 'two': ('', f'func f{n}(a: {esc(t)}, b: {esc(u)})'), 'var': ('', f'var v{n}: {t} {{ get }}'), 'set': ('', f'var v{n}: {t} {{ get set }}'),
                'static': ('', f'static func s{n}(_ x: {esc(t)}) -> {u}'), 'init': ('', f'init(n{n}: {esc(t)})'), 'subscript': ('', f'subscript(i{n} i: {t}) -> {u} {{ get }}'),
                'generic': ('', f'func g{n}<T: {r.choice(("Equatable", "Hashable", "Comparable"))}>(_ x: T, _ y: {esc(t)}) -> T'), 'mutating': ('', f'mutating func m{n}(_ x: {esc(t)}) -> {u}'),
                'throws': ('', f'func t{n}() throws -> {t}'), 'op': ('', f'static func +++ (a: Self, b: Self) -> {t if "->" not in t else "Int"}')}[kind][1]

    def protocol(self, i):
        r, name = self.r, f'P{self.k}{"xyzw"[i]}'
        above = r.sample(self.protocols, min(len(self.protocols), r.choice((0, 1, 1, 2))))
        inherited = [n for p in above for n in p['names']]
        own, text = [], []
        for n in r.sample(NAMES, r.choice((0, 1, 1, 2))):
            bound = r.choice(['', '', '', ': Equatable', ': Hashable'] + [': ' + p['name'] for p in self.protocols])
            default = f' = {r.choice(CONCRETE)}' if self.maybe(0.25) else ''
            where = f' where {n} == Int' if self.maybe(0.05) else ''
            text.append(f'associatedtype {n}{bound}{default}{where}')
            own.append(n)
        names = sorted(set(own + inherited))
        needs = [self.requirement(f'{i}{j}', names) for j in range(r.choice((1, 2, 2, 3, 4)))]
        where = ''
        if names and self.maybe(0.15):
            n = r.choice(names)
            where = ' where ' + r.choice([f'{n} == Int', f'{n}: Equatable', f'{n} == [Int]', f'Self.{n}: Comparable'] + ([f'{names[0]} == {names[-1]}'] if len(names) > 1 else []))
        inherit = ': ' + ', '.join(p['name'] for p in above) if above else ''
        primary = f'<{own[0]}>' if own and self.maybe(0.2) else ''
        self.lines.append(f'protocol {name}{primary}{inherit}{where} {{ ' + '; '.join(text + needs) + ' }')
        me = {'name': name, 'names': names, 'needs': needs, 'above': above}
        self.protocols.append(me)
        # Defaults, some of them only where something is known.
        for need in needs + [n for p in above for n in p['needs']]:
            if self.maybe(0.3):
                self.defaults.add(need)
                cond = ''
                if names and self.maybe(0.4):
                    n = r.choice(names)
                    cond = ' where ' + r.choice([f'{n} == Int', f'{n}: Equatable', f'{n} == String', f'{n}: Collection'])
                self.lines.append(f'extension {name}{cond} {{ {self.body(need)} }}')

    @staticmethod
    def body(need):
        if ' { get' in need:
            return need.replace('{ get set }', '{ get { fatalError() } set { } }').replace('{ get }', '{ fatalError() }')
        return need + ' { fatalError() }'

    def type(self, i):
        r, name = self.r, f'T{self.k}{"abc"[i]}'
        kind = r.choice(('struct', 'struct', 'struct', 'final class', 'class', 'enum'))
        params = r.choice(([], [], [], ['T'], ['T', 'U']))
        to = r.choice(self.protocols)
        names, needs, seen, stack = to['names'], [], set(), [to]
        while stack:
            p = stack.pop()
            if p['name'] not in seen:
                seen.add(p['name'])
                needs += p['needs']
                stack += p['above']
        choice = {n: r.choice(CONCRETE + ['Int'] * 9 + params * 3 + [f'[{p}]' for p in params]) for n in names}
        members = []
        for n in names:
            if self.maybe(0.25):
                members.append(f'typealias {n} = {choice[n]}')
            elif self.maybe(0.05):
                members.append(f'struct {n} {{ }}')
        def filled(need, choice):
            t = re.sub(r'\b(?:Self\.)?([ABE])\b', lambda m: choice.get(m[1], m[1]), need)
            if kind == 'class' and self.maybe(0.7):
                t = re.sub(r'\bSelf\b', name + (f'<{", ".join(params)}>' if params else ''), t)
            if kind != 'struct' and kind != 'enum':
                t = t.replace('mutating ', '')
            if kind == 'class' and t.startswith('init'):
                t = 'required ' + t
            return self.body(t)
        for need in needs:
            if self.maybe(0.6 if need in self.defaults else 0.985):
                members.append(filled(need, choice))
            if self.maybe(0.12):
                # Another one beside it, which can or can't be a witness.
                members.append(filled(need, {n: r.choice(CONCRETE + params) for n in names}))
        members = list(dict.fromkeys(members))
        r.shuffle(members)
        head = f'{kind} {name}' + (f'<{", ".join(p + r.choice(["", "", ": Equatable"]) for p in params)}>' if params else '')
        cond = f' where {params[0]}: {r.choice(("Hashable", "Comparable"))}' if params and self.maybe(0.3) else ''
        if cond or self.maybe(0.3):
            cut = r.randint(0, len(members))
            self.lines.append(head + ' { ' + '; '.join(members[:cut]) + ' }')
            self.lines.append(f'extension {name}: {to["name"]}{cond} {{ ' + '; '.join(m for m in members[cut:]) + ' }')
        else:
            self.lines.append(f'{head}: {to["name"]} {{ ' + '; '.join(members) + ' }')


def program(seed, count=120):
    r = random.Random(seed)
    return ['infix operator +++'] + [' ¶ '.join(Unit(r, k).lines) for k in range(count)]


HERE = os.path.dirname(os.path.abspath(__file__))
FLAGS = ['-enable-experimental-feature', 'Embedded', '-target', 'x86_64-unknown-none-elf', '-parse-as-library']


def run(command, seconds=300):
    r = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=seconds)
    return r.stdout.decode(errors='replace'), r.stderr.decode(errors='replace')


def errors(text):
    out = {}
    for m in re.finditer(r'\.swift:(\d+):\d+: error: (.*)', text):
        out.setdefault(int(m[1]), m[2])
    return out


def compare(seed, folder):
    units = program(seed)
    path = os.path.join(folder, 'declare.swift')
    # The line of each declaration, and its unit.
    lines, unit = [], []
    for k, u in enumerate(units):
        for d in u.split(' ¶ '):
            lines.append(d)
            unit.append(k)

    def write():
        with open(path, 'w') as f:
            f.write('\n'.join(lines) + '\n')
    write()
    facts = [os.environ.get('FACTS', 'build/oracle/swallow-facts'), '-D', 'SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', '-D', 'SWIFT_STDLIB_HAS_STDIN',
             '--facts', 'main', '--module', 'SwiftShims', 'lib/swallow/shims/SwiftShims.swift', '--module', 'Swift', '@build/oracle/Swift.list', '--module', 'main', path]
    print('== seed', seed, flush=True)
    def swiftc():
        r = subprocess.run(['swiftc', '-frontend', '-typecheck', '-diagnostic-style=llvm', *FLAGS, path], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, timeout=300)
        return errors(r.stderr.decode(errors='replace')), r.returncode not in (0, 1)

    # It stops at a unit that it crashes on, with no errors for the later ones.
    theirs, crashed = swiftc()
    every = list(lines)
    for _ in range(5):
        if not crashed:
            break
        some = sorted({unit[i] for i in range(len(lines)) if lines[i]} - {0})
        while len(some) > 1:
            half = some[:len(some) // 2]
            for i, k in enumerate(unit):
                lines[i] = every[i] if k in half or k == 0 else ''
            write()
            some = half if swiftc()[1] else some[len(some) // 2:]
        print('swiftc crashes on, left out:', units[some[0]])
        every = [l if unit[i] != some[0] else '' for i, l in enumerate(every)]
        lines[:] = every
        write()
        theirs, crashed = swiftc()
    if crashed:
        print('swiftc still crashes: what follows is not a comparison')
    ours = errors(run(facts + ['--quiet'])[1])
    x, y = {unit[n - 1] for n in theirs}, {unit[n - 1] for n in ours}
    for k in sorted(x ^ y):
        said = theirs if k in x else ours
        n = next(n for n in sorted(said) if unit[n - 1] == k)
        print('silent:' if k in x else 'ours:', said[n], '|', lines[n - 1])
    print(f'{len(x)} of {len(units) - 1} units refused by swiftc, {len(x & y)} of them by both, {len(y - x)} only by Swallow', flush=True)
    for i, k in enumerate(unit):
        if k in x | y:
            lines[i] = ''
    write()
    a, b, tool = path + '.x', path + '.y', os.path.join(HERE, 'oracle.py')
    print(run([sys.executable, tool, 'facts', a, '--module', 'main', path], 600)[1], end='')
    with open(b, 'w') as f:
        f.write(run(facts)[0])
    text = run([sys.executable, tool, 'diff', a, b, '--show', '100000', '--allow', os.path.join(HERE, 'allow.txt')])[0]
    return text, '\n'.join(lines).encode()


def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument('seeds', nargs='*', type=int)
    a.add_argument('--write', nargs=2, metavar=('SEED', 'OUT'))
    o = a.parse_args()
    if o.write:
        with open(o.write[1], 'w') as f:
            f.write('\n'.join(program(int(o.write[0]))).replace(' ¶ ', '\n') + '\n')
        return
    os.chdir(os.path.join(HERE, '../../..'))
    with tempfile.TemporaryDirectory() as folder:
        for seed in o.seeds:
            text, _ = compare(seed, folder)
            print(text[:6000])


main()
