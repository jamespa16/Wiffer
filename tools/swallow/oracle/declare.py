#!/usr/bin/env python3
"""Random protocols and types that conform to them, classes and their subclasses, and generic
signatures: does Swallow refuse what swiftc refuses, and are the signatures, associated types,
witnesses and overrides of the rest the same?

  declare.py SEED...           compares a program for each seed, a line for what differs
  declare.py cSEED...          the same with classes
  declare.py gSEED...          the same with generic parameters and requirements
  declare.py hSEED...          the same with the library's protocols and types, and typealiases
  declare.py dSEED...          the same with a type for a protocol that inherits several, each with an A or B
  declare.py --write SEED OUT  writes the program

A program is made of units that know nothing of each other, one to four protocols and a few
types each, or up to four classes, or protocols with what is generic over them. After compare.sh build; FACTS=another binary. Seconds for a seed.
"""
import argparse
import os
import random
import re
import subprocess
import sys
import tempfile

import oracle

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


class Classes(Unit):
    """A class, subclasses of it, and what they override: mostly right."""

    def __init__(self, r, k):
        self.r, self.k, self.lines, self.classes, self.n = r, k, [], [], 0
        for i in range(r.choice((2, 2, 3, 4))):
            self.cls(i)

    def some(self, own):
        r = self.r
        a = r.choice(['Int', 'Int', 'String', 'Bool'] + own * 2 + [c['name'] + c['some'] for c in self.classes])
        return r.choice([a] * 6 + [f'[{a}]', f'{a}?', f'{a}?', f'({a}, Int)', f'({a}) -> Int', f'() -> {a}', f'({a}) throws -> {a}'])

    def member(self, own):
        r, some = self.r, lambda: self.some(own)
        self.n += 1
        kind = r.choice(('func', 'func', 'func', 'var', 'set', 'stored', 'stored', 'let', 'observed', 'lazy', 'init', 'init', 'subscript', 'accessor'))
        m = {'kind': kind, 'name': f'{kind[0]}{self.n}', 'params': [some() for _ in range(r.choice((0, 1, 1, 2)))], 'result': some(), 'throws': r.choice(('', '', '', ' throws')),
             'place': r.choice(('', '', '', '', 'class ', 'static ')) if kind not in ('init', 'stored', 'let', 'observed', 'lazy') else '',
             'mods': r.choice(('', '', '', '', '', 'final ', 'private ', 'fileprivate ', 'public ')), 'mark': '', 'from': 0}
        if kind == 'func' and self.maybe(0.15):
            m['result'] = r.choice(('Self', 'Self?'))
        if kind == 'init':
            m['mods'] = r.choice(('', '', '', 'required ', 'convenience ', 'convenience ', 'private '))
            m['mark'] = r.choice(('', '', '', '', '?', '!'))
        return m

    def text(self, m, has):
        """The declaration; `has` is what the class's initialisers can delegate to."""
        esc = lambda x: '@escaping ' + x if '->' in x and not x.endswith('?') and not x.startswith('[') else x
        params, kind, name, mods = m['params'], m['kind'], m['name'], m['mods'] + m['place']
        if kind == 'init':
            head = f'{mods}init{m["mark"]}(' + ', '.join(f'{name}{i}: {esc(t)}' for i, t in enumerate(params)) + f'){m["throws"]}'
            return head + ' { ' + has + ' }'
        if kind == 'func':
            return f'{mods}func {name}(' + ', '.join(f'_ x{i}: {esc(t)}' for i, t in enumerate(params)) + f'){m["throws"]} -> {m["result"]} {{ fatalError() }}'
        if kind == 'subscript':
            return f'{mods}subscript(' + ', '.join(f'{name} x{i}: {t}' for i, t in enumerate(params or ['Int'])) + f') -> {m["result"]} {{ get {{ fatalError() }}' + (' set { }' if m['throws'] else '') + ' }'
        t = m['result']
        typed = {'var': f'{t} {{ fatalError() }}', 'set': f'{t} {{ get {{ fatalError() }} set {{ }} }}', 'stored': f'{t} = make()', 'let': f'{t} = make()',
                 'observed': f'{t} = make() {{ {self.r.choice(("willSet", "didSet"))} {{ }} }}', 'lazy': f'{t} = make()', 'accessor': f'{t} {{ get{m["throws"]} {{ fatalError() }} }}', 'observer': f'{t} {{ didSet {{ }} }}'}[kind]
        return ('lazy ' if kind == 'lazy' else '') + f'{mods}{"let" if kind == "let" else "var"} {name}: {typed}'

    def cls(self, i):
        r, name = self.r, f'K{self.k}{"abcd"[i]}'
        own = ['T'] if self.maybe(0.25) else []
        up = r.choice(self.classes) if self.classes and self.maybe(0.95) else None
        arg = r.choice(['Int', 'String'] + own * 3 + (['[T]'] if own else [])) if up and up['own'] else None
        members, lines = [], []
        if up:
            fit = lambda t: re.sub(r'\bT\b', arg, t) if arg else t
            for old in up['members']:
                if not self.maybe(0.55):
                    members.append(dict(old, params=[fit(t) for t in old['params']], result=fit(old['result'])))
                    continue
                m = dict(old, params=[fit(t) for t in old['params']], result=fit(old['result']))
                if m['kind'] in ('stored', 'observed', 'lazy', 'let', 'var', 'set', 'accessor', 'observer'):
                    m['kind'] = r.choice(('set', 'set', 'observer', 'var', 'accessor', 'stored') if m['kind'] not in ('var', 'accessor', 'let') else ('var', 'var', 'accessor', 'set', 'observer'))
                m['mods'] = m['mods'].replace('final ', r.choice(('final ', ''))).replace('private ', r.choice(('private ', ''))).replace('convenience ', r.choice(('convenience ', '')))
                if self.maybe(0.1):
                    m['mods'] += r.choice(('final ', 'public ', 'private ', 'fileprivate '))
                if m['place'] and self.maybe(0.3):
                    m['place'] = r.choice(('class ', 'static ', ''))
                if self.maybe(0.15):
                    m['throws'] = r.choice(('', ' throws'))
                if self.maybe(0.1):
                    m['result'] = r.choice((m['result'].rstrip('?'), m['result'] + '?', self.some(own)))
                if m['params'] and self.maybe(0.1):
                    j = r.randrange(len(m['params']))
                    m['params'][j] = r.choice((m['params'][j].rstrip('?'), m['params'][j] + '?', self.some(own)))
                if m['kind'] == 'init':
                    m['mark'] = r.choice((m['mark'], m['mark'], '', '?'))
                if self.maybe(0.95) and not (m['kind'] == 'init' and 'required' in m['mods']):
                    m['mods'] = 'override ' + m['mods']
                m['mods'] = ' '.join(dict.fromkeys(m['mods'].split())) + (' ' if m['mods'].strip() else '')
                members.append(m)
                lines.append(m)
        for _ in range(r.choice((1, 1, 2, 3))):
            m = self.member(own)
            members.append(m)
            lines.append(m)
        def call(m):
            return '(' + ', '.join(f'{m["name"]}{i}: make()' for i in range(len(m['params']))) + ')'
        def has(m):
            mine = [x for x in lines if x['kind'] == 'init' and x is not m]
            theirs = [x for x in up['members'] if x['kind'] == 'init'] if up else []
            to = None
            if 'convenience' in m['mods'] and mine and self.maybe(0.95):
                x = r.choice(mine)
                to = 'self.init' + call(x)
            elif 'convenience' not in m['mods'] and theirs and self.maybe(0.9):
                x = r.choice(theirs)
                to = 'super.init' + call(x)
            if to is None:
                return r.choice(('fatalError()', 'fatalError()', 'super.init()' if up else 'self.init()'))
            t = 'try ' if x['throws'] and self.maybe(0.95) else ''
            return t + to + ('!' if x['mark'] == '?' and not m['mark'] and self.maybe(0.9) else '')
        def write(m):
            return self.text(m, has(m) if m['kind'] == 'init' else '')
        late = [m for m in lines if self.maybe(0.08)]
        head = f'{r.choice(("", "", "", "final ", "public ", "open "))}class {name}' + ('<T>' if own else '') + (f': {up["name"]}' + (f'<{arg}>' if arg else '') if up else '')
        self.lines.append(head + ' { ' + '; '.join(write(m) for m in lines if m not in late) + ' }')
        if late:
            self.lines.append(f'extension {name} {{ ' + '; '.join(write(m) for m in late) + ' }')
        for m in members:
            m['mods'] = m['mods'].replace('override ', '')
        self.classes.append({'name': name, 'own': own, 'some': '<Int>' if own else '', 'members': members})


