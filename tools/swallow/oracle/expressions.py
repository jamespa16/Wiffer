#!/usr/bin/env python3
"""What swiftc's type checker says about every expression (SELF_HOST_ROADMAP.md SH8).

  expressions.py usrs OUT [--stdlib] [--module NAME] FILES|@LIST
      The place of every declaration of a module, by USR: `usr<TAB>file:offset`.
  expressions.py facts OUT --usrs FILE [--stdlib] [--module NAME] [--flag=F...] FILES|@LIST
      One line for each expression, pattern and loop of every body, default argument
      and initial value, in the checked AST, implicit conversions too:
      `file:start-end<TAB>kind<TAB>type | what it refers to`. The format of
      lib/swallow/swl_expr_facts.swift. The end is where the last token starts.
  expressions.py diff ORACLE SWALLOW [--show N] [--allow FILE] [--by-file]
      Compares two such files node by node.
  expressions.py fixture ORACLE SWALLOW OUT [--allow FILE]
      Writes the second, for the host tests, if the two agree.

Everything is read from `-dump-ast -dump-ast-format json`. A declaration of the
stdlib is named by its place in vendor/swift-stdlib, through its USR, so a program can
be compared though swiftc uses its own binary of that module. Local variables have no
USR there: they are compared by name and type. What the dump lacks is not compared:
whether an expression is an lvalue (but every load is a node of its own), and which
initial values a closure captures by reference.
"""
import collections, json, os, re, shutil, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import oracle

# Not expressions that mean anything after type checking, or the same as another key.
SILENT = {'paren_expr', 'opaque_value_expr'}
SKIP = {'desugared_loop', 'parsed_path', 'parsed_root', 'original_init', 'attrs', 'case_body_variables', 'captures', 'interface_type', 'inherits'}
# Expressions that the dump doesn't call `_expr`.
PLAIN = {'inject_into_optional', 'inout_to_pointer', 'array_to_pointer', 'string_to_pointer', 'pointer_to_pointer', 'unreachable', 'dot_syntax_base_ignored'}
DECLS = {'func_decl', 'accessor_decl', 'constructor_decl', 'destructor_decl', 'var_decl', 'subscript_decl', 'struct_decl', 'class_decl', 'enum_decl'}

def mangled(x, texts):
    stack = [x]
    while stack:
        x = stack.pop()
        if isinstance(x, dict):
            for k, v in x.items():
                if isinstance(v, str):
                    if v.startswith('$e'): texts.add(v)
                    elif v.startswith('s:') and k in ('decl_usr', 'usr'): texts.add('$s' + v[2:])
                else: stack.append(v)
        elif isinstance(x, list): stack += x

def locals_of(x):
    """The types declared in bodies."""
    stack = [x]
    while stack:
        x = stack.pop()
        if isinstance(x, dict):
            if x.get('_kind') in ('struct_decl', 'class_decl', 'enum_decl') and 'L_' in x.get('interface_type', ''): yield x
            stack += x.values()
        elif isinstance(x, list): stack += x

def start_of_arguments(s):
    """Where the `<...>` starts that `s` ends with."""
    depth, i = 0, len(s)
    while i > 0:
        i -= 1
        depth += (s[i] == '>' and s[i - 1] != '-') - (s[i] == '<')
        if depth == 0: return i
    return len(s)

def local_name(s):
    """`Raw #1 in main.f(_: Swift.Int, x: Swift.Int) -> R` as `main.f(_:x:).Raw`."""
    # `main.(P in _0123456789ABCDEF).f(...)` in a private type.
    s = re.sub(r'\((\w+) in _[0-9A-F]{32}\)', r'\1', s)
    def labels(f):
        # `f(_: Swift.Int, x: Swift.Int) -> R` as `f(_:x:)`.
        i = f.find('(')
        if i < 0: return f.split(' : ')[0]
        args = oracle.split(f[i + 1:oracle.balanced(f, i) - 1])
        return f[:i] + '(' + ''.join((re.match(r'(\w+): ', a) or ['', '_'])[1] + ':' for a in args) + ')'
    # `l #1 (Swift.Int) -> R` is a function in a function.
    names = [labels(re.sub(r' #\d+ ?', '', n, count=1)) for n in s.split(' in ') if ' #' in n and not n.startswith('closure')]
    where = labels(s.split(' in ')[-1])
    return where + '.' + '.'.join(reversed(names))