class Generics:
    """Protocols whose associated types say much about each other, and signatures over them."""

    def __init__(self, r, k):
        self.r, self.k, self.lines, self.protocols = r, k, [], []
        self.lines.append(f'class B{k} {{ }}')
        self.lines.append(f'final class D{k}<X>: B{k} {{ }}')
        self.lines.append(f'struct S{k}<X, Y: Equatable> {{ }}')
        for i in range(r.choice((1, 2, 2, 3))):
            self.protocol(i)
        for i in range(r.choice((1, 2, 3))):
            self.use(i)

    def maybe(self, p):
        return self.r.random() < p

    def names(self, p):
        return p['names'] if p else []

    def path(self, roots, depth=2):
        """A type parameter: a root and associated types that it probably has."""
        r = self.r
        root, bounds = r.choice(list(roots.items()))
        for _ in range(r.choice((0, 1, 1, 2))):
            if not bounds:
                break
            p = r.choice(bounds)
            if not p['types']:
                break
            n, up = r.choice(list(p['types'].items()))
            root, bounds = f'{root}.{n}', up
        return root, bounds

    def concrete(self, roots):
        r, k = self.r, self.k
        x = r.choice(('Int', 'String', self.path(roots)[0]))
        return r.choice((x, x, 'Int', f'[{x}]', f'{x}?', f'D{k}<{x}>', f'S{k}<{x}, Int>', f'({x}, Int)', f'({x}) -> Int', f'[String: {x}]'))

    def requirement(self, roots):
        r = self.r
        a, _ = self.path(roots)
        kind = r.choice(('same', 'same', 'same', 'concrete', 'proto', 'proto', 'proto', 'std', 'class', 'object'))
        if kind == 'same': return f'{a} == {self.path(roots)[0]}'
        if kind == 'concrete': return f'{a} == {self.concrete(roots)}'
        if kind == 'proto': return f'{a}: {r.choice(self.protocols)["name"]}' if self.protocols else f'{a}: Equatable'
        if kind == 'std': return f'{a}: {r.choice(("Equatable", "Hashable", "Comparable", "Sequence", "Collection", "AnyObject", "BinaryInteger"))}'
        if kind == 'class': return f'{a}: {r.choice((f"B{self.k}", f"D{self.k}<Int>", f"D{self.k}<{self.path(roots)[0]}>"))}'
        return f'{a}: AnyObject'

    def where(self, roots, most):
        n = self.r.choice([0, 1, 1, 2, 2, 3][:most + 2])
        return ' where ' + ', '.join(self.requirement(roots) for _ in range(n)) if n else ''

    def protocol(self, i):
        r, name = self.r, f'P{self.k}{"xyzw"[i]}'
        above = r.sample(self.protocols, min(len(self.protocols), r.choice((0, 0, 1, 2))))
        me = {'name': name, 'types': {n: b for p in above for n, b in p['types'].items()}}
        own = []
        for n in r.sample(NAMES, r.choice((1, 1, 2, 3))):
            bounds = r.sample(self.protocols + [me], r.choice((0, 0, 1, 1)))
            me['types'][n] = bounds
            own.append((n, [b['name'] for b in bounds] + ([r.choice(('Equatable', 'Sequence', 'AnyObject'))] if self.maybe(0.2) else [])))
        self.protocols.append(me)
        text = [f'associatedtype {n}' + (': ' + ', '.join(b) if b else '') + (self.where({'Self': [me]}, 1) if self.maybe(0.2) else '') for n, b in own]
        self.lines.append(f'protocol {name}' + (': ' + ', '.join(p['name'] for p in above) if above else '') + (self.where({'Self': [me]}, 1) if self.maybe(0.2) else '') + ' { ' + '; '.join(text) + ' }')

    def params(self, names):
        roots, text = {}, []
        for n in names:
            b = self.r.sample(self.protocols, self.r.choice((0, 1, 1, 1, min(2, len(self.protocols)))))
            roots[n] = b
            text.append(n + (': ' + ' & '.join(p['name'] for p in b) if b else ''))
        return roots, '<' + ', '.join(text) + '>'

    def use(self, i):
        r, k = self.r, self.k
        roots, text = self.params(['T', 'U', 'V'][:r.choice((1, 2, 2, 3))])
        kind = r.choice(('func', 'func', 'struct', 'extension', 'protocol', 'alias'))
        if kind == 'func':
            return self.lines.append(f'func f{k}{i}{text}(' + ', '.join(f'_: {n}' for n in roots) + ')' + self.where(roots, 4) + ' { }')
        if kind == 'protocol':
            p = r.choice(self.protocols)
            return self.lines.append(f'extension {p["name"]}{self.where({"Self": [p]}, 4)} {{ func e{i}() {{ }}; func g{i}{text}(' + ', '.join(f'_: {n}' for n in roots) + f'){self.where(dict(roots, Self=[p]), 3)} {{ }} }}')
        self.lines.append(f'struct G{k}{i}{text}{self.where(roots, 3 if kind == "struct" else 1)} {{ struct N<W>{self.where(dict(roots, W=[]), 2)} {{ }}; func h<W>(_ w: W){self.where(dict(roots, W=[]), 2)} {{ }} }}')
        if kind == 'extension':
            self.lines.append(f'extension G{k}{i}{self.where(roots, 3)} {{ func m() {{ }}; var v: {self.path(roots)[0]} {{ fatalError() }} }}')
        if kind == 'alias':
            self.lines.append(f'typealias A{k}{i}<W: {r.choice(self.protocols)["name"]}> = G{k}{i}<{", ".join(r.choice(("W", "W", "Int")) for _ in roots)}>{self.where({"W": []}, 1) if self.maybe(0.3) else ""}')


class Library(Generics):
    """The same over the standard library's protocols and types, and with typealiases, which ask
    for what their own parameters have to be though nothing of them remains in the type."""

    def __init__(self, r, k):
        seq = {'name': 'Sequence', 'types': {'Element': []}}
        it = {'name': 'IteratorProtocol', 'types': {'Element': []}}
        seq['types']['Iterator'] = [it]
        col = {'name': 'Collection', 'types': {'Element': [], 'Index': [], 'Iterator': [it]}}
        col['types']['SubSequence'] = col['types']['Indices'] = [col]
        more = [{'name': n, 'types': col['types']} for n in ('BidirectionalCollection', 'RangeReplaceableCollection', 'RandomAccessCollection')]
        rest = [{'name': n, 'types': t} for n, t in (('RawRepresentable', {'RawValue': []}), ('Strideable', {'Stride': []}), ('Hashable', {}), ('Equatable', {}), ('FixedWidthInteger', {'Magnitude': [], 'Stride': []}), ('SetAlgebra', {'Element': []}))]
        self.library = [seq, seq, col, col, it] + more + rest
        super().__init__(r, k)

    def protocol(self, i):
        if not self.protocols:
            self.protocols = self.r.sample(self.library, 4)
            k = self.k
            self.lines.append(f'struct O{k}<K: Hashable> {{ typealias P = (K, Int); typealias Q<U: Sequence> = (K, U.Element); typealias I = Int; struct N {{ }} }}')
            self.lines.append(f'extension O{k} where K: Comparable {{ typealias C = [K]; struct M {{ }} }}')
            self.lines.append(f'typealias H{k}<X: Equatable> = [X]')
            self.lines.append(f'typealias W{k}<X, Y> = (X, Y) where X: Sequence, X.Element == Y')
        super().protocol(i)

    def concrete(self, roots):
        r, k = self.r, self.k
        if self.maybe(0.3):
            return super().concrete(roots)
        x, y = (r.choice(('Int', 'String', self.path(roots)[0], self.path(roots)[0])) for _ in range(2))
        return r.choice((f'Set<{x}>', f'[{x}: {y}]', f'Dictionary<{x}, {y}>.Element', f'Dictionary<{x}, {y}>.Index', f'Set<{x}>.Element', f'Range<{x}>', f'ArraySlice<{x}>', f'Slice<{x}>',
                         f'O{k}<{x}>.P', f'O{k}<{x}>.Q<{y}>', f'O{k}<{x}>.I', f'O{k}<{x}>.N', f'O{k}<{x}>.C', f'O{k}<{x}>.M', f'H{k}<{x}>', f'W{k}<{x}, {y}>', f'[O{k}<{x}>.P?]', f'(key: {x}, value: {y})'))

    def use(self, i):
        r, k = self.r, self.k
        if self.maybe(0.5):
            return super().use(i)
        # What the types in a signature ask.
        roots, text = self.params(['T', 'U'])
        self.lines.append(f'func f{k}{i}{text}(' + ', '.join(f'_: {n}' for n in roots) + f', _: {self.concrete(roots)}) -> {self.concrete(roots)}{self.where(roots, 2)} {{ fatalError() }}')