class Walk:
    def __init__(self, texts, usrs, emit): self.t, self.usrs, self.emit = texts, usrs, emit

    def subs(self, s):
        return '' if not s else '<' + ', '.join(self.t.type(x['replacement_type']) for x in s.get('substitutions', [])) + '>'

    def decl(self, d):
        usr = d.get('decl_usr', '')
        if not usr: return d.get('base_name', '') or '?'
        if usr in self.usrs: return self.usrs[usr]
        s = self.t.usr(usr)
        # `main.P.init(x: Swift.Int) -> main.P` as `P.init(x:)`; compiler-made ones have no place.
        s = re.sub(r'^static ', '', s)
        # `S.(in _8C33...).init(x: Swift.Int)` of a type with private properties.
        s = re.sub(r'\(in _[0-9A-F]+\)\.', '', s)
        # `x : Swift.Int in main.f(_:).Raw` for a member of a type in a function.
        s, _, owner = s.partition(' in ') if any(s.endswith(' in ' + x) for x in oracle.LOCALS.values()) else (s, '', '')
        # A `static inline` function of a C header: `c:bridge.h@F@wm_cli`.
        c = re.match(r'c:[\w.]+\.h@F@(\w+)$', s)
        if c: return 'implicit ' + c[1]
        i = s.find('(')
        name, rest = (s, '') if i < 0 else (s[:i], s[i:])
        if rest and '->' in rest:
            args = oracle.split(rest[1:oracle.balanced(rest, 0) - 1])
            rest = '(' + ''.join((re.match(r'(\w+): ', a) or ['', '_'])[1] + ':' for a in args) + ')'
        else: name, rest = re.split(r' : ', s)[0], ''
        name = re.sub(r'<[^<>]*>', '', name)
        return 'implicit ' + (re.split(r'\)\.|\.(?:getter|setter|didset|willset|modify|read|init)\.', owner)[-1] + '.' + name if owner else name.split('.', 1)[-1]) + rest

    def ref(self, d): return self.decl(d) + self.subs(d.get('substitutions'))

    def detail(self, n):
        k = n['_kind']; out = []
        for f in ('decl', 'default_args_owner', 'builtin_initializer', 'initializer', 'to_int_function'):
            if isinstance(n.get(f), dict): out.append(self.ref(n[f]))
        if 'param' in n and isinstance(n['param'], str): out.append('#' + n['param'])
        if 'field #' in n: out.append('.' + n['field #'])
        if n.get('direct_to_storage'): out.append('direct')
        if n.get('super'): out.append('super')
        if 'throws' in n:
            t = n['throws']
            out.append('throws ' + (self.t.type(t.get('thrown_type')) if isinstance(t, dict) else '?'))
        if k == 'closure_expr': out.append('captures(' + ', '.join(sorted(self.decl(c['decl']) if 'decl' in c else '?' for c in n.get('captures', []))) + ')')
        if k == 'open_existential_expr' and n['existential_value'].get('_kind') == 'load_expr': out.append('loaded')
        if k == 'pattern_enum_element': out.append(self.ref(n['element']) if n['element'].get('_kind') == 'decl_ref' else n['element'].get('base_name', {}).get('name', ''))
        if k == 'keypath_expr': out.append('; '.join(self.component(c) for c in n['components']))
        if k in ('pattern_named',): out.append(oracle.full_name(n['name'])[0])
        return ' | '.join(o for o in out if o)

    def component(self, c):
        """What a part of a key path is, and what the path gives up to there."""
        k = c['_kind']
        name = self.ref(c['decl']) if 'decl' in c else '.' + c['index'] if 'index' in c else k
        return name + ': ' + self.t.type(c.get('type'))

    def loop(self, n):
        """Which makeIterator and next a `for` uses."""
        out, stack = [], [n.get('desugared_loop')]
        while stack:
            x = stack.pop()
            if isinstance(x, dict):
                if x.get('_kind') == 'decl_ref' and x.get('base_name') in ('makeIterator', 'next', '_next'): out.append(self.ref(x))
                if x.get('_kind') == 'brace_stmt' and x is not n.get('desugared_loop') and not x.get('implicit'): continue
                stack += x.values()
            elif isinstance(x, list): stack += x
        return ' '.join(sorted(set(out)))

    def walk(self, x, path):
        stack = [(x, '?')]
        while stack:
            x, at = stack.pop()
            if isinstance(x, list):
                stack += [(v, at) for v in reversed(x)]
                continue
            if not isinstance(x, dict): continue
            k = x.get('_kind', '')
            # What a `defer` has in it is a function that is only written as a block.
            if k in DECLS and x.get('implicit') and '$defer' not in json.dumps(x.get('name', '')): continue
            # `Swift.max`: the module isn't a value.
            if k == 'dot_syntax_base_ignored' and x['lhs'].get('decl', {}).get('type_usr') == '' and not x['lhs'].get('type'):
                stack.append((x['rhs'], at)); continue
            # Of derived members.
            if k == 'pattern_binding_decl' and x.get('implicit') and '$kp$' not in json.dumps([e.get('pattern') for e in x['pattern_entries']]): continue
            # Its elements are there by themselves too.
            if k == 'enum_case_decl': continue
            r = x.get('range')
            if isinstance(r, dict) and 'start' in r and k not in ('argument_list', 'parameter_list'): at = (r['start'], r['end'])
            place = '%s:%s' % (path, '%d-%d' % at if at != '?' else at)
            if k.endswith('_expr') and k not in SILENT and not k.startswith('pattern_'):
                d = self.detail(x)
                self.emit('%s\t%s\t%s' % (place, k[:-5], self.t.type(x.get('type')) + (' | ' + d if d else '')))
            elif k.startswith('pattern_') and k not in ('pattern_paren', 'pattern_binding', 'pattern_entry', 'pattern_binding_decl'):
                d = self.detail(x)
                self.emit('%s:%s\t%s\t%s' % (path, at[0], k, self.t.type(x.get('type')) + (' | ' + d if d else '')))
            elif k in PLAIN: self.emit('%s\t%s\t%s' % (place, k, self.t.type(x['type'])))
            elif k == 'for_each_stmt': self.emit('%s\tfor\t%s' % (place, self.loop(x)))
            for f, v in x.items():
                if f in SKIP and not (f == 'original_init' and 'processed_init' not in x) and k != 'capture_list': continue
                if isinstance(v, (dict, list)) and f != 'range': stack.append((v, at))