class Diamond:
    """Which protocol's `A` is inferred first makes a difference, and what is known of it then."""
    def __init__(self, r, k):
        self.lines, protocols, members = [], [], {}
        concrete = ['Int', 'String', 'Bool']
        maybe = lambda p: r.random() < p
        witness = {a: r.choice(concrete) for a in 'AB'}
        if maybe(.3):
            witness['B'] = witness['A']
        same = maybe(.5)
        for i, letter in enumerate(r.sample('abcdefgh', r.choice((2, 2, 3, 4)))):
            name, own, text, defaults = f'P{k}{letter}', [], [], []
            for a, often in ('A', .75), ('B', .3):
                if maybe(often):
                    own.append(a)
                    text.append('associatedtype ' + a + r.choice(('', '', '', ': Equatable')) + (' = ' + r.choice(concrete) if maybe(.15) else ''))
                    if maybe(.45):
                        text.append(f'func v{k}{a.lower()}{i}() -> {a}')
                        members.setdefault(name, []).append(f'func v{k}{a.lower()}{i}() -> {witness[a]} {{ fatalError() }}')
                        if same and maybe(.3):
                            defaults.append((a, text[-1]))
            above = [p for p in protocols if maybe(.25)]
            where = ''
            if same and own and maybe(.4):
                where = ' where A == B' if len(own) == 2 and maybe(.7) else f' where {own[0]} == {r.choice(concrete + ["[Int]"])}'
            self.lines.append(f'protocol {name}{": " * bool(above)}{", ".join(p[0] for p in above)}{where} {{ {"; ".join(text)} }}')
            for a, f in defaults:
                self.lines.append(f'extension {name}{r.choice(("", "", f" where {a} == {r.choice(concrete)}"))} {{ {f} {{ fatalError() }} }}')
            protocols.append((name, set(own).union(*(p[1] for p in above)), {name}.union(*(p[2] for p in above))))
        some = r.sample(protocols, r.randint(2, len(protocols)))
        names, all_ = set().union(*(p[1] for p in some)), set().union(*(p[2] for p in some))
        text, own = [], []
        for a in sorted(names):
            if maybe(.12):
                text.append('associatedtype ' + a)
            if maybe(.67):
                t = r.choice(('{}', '[{}]', 'Self.{}', '[Self.{}]', '{}?'))
                text.append(f'func u{k}{a.lower()}(_ x: {t.format(a)})')
                own.append(f'func u{k}{a.lower()}(_ x: {t.replace("Self.", "").format(witness[a])}) {{ }}')
        r.shuffle(text)
        where = f' where A: {r.choice(("Equatable", "Hashable"))}' if 'A' in names and maybe(.2) else ''
        self.lines.append(f'protocol Z{k}: {", ".join(p[0] for p in some)}{where} {{ {"; ".join(text)} }}')
        stated = [f'Z{k}'] + (r.sample(sorted(all_), 1) if maybe(.3) else [])
        r.shuffle(stated)
        body = own + [m for p in sorted(all_) for m in members.get(p, [])]
        r.shuffle(body)
        if maybe(.1):
            body.insert(0, 'typealias A = ' + witness['A'])
        inherited, body = ', '.join(stated), '; '.join(body)
        if maybe(.25):
            self.lines += [f'struct T{k} {{ }}', f'extension T{k}: {inherited} {{ {body} }}']
        else:
            self.lines.append(f'{r.choice(("struct", "struct", "final class"))} T{k}: {inherited} {{ {body} }}')


def program(seed, count=120):
    if str(seed).startswith('d'):
        r = random.Random(int(str(seed)[1:]))
        return [''] + [' ¶ '.join(Diamond(r, k).lines) for k in range(count)]
    if str(seed).startswith('h'):
        r = random.Random(int(str(seed)[1:]))
        return ['infix operator +++'] + [' ¶ '.join(Library(r, k).lines) for k in range(count)]
    if str(seed).startswith('g'):
        r = random.Random(int(str(seed)[1:]))
        return ['infix operator +++'] + [' ¶ '.join(Generics(r, k).lines) for k in range(count)]
    if str(seed).startswith('c'):
        r = random.Random(int(str(seed)[1:]))
        return ['func make<X>() -> X { fatalError() }'] + [' ¶ '.join(Classes(r, k).lines) for k in range(count)]
    r = random.Random(int(seed))
    return ['infix operator +++'] + [' ¶ '.join(Unit(r, k).lines) for k in range(count)]


HERE = os.path.dirname(os.path.abspath(__file__))
FLAGS = ['-enable-experimental-feature', 'Embedded', '-target', 'x86_64-unknown-none-elf', '-parse-as-library']


def run(command, seconds=300):
    r = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=seconds)
    return r.stdout.decode(errors='replace'), r.stderr.decode(errors='replace')


def errors(text):
    out = {}
    for m in re.finditer(r'\.swift:(\d+):\d+: error: (.*)', text):
        # This one is after the class.
        n = int(m[1]) - (m[2].startswith("'required' initializer") and 'must be provided by subclass' in m[2])
        out.setdefault(n, m[2])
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
    for _ in range(20):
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
    ours = errors(run(facts + ['--quiet'] + (['--expressions'] if str(seed).startswith('c') else []))[1])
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
    a.add_argument('seeds', nargs='*')
    a.add_argument('--write', nargs=2, metavar=('SEED', 'OUT'))
    o = a.parse_args()
    if o.write:
        with open(o.write[1], 'w') as f:
            f.write('\n'.join(program(o.write[0])).replace(' ¶ ', '\n') + '\n')
        return
    os.environ['PATH'] = oracle.TOOLCHAIN + ':' + os.environ['PATH']
    os.chdir(os.path.join(HERE, '../../..'))
    with tempfile.TemporaryDirectory() as folder:
        for seed in o.seeds:
            text, _ = compare(seed, folder)
            print(text[:6000])


main()