def options(argv):
    o = {'stdlib': False, 'module': 'main', 'flags': [], 'usrs': [], 'files': []}
    it, part, only = iter(argv), ('1', '1'), None
    for a in it:
        if a == '--stdlib': o['stdlib'], o['module'] = True, 'Swift'
        elif a == '--module': o['module'] = next(it)
        elif a == '--usrs': o['usrs'].append(next(it))
        elif a.startswith('--flag='): o['flags'].append(a[7:])
        elif a == '--part': part = next(it).split('/')
        elif a == '--only': only = re.compile(next(it))
        else: o['files'].append(a)
    # 2/5: the second fifth of the files. The dumps of a large module fill the disk; what is in
    # the other files is named by --usrs.
    o['all'] = oracle.files_of(o['files'])
    # --only PATTERN: the bodies of these alone, with --usrs for the others too.
    o['files'] = [p for p in o['all'] if not only or only.match(p)][int(part[0]) - 1::int(part[1])]
    return o

def dump(o, d, bodies):
    paths = o['files']
    args = oracle.flags(o['module'], o['stdlib'], o['flags'], o['all']) + ['-dump-ast', '-dump-ast-format', 'json', '-suppress-warnings', '-output-filelist', d + '/out.list']
    if not bodies: args.append('-experimental-skip-all-function-bodies')
    with open(d + '/out.list', 'w') as f:
        for i, p in enumerate(paths): f.write('%s/%d.json\n' % (d, i))
    chosen = set(paths)
    for p in o['all']: args += ['-primary-file', p] if p in chosen else [p]
    r = oracle.run(args)
    errors = [l for l in r.stderr.split('\n') if ' error: ' in l]
    if errors or r.returncode: print('swiftc: %d errors, status %d\n%s' % (len(errors), r.returncode, '\n'.join(errors[:10])), file=sys.stderr)

def places(o, trees):
    """USR -> place, for what has one in the source."""
    texts = oracle.Texts(('Swift', o['module'])); texts.done = {}
    out = {}
    for p, t in trees:
        ast = oracle.AST(texts, lambda line: None)
        ast.module, ast.source = o['module'], open(p, 'rb').read()
        ast.t.type = lambda m: ''
        for item in t.get('items', []): ast.member(item, p)
        for item in locals_of(t): ast.member(item, p)
        out.update(ast.usrs)
    return out

def usrs(argv):
    out, o = argv[0], options(argv[1:])
    d = tempfile.mkdtemp(prefix='oracle')
    try:
        dump(o, d, False)
        found = places(o, ((p, json.load(open('%s/%d.json' % (d, i)))) for i, p in enumerate(o['files'])))
        with open(out, 'w') as f: f.writelines('%s\t%s\n' % x for x in sorted(found.items()))
        print('%d declarations' % len(found))
    finally: shutil.rmtree(d)

def facts(argv):
    out, o = argv[0], options(argv[1:])
    known = {}
    for u in o['usrs']: known.update(l.rstrip('\n').split('\t') for l in open(u))
    d = tempfile.mkdtemp(prefix='oracle')
    try:
        dump(o, d, True)
        load = lambda i: json.load(open('%s/%d.json' % (d, i)))
        known.update(places(o, ((p, load(i)) for i, p in enumerate(o['files']))))
        texts = oracle.Texts(('Swift', o['module']))
        for i in range(len(o['files'])): mangled(load(i), texts)
        texts.finish()
        for i in range(len(o['files'])):
            for x in locals_of(load(i)):
                s = (texts.done.get(x['interface_type']) or '').removesuffix('.Type')
                # `Raw #1 in main.f() -> R<A>`: its own parameters are at the end.
                if x.get('generic_signature') and s.endswith('>'): s = s[:start_of_arguments(s)]
                if ' in ' in s: oracle.LOCALS[s] = local_name(s)
        n = [0]
        with open(out, 'w') as f:
            def emit(line): f.write(line + '\n'); n[0] += 1
            for i, p in enumerate(o['files']): Walk(texts, known, emit).walk(load(i).get('items', []), p)
        print('%d files, %d facts' % (len(o['files']), n[0]))
    finally: shutil.rmtree(d)

SHIMS = 'lib/swallow/shims/SwiftShims.swift'
BRIDGE = 'lib/swallow/shims/Bridge.swift'  # bridge.h, for the kernel

def shims(path):
    """The names of what is declared at each place of one of our Swift files for C
    declarations, as `c_name` writes swiftc's."""
    out, owner, at = {}, '', 0
    for line in open(path, 'rb').read().decode('latin-1').split('\n'):
        m = re.match(r'(@frozen )?public struct (\w+)', line)
        if m: owner = m[2]
        elif line.startswith('}'): owner = ''
        m = re.search(r'public (?:var|let) `?(\w+)', line) or re.search(r'public (?=func (\w+))', line)
        if m: out[at + (m.start(1) if line[m.end() - 1] != ' ' else m.end())] = (owner + '.' if owner else '') + m[1]
        m = re.search(r'public (init)\((.*?)\) \{', line)
        if m: out[at + m.start(1)] = owner + '.init(' + ''.join(x.split(':')[0].strip() + ':' for x in m[2].split(',') if x.strip()) + ')'
        at += len(line) + 1
    return out

def c_name(m):
    """`implicit c:@S@Struct@FI@field`, a place that swiftc gives by its C name."""
    parts = m[1].split('@')
    return 'implicit ' + (parts[-3] + '.' if parts[-2:-1] == ['FI'] else '') + parts[-1]

def sugared(line):
    """The dump has `Array<T>` for some `[T]`, `Dictionary<K, V>` for some `[K : V]`."""
    line = re.sub(r'implicit c:(@[\w@]+)', c_name, line)
    start = 0
    while 'Swift.Dictionary<' in line[start:]:
        i = line.index('Swift.Dictionary<', start); depth, j, comma = 0, i + 16, 0
        while j < len(line):
            c = line[j]
            if c in '<([': depth += 1
            elif c in ')]' or c == '>' and line[j - 1] != '-':
                depth -= 1
                if depth == 0: break
            elif c == ',' and depth == 1 and not comma: comma = j
            j += 1
        # A type in it isn't written like that.
        if not comma or re.match(r'>\.(?!Type\b)', line[j:]): start = i + 1; continue
        line = line[:i] + '[' + line[i + 17:comma] + ' :' + line[comma + 1:j] + ']' + line[j + 1:]
    while 'Swift.Array<' in line:
        i = line.index('Swift.Array<'); depth = 0
        for j in range(i + 11, len(line)):
            if line[j] == '<': depth += 1
            elif line[j] == '>' and line[j - 1] != '-':
                depth -= 1
                if depth == 0: break
        line = line[:i] + '[' + line[i + 12:j] + ']' + line[j + 1:]
    return line

def diff(argv):
    show, allow, rest, by_file = 8, [], [], False
    it = iter(argv)
    for a in it:
        if a == '--show': show = int(next(it))
        elif a == '--by-file': by_file = True
        elif a == '--allow': allow = [re.fullmatch(r'(\w+)\t(.*)\t([^\t]*)', l.rstrip('\n')).groups() for l in open(next(it)) if l.strip() and not l.startswith('#')]
        else: rest.append(a)
    theirs, mine = oracle.load(rest[0]), oracle.load(rest[1])
    # The type's path is in the fact already, and a demangled name has it in many ways.
    bare = lambda t: re.sub(r'\| implicit \S.*?\binit\(', '| implicit init(', t)
    # The demangler writes `(P & AnyObject).Type` without the parentheses, and `any P<T>?` with some.
    # The type of `any P<...>` itself: `(any P<...>).Type`, where it has requirements, for `any P.Protocol`.
    own_type = lambda t: re.sub(r'\((any [\w.]+<[^()]*>)\)\.Type', r'\1.Protocol', t)
    plain = lambda t: re.sub(r'\((any [^()?|]*>)\)\?', r'\1?', re.sub(r'\(([^()]* & Swift\.AnyObject)\)\.Type', r'\1.Type', t))
    # In an extension of a protocol it writes the `Self` of `any P<Self.T == Self.T>` as that of the extension.
    own = re.compile(r'(\bany [\w.]+<(?:Self\.\w+ == [^<>]*, )*)A\.(\w+ == )')
    def named(t):
        while own.search(t): t = own.sub(r'\1Self.\2', t)
        return t
    for v in theirs.values(): v[:] = [named(own_type(plain(bare(sugared(t))))) for t in v]
    places = {p: shims(p) for p in (SHIMS, BRIDGE)}
    for v in mine.values():
        for i, t in enumerate(v):
            for p in places:
                if p in t: t = v[i] = re.sub(re.escape(p) + r':(\d+)', lambda m: 'implicit ' + places[p].get(int(m[1]), '?' + m[1]), t)
        v[:] = [own_type(plain(bare(t))) for t in v]
    same, bad, unread, allowed, files = collections.Counter(), collections.defaultdict(list), collections.Counter(), collections.Counter(), collections.defaultdict(lambda: [0, 0])
    for k in list(theirs) + [k for k in mine if k not in theirs]:
        a, b = collections.Counter(theirs.get(k, [])), collections.Counter(mine.get(k, []))
        file = files[k[0].split(':')[0]]
        same[k[1]] += (a & b).total(); file[0] += (a & b).total()
        x, y = sorted((a - b).elements()), sorted((b - a).elements())
        # In `[String : some P]` it doesn't say whose opaque type it is: compared but for that.
        opaque = re.compile(r'([\[ ])<<opaque return type of [^<>]*>>\.\d+\]')
        for t in [t for t in x if re.search(r'[\[ ]some\]', t)]:
            u = next((u for u in y if opaque.sub(r'\1some]', u) == opaque.sub(r'\1some]', t)), None)
            if u is not None: x.remove(t); y.remove(u); allowed[k[1] + ": swiftc writes only `some` for an opaque type in `[]`"] += 1
        if not x and not y: continue
        if any('<?>' in v or v == '?' or v.startswith('? |') for v in x): unread[k[1]] += len(x); continue
        line = '%s\t%s\n    swiftc:  %s\n    swallow: %s' % (k[0], k[1], ' || '.join(x) or '-', ' || '.join(y) or '-')
        for f, pattern, reason in allow:
            if f == k[1] and re.search(pattern, line): allowed[f + ': ' + reason] += 1; break
        else: bad[k[1]].append(line); file[1] += max(len(x), len(y))
    for f in sorted(set(same) | set(bad)):
        print('%-28s %6d same %5d different%s' % (f, same[f], len(bad[f]), ' %5d unreadable' % unread[f] if unread[f] else ''))
    for r, n in allowed.items(): print('allowed: %5d %s' % (n, r))
    if by_file:
        for f, (s, b) in files.items(): print('%-60s %6d same %5d different' % (f, s, b))
    if show:
        # In the order of the source, which has a cause before what follows from it.
        def place(line): m = re.match(r'(.*?):(\d+)', line); return (m[1], int(m[2])) if m else (line, 0)
        for line in sorted((l for v in bad.values() for l in v), key=place)[:show]: print(line)
    total = sum(len(v) for v in bad.values())
    print('\n%d same, %d different' % (sum(same.values()), total))
    return 1 if total else 0

def fixture(argv):
    if diff(argv[:2] + argv[3:] + ['--show', '3']): return 1
    lines = [l.rstrip('\n').split(':', 1)[1].encode() for l in open(argv[1])]
    with open(argv[2], 'wb') as f: f.write(b'\n'.join(sorted(lines)) + b'\n')
    print('%s: %d facts' % (argv[2], len(lines)))
    return 0

if __name__ == '__main__':
    commands = {'usrs': usrs, 'facts': facts, 'diff': diff, 'fixture': fixture}
    if len(sys.argv) < 3 or sys.argv[1] not in commands: sys.exit(__doc__)
    sys.exit(commands[sys.argv[1]](sys.argv[2:]))
