#!/usr/bin/env python3
"""Compares Swallow's declaration checker with swiftc (SELF_HOST_ROADMAP.md SH7).

  oracle.py facts OUT [--stdlib] [--module NAME] [--flag=F...] FILES|@LIST
      Runs swift-frontend over the files as one module and writes what it found out
      about each declaration, one fact a line, to OUT: the format of
      lib/swallow/swl_sema_facts.swift. --stdlib passes what the vendored stdlib needs.
  oracle.py diff ORACLE SWALLOW [--field F] [--show N] [--allow FILE]
      Counts facts that agree and lists those that don't, by field. --allow names a
      file of `field<TAB>regex<TAB>reason`: such a mismatch is counted by reason.
  oracle.py fixture ORACLE SWALLOW OUT [--digest]
      What the host tests compare with (lib/swallow/tests/sema): SWALLOW's facts, only
      written if they are swiftc's. --digest: a count and a hash for each file.

Everything comes from two dumps: `-dump-ast -dump-ast-format json` for declarations
and `-debug-generic-signatures` for conformances with their witnesses. Both are
gone when the script ends, except the facts.
"""
import collections, json, os, re, shutil, subprocess, sys, tempfile

def toolchain():
    """The pinned toolchain's programs, with a slash behind: where macOS has it, or else that of the swiftc on PATH."""
    pinned = os.path.expanduser('~/Library/Developer/Toolchains/swift-DEVELOPMENT-SNAPSHOT-2026-11-01-a.xctoolchain/usr/bin/')
    if os.path.isdir(pinned): return pinned
    info = subprocess.run(['swiftc', '-print-target-info'], capture_output=True, text=True, check=True).stdout
    return os.path.normpath(os.path.join(json.loads(info)['paths']['runtimeResourcePath'], '../../bin')) + '/'
TOOLCHAIN = toolchain()
FEATURES = ['Embedded', 'Extern', 'SymbolLinkageMarkers']
STDLIB_FEATURES = '''Macros FreestandingMacros BitwiseCopyable ValueGenerics AddressableParameters
AddressableTypes AllowUnsafeAttribute SuppressedAssociatedTypesWithDefaults Reparenting Lifetimes
BorrowAndMutateAccessors BorrowInout RawLayout'''.split()
STDLIB_CONDITIONS = ['SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', 'SWIFT_STDLIB_HAS_STDIN']

# --- running swiftc ---------------------------------------------------------------

def flags(module, stdlib, extra, paths):
    out = ['-target', 'x86_64-unknown-none-elf', '-module-name', module, '-swift-version', '5']
    for f in FEATURES + (STDLIB_FEATURES if stdlib else []): out += ['-enable-experimental-feature', f]
    if stdlib:
        out += ['-parse-stdlib', '-enable-builtin-module']
        for c in STDLIB_CONDITIONS: out += ['-D', c]
    if not any(p.endswith('main.swift') for p in paths): out += ['-parse-as-library']
    return out + extra

def run(args, **kw):
    r = subprocess.run([TOOLCHAIN + 'swift-frontend'] + args, capture_output=True, text=True, errors='replace', **kw)
    return r

def demangle(names):
    """The compact demangling of each name, or None where swift-demangle itself fails."""
    out, rest = {}, sorted(set(names))
    while rest:
        r = subprocess.run([TOOLCHAIN + 'swift-demangle', '-compact'], input='\n'.join(rest) + '\n', capture_output=True, text=True)
        lines = r.stdout.split('\n')[:-1]
        out.update(zip(rest, lines))
        if r.returncode == 0: break
        out[rest[len(lines)]] = None
        rest = rest[len(lines) + 1:]
    return out

# --- types as text ----------------------------------------------------------------

def balanced(s, i):
    """The end of the bracket that opens at i."""
    depth = 0
    while i < len(s):
        c = s[i]
        if c in '(<[': depth += 1
        elif c in ')]' or (c == '>' and s[i - 1] != '-'):
            depth -= 1
            if depth == 0: return i + 1
        i += 1
    return i

def balance(s): return sum(c in '(<[' for c in s) - sum(c in ')]' or (c == '>' and s[i - 1:i] != '-') for i, c in enumerate(s))

THROWS = re.compile(r'\bthrows$')
def arrow(s, n, rest=False):
    """What is before the nth `->` of a curried function type, or all of the rest from there."""
    depth = start = 0
    for i, c in enumerate(s):
        if c in '(<[': depth += 1
        elif c in ')]' or (c == '>' and s[i - 1:i] != '-'): depth -= 1
        elif depth == 0 and s.startswith(' -> ', i):
            if n == 0: return s[start:i]
            n -= 1; start = i + 4
            if rest and n == 0: return s[start:]
    return ''

def split(s):
    out, depth, start = [], 0, 0
    for i, c in enumerate(s):
        if c in '(<[': depth += 1
        elif c in ')]' or (c == '>' and s[i - 1:i] != '-'): depth -= 1
        elif c == ',' and depth == 0: out.append(s[start:i]); start = i + 2
    return out + [s[start:]] if s else out

MEMBER = re.compile(r'(?<![\w.])((?:[A-Z]\d*|Self))((?:\.\w+)+)')

# Types declared in functions, as demangled and as Swallow names them.
LOCALS = {}

def normal(s, modules=('Swift',)):
    if ' in ' in s:
        for name in sorted(LOCALS, key=len, reverse=True): s = s.replace(name, LOCALS[name])
    s = re.sub(r'\(extension in \w+\):', '', s).replace('__C.', 'SwiftShims.')
    while True:
        i = s.find('< where ')
        if i < 0: break
        s = s[:i] + s[balanced(s, i):]
    s = re.sub(r'(?<!\w)_: ', '', s)
    # A local type of a function that a variable's initial value calls first: the same name.
    s = s.replace('variable initialization expression of ', '')
    s = re.sub(r'<<opaque return type of (?:static )?([\w.]+)(?:(?!>>\.\d).)*>>(?=\.\d)', r'<<opaque return type of \1>>', s)
    # `(<<...>>.0).Type` where a parameter's type has them, `<<...>>.0.Type` elsewhere.
    s = re.sub(r'\((<<opaque return type of [\w.]+>>\.\d+(?:\.\w+)*)\)(?=[.?])', r'\1', s)
    # The protocol in the name of an associated type of it.
    while True:
        t = re.sub(r'(>>\.\d+(?:\.\w+)*?)\.(?:Swift|main)\.\w+\.(?=\w)', r'\1.', s)
        if t == s: break
        s = t
    s = re.sub(r'\(([^\s()]+) in _[0-9A-F]+\)', r'\1', s)
    def member(m):
        parts, out = m.group(2).split('.')[1:], m.group(1)
        i = 0
        while i < len(parts):
            # `A.Swift.Sequence.Element` where more than one protocol could have it.
            if parts[i] in modules and i + 2 < len(parts): i += 2
            out += '.' + parts[i]
            i += 1
        return out
    s = MEMBER.sub(member, s)
    # `[A : B].Index` is `Swift.Dictionary<A, B>.Index`.
    for name, close in (('Array', '].'), ('Dictionary', '].')):
        at = 0
        while (i := s.find(close, at)) >= 0:
            if s.startswith(']...', i): at = i + 1; continue  # a variadic parameter's array
            depth, start = 0, i
            while True:
                if s[start] == ']': depth += 1
                elif s[start] == '[': depth -= 1
                if depth == 0: break
                start -= 1
            inner = s[start + 1:i]
            split = next((k for k in range(len(inner)) if inner.startswith(' : ', k) and balance(inner[:k]) == 0), None)
            if (split is None) == (name == 'Array'):
                s = s[:start] + 'Swift.%s<%s>' % (name, inner if split is None else inner[:split] + ', ' + inner[split + 3:]) + s[i + 1:]
                at = 0
            else: at = i + 1
    return s

class Texts:
    def __init__(self, modules): self.names, self.modules, self.done = set(), modules, None
    def add(self, mangled): self.names.add(mangled)
    def finish(self): self.done = demangle(self.names)
    def type(self, mangled):
        if not mangled: return ''
        s = self.done.get(mangled)
        return '?' if s is None else normal(s, self.modules)
    def usr(self, usr): return self.type('$s' + usr[2:]) if usr.startswith('s:') else usr

# --- the AST ----------------------------------------------------------------------

KINDS = {'struct_decl': 'struct', 'class_decl': 'class', 'enum_decl': 'enum', 'protocol': 'protocol', 'extension_decl': 'extension',
         'typealias': 'typealias', 'associated_type_decl': 'associatedtype', 'func_decl': 'func', 'constructor_decl': 'init',
         'destructor_decl': 'deinit', 'var_decl': 'var', 'subscript_decl': 'subscript', 'enum_element_decl': 'case'}
ACCESSORS = ['get', 'set', '_read', '_modify', 'willSet', 'didSet', 'unsafeAddress', 'unsafeMutableAddress', 'borrow', 'mutate', 'init', 'yielding_borrow', 'yielding_mutate']

def strings(x, texts):
    """Collects every mangled name in a tree. Bodies are not in it."""
    stack = [x]
    while stack:
        x = stack.pop()
        if isinstance(x, dict):
            for k, v in x.items():
                if k == 'body': continue
                if isinstance(v, str):
                    if v.startswith('$e'): texts.add(v)
                    elif v.startswith('s:') and k in ('protocol', 'decl', 'usr'): texts.add('$s' + v[2:])
                else: stack.append(v)
        elif isinstance(x, list): stack += x

def full_name(n):
    if not n: return ''
    b = n.get('base_name', {})
    base = b.get('special') or b.get('name', '')
    return base, n.get('args')

class AST:
    def __init__(self, texts, emit):
        self.t, self.emit, self.source, self.usrs, self.contexts, self.overrides, self.aliases = texts, emit, b'', {}, {}, [], {}

    def requirement(self, r):
        subject = self.t.type(r['first_type'])
        k = r['kind']
        if k == 'conforms_to': return subject + ': ' + self.t.usr(r['protocol'])
        if k == 'same_type': return subject + ' == ' + self.t.type(r['second_type'])
        if k == 'has_layout': return subject + ': ' + ('AnyObject' if 'AnyObject' in r['layout'] or r['layout'] in ('C', '_NativeClass') else r['layout'])
        return subject + ': ' + self.t.type(r['second_type'])

    def nominal(self, s):
        """A nominal type's name from its type."""
        s = self.aliases.get(s.split('<')[0], s)
        if s.startswith('['): s = 'Swift.Dictionary' if ' : ' in s else 'Swift.Array'
        elif s.endswith('?'): s = 'Swift.Optional'
        s = re.sub(r'^any ', '', s)
        while '<' in s: i = s.index('<'); s = s[:i] + s[balanced(s, i):]
        return s

    def param(self, p, type=None):
        out = ''
        if p.get('inout'): out += 'inout '
        if p.get('consuming'): out += 'consuming '
        elif p.get('__owned') or p.get('owned'): out += '__owned '
        if p.get('borrowing'): out += 'borrowing '
        elif p.get('__shared') or p.get('shared'): out += '__shared '
        if p.get('autoclosure'): out += '@autoclosure '
        if p.get('nonEphemeral'): out += '@_nonEphemeral '
        # A variadic parameter's own type is the array.
        if type is None: type = self.t.type(p.get('interface_type'))
        if p.get('variadic') and not type.endswith('...'): type = (type[1:-1] if type.startswith('[') else type) + '...'
        return (p.get('apiName') or '_') + ': ' + out + type + (' = ' if 'default_arg' in p else '')

    def params(self, d):
        """A parameter's own type isn't canonical: the one in the function's type is."""
        list = d.get('params', {}).get('params', [])
        part = arrow(self.t.type(d.get('interface_type')) + ' -> ', 1 if 'implicit_self_decl' in d else 0)
        types = split(part[1:balanced(part, 0) - 1]) if '(' in part else []
        return '(' + ', '.join(self.param(p, re.sub(r'^((inout|__owned|__shared|@autoclosure|sending|isolated) )+', '', types[i][len(p.get('apiName') or '') + 2:] if types[i].startswith((p.get('apiName') or '-') + ': ') else types[i]) if len(types) == len(list) else None)
                               for i, p in enumerate(list)) + ')'

    def decl(self, d, path):
        kind = KINDS.get(d.get('_kind'))
        if not kind or d.get('implicit') or 'range' not in d or not d['range']: return
        start = d['range']['start']
        if kind in ('func', 'subscript'):  # `static` before it counts as part of the range
            start = re.compile(rb'\b%s\b' % kind.encode()).search(self.source, start).start()
        key = '%s:%d %s' % (path, start, kind)
        if 'usr' in d: self.usrs[d['usr']] = key.rsplit(' ', 1)[0]
        if kind in ('struct', 'class', 'enum', 'extension', 'protocol'):
            self.contexts[path, self.source.count(b'\n', 0, start) + 1, kind] = key
            if kind in ('struct', 'class', 'enum'):
                self.contexts[path, plain_name(re.sub(r'\.Type$', '', self.t.type(d.get('interface_type'))), self.module)] = key
        for o in d.get('override', []): self.overrides.append((key, o))
        def fact(field, value): self.emit('%s\t%s\t%s' % (key, field, value))
        base, args = full_name(d.get('name'))if d.get('name') else ('', None)
        name = base
        if kind in ('func', 'init', 'subscript') or (kind == 'case' and args is not None):
            name += '(' + ''.join((a or '_') + ':' for a in args or []) + ')'
        if kind != 'extension':
            fact('name', name)
            fact('access', d.get('access', ''))
        if kind == 'extension': fact('extends', self.nominal(self.t.type(d['extended_type'])))
        g = d.get('generic_signature')
        if g and kind not in ('protocol', 'extension'):
            reqs = [self.requirement(r) for r in g.get('generic_reqs', [])]
            fact('signature', '<' + ', '.join(self.t.type(p) for p in g['generic_params']) + (' where ' + ', '.join(reqs) if reqs else '') + '>')
        inherits = d.get('inherits', {})
        for c in inherits.get('conformances', []):
            if c['_kind'] == 'normal_conformance': fact('conforms ' + self.t.usr(c['protocol']), c['source_kind'])
        if inherits.get('superclass_type'): fact('superclass', self.t.type(inherits['superclass_type']))
        if inherits.get('raw_type'): fact('raw', self.t.type(inherits['raw_type']))
        if kind == 'protocol':
            fact('requirements', ', '.join(self.requirement(r) for r in d['requirement_signature'].get('requirements', [])))
        elif kind == 'typealias': fact('type', self.t.type(d['type']))
        elif kind == 'associatedtype':
            if d.get('default'): fact('default', self.t.type(d['default']))
        elif kind in ('func', 'init', 'deinit'): self.function(d, kind, fact)
        elif kind in ('var', 'subscript'):
            fact('type', self.t.type(d.get('interface_type')))
            fact('storage', (d.get('readImpl', '') + ' ' + d.get('writeImpl', '')).strip())
            fact('flags', ' '.join(f for f in ('static', 'let') if d.get(f)))
            for a in d.get('accessors', []):
                if a.get('implicit') or 'range' not in a: continue
                k = next((x for x in ACCESSORS if a.get(x)), None)
                if not k: continue
                akey = '%s:%d %s' % (path, a['range']['start'], k)
                def afact(field, value, akey=akey): self.emit('%s\t%s\t%s' % (akey, field, value))
                afact('name', name)
                afact('access', a.get('access', ''))
                self.function(a, 'accessor', afact)
        elif kind == 'case': fact('type', self.case(d))
        members = d.get('members', [])
        made = []
        for m in members:
            if m.get('_kind') == 'constructor_decl' and m.get('implicit') and kind in ('struct', 'class'):
                made.append(('(' + ', '.join((p.get('apiName') or '_') + ': ' + self.t.type(p.get('interface_type')) + (' = ' if 'default_arg' in p else '') for p in m.get('params', {}).get('params', [])) + ') ') + m.get('access', ''))
        for m in made: fact('init', m)
        for m in members: self.member(m, path)

    def member(self, m, path):
        # A `case` is in the list both as a whole and element by element.
        if m.get('_kind') != 'enum_case_decl': self.decl(m, path)

    def case(self, d):
        type = self.t.type(d['interface_type'])
        # (Self.Type) -> (payload) -> Self
        i = type.find('.Type) -> ')
        return type[i + 10:] if i >= 0 else type

    def function(self, d, kind, fact):
        g = d.get('generic_signature')
        if kind == 'accessor' and g:
            reqs = [self.requirement(r) for r in g.get('generic_reqs', [])]
            fact('signature', '<' + ', '.join(self.t.type(p) for p in g['generic_params']) + (' where ' + ', '.join(reqs) if reqs else '') + '>')
        # A coroutine's type has what it yields instead.
        if not any(d.get(k) for k in ('_read', '_modify', 'yielding_borrow', 'yielding_mutate')): fact('params', self.params(d))
        # `throws` without a type is only in the function type.
        thrown = self.t.type(d.get('thrown_type'))
        if not thrown and THROWS.search(arrow(self.t.type(d.get('interface_type')), 1 if 'implicit_self_decl' in d else 0)): thrown = 'Swift.Error'
        if kind == 'func':
            # `result` isn't canonical, the function's type is.
            whole, member = self.t.type(d.get('interface_type')), 'implicit_self_decl' in d
            fact('result', arrow(whole, 2 if member else 1, rest=True))
        if any(a['_kind'] == 'rethrows_attr' for a in d.get('attrs', [])): fact('throws', 'rethrows')
        else: fact('throws', thrown)
        out = [f for f in ('static', 'failable') if d.get(f)]
        me = d.get('implicit_self_decl', {})
        if not d.get('static') and kind != 'deinit':
            if me.get('inout'): out.append('inout-self')
            if me.get('consuming') or me.get('__owned') or me.get('owned'): out.append('owned-self')
            if me.get('borrowing') or me.get('__shared') or me.get('shared'): out.append('shared-self')
        fact('flags', ' '.join(out))

# --- conformances with witnesses --------------------------------------------------

CONTEXT = re.compile(r'0x[0-9a-f]+ (Struct|Class|Enum|Extension|Protocol)Decl line=(\d+) (?:name|base)=(\S+)')

def desugar(s):
    """`[A]`, `[A : B]` and `A?` in full: this output has some types one way, some the other."""
    while m := re.search(r'\[([^\[\]]*)\]', s):
        inner = m.group(1)
        cut = next((i for i in range(len(inner)) if inner.startswith(' : ', i) and balance(inner[:i]) == 0), None)
        s = s[:m.start()] + ('Array<%s>' % inner if cut is None else 'Dictionary<%s, %s>' % (inner[:cut], inner[cut + 3:])) + s[m.end():]
    while (i := s.find('?')) >= 0:
        start, depth = i, 0
        while start > 0:
            c = s[start - 1]
            if c in ')>' : depth += 1
            elif c in '(<':
                if depth == 0: break
                depth -= 1
            elif depth == 0 and c in ', ': break
            start -= 1
        s = s[:start] + 'Optional<%s>' % s[start:i] + s[i + 1:]
    return s

def plain_name(s, module):
    """`Dictionary<A, B>.Keys` -> `Dictionary.Keys`, without the module."""
    out, depth = '', 0
    for c in s:
        if c == '<': depth += 1
        elif c == '>': depth -= 1
        elif depth == 0: out += c
    return re.sub(r'^(%s|Swift)\.' % module, '', out)

def elsewhere(name, module):
    """A witness without a place is derived, or from a module that isn't source here."""
    m = re.match(r'(\w+)\.(?:\(file\)\.)?(.*)', name)
    return 'derived' if not m or m.group(1) == module else m.group(1) + ': ' + m.group(2).replace(' extension.', '.')

def conformances(text, keys, emit, module):
    """The normal conformances that -debug-generic-signatures prints, each after the
    context it was declared in: associated types and which declaration witnesses what."""
    path = context = proto = None
    for line in text:
        if line.startswith('0x'): path = context = proto = None
        elif 'FileUnit file="' in line: path = line.split('file="')[1].split('"')[0]
        elif path and re.search(r'0x[0-9a-f]+ (Struct|Class|Enum)Decl name=', line): context = (path, None)
        elif path and (m := CONTEXT.search(line)): context = (path, int(m.group(2)), m.group(1).lower())
        elif line.startswith('(') or line.startswith('Generic signature'):
            m = re.match(r'\(normal_conformance type="([^"]*)" protocol="([^"]*)"', line)
            # Some of the nominal types are printed without their line.
            if m and context and context[1] is None: context = (path, plain_name(m.group(1), module))
            proto = m.group(2).split('.')[-1] if m and context in keys else None
        elif proto and line.startswith('  ('):
            m = re.match(r'  \(assoc_type req="([^"]*)" type="([^"]*)"', line)
            # `any P` here, and `P` in a demangled name: the same type, so without the `any`.
            if m: emit('%s\ttype %s.%s\t%s' % (keys[context], proto, m.group(1), re.sub(r'\bany (?=\w)', '', desugar(m.group(2)))))
            m = re.match(r'  \(value req="([^"]*)" witness="([^"]*)"', line)
            if m:
                place = m.group(2).rsplit('@', 1)
                emit('%s\twitness %s.%s\t%s' % (keys[context], proto, m.group(1), place[1] if len(place) == 2 else elsewhere(m.group(2), module)))

# --- commands ---------------------------------------------------------------------

def files_of(args):
    out = []
    for a in args: out += open(a[1:]).read().split() if a.startswith('@') else [a]
    return out

def facts(argv):
    out, rest, stdlib, module, extra = argv[0], [], False, 'main', []
    it = iter(argv[1:])
    for a in it:
        if a == '--stdlib': stdlib, module = True, 'Swift'
        elif a == '--module': module = next(it)
        elif a.startswith('--flag='): extra.append(a[7:])
        else: rest.append(a)
    paths = files_of(rest)
    d = tempfile.mkdtemp(prefix='oracle')
    try:
        list_path = d + '/out.list'
        args = flags(module, stdlib, extra, paths) + ['-dump-ast', '-dump-ast-format', 'json', '-experimental-skip-all-function-bodies', '-output-filelist', list_path]
        with open(list_path, 'w') as f:
            for i, p in enumerate(paths): f.write('%s/%d.json\n' % (d, i)); args += ['-primary-file', p]
        r = run(args)
        errors = [l for l in r.stderr.split('\n') if re.match(r'\S+:\d+:\d+: error: |error: ', l)]
        if errors: print('swiftc: %d errors\n%s' % (len(errors), '\n'.join(errors[:10])), file=sys.stderr)
        texts = Texts(('Swift', module))
        # One at a time: all of our compiler's together would be many GB.
        def trees():
            for i, p in enumerate(paths):
                with open('%s/%d.json' % (d, i)) as f: yield p, json.load(f)
        for p, t in trees(): strings(t, texts)
        texts.finish()
        with open(out, 'w') as f:
            ast = AST(texts, lambda line: f.write(line + '\n'))
            ast.module = module
            for p, t in trees():
                ast.source = open(p, 'rb').read()
                for item in t.get('items', []):
                    # `extension A` where `typealias A<T: P> = B<T>` is one of B.
                    if item.get('_kind') == 'typealias' and item.get('generic_signature'):
                        ast.aliases[module + '.' + item['name']['base_name']['name']] = ast.t.type(item['type'])
            for p, t in trees():
                ast.source = open(p, 'rb').read()
                for item in t.get('items', []): ast.member(item, p)
            for key, usr in ast.overrides:
                if usr in ast.usrs: ast.emit('%s\toverrides\t%s' % (key, ast.usrs[usr]))
            r = run(flags(module, stdlib, extra, paths) + ['-typecheck', '-suppress-warnings', '-debug-generic-signatures'] + paths)
            conformances(r.stderr.split('\n'), ast.contexts, ast.emit, module)
        bad = sum(v is None for v in texts.done.values())
        print('%d files, %d mangled names, %d that swift-demangle can\'t read' % (len(paths), len(texts.names), bad))
    finally: shutil.rmtree(d)

def load(path):
    out = collections.OrderedDict()
    for line in open(path):
        key, field, value = line.rstrip('\n').split('\t', 2)
        out.setdefault((key, field), []).append(value)
    return out

def diff(argv):
    show, only, allow, rest = 8, None, [], []
    it = iter(argv)
    for a in it:
        if a == '--field': only = next(it)
        elif a == '--show': show = int(next(it))
        elif a == '--allow': allow = [re.fullmatch(r'(\w+)\t(.*)\t([^\t]*)', l.rstrip('\n')).groups() for l in open(next(it)) if l.strip() and not l.startswith('#')]
        else: rest.append(a)
    oracle, mine = load(rest[0]), load(rest[1])
    same, bad, unread, allowed = collections.Counter(), collections.defaultdict(list), collections.Counter(), collections.Counter()
    for k in list(oracle) + [k for k in mine if k not in oracle]:
        field = k[1].split(' ')[0]
        if only and field != only: continue
        a, b = sorted(oracle.get(k, [])), sorted(mine.get(k, []))
        if any(x == '?' or '<?>' in x for x in a) or any('?' == x for x in b): unread[field] += 1; continue
        if a == b: same[field] += 1; continue
        line = '%s\t%s\n    swiftc:  %s\n    swallow: %s' % (k[0], k[1], ' | '.join(a) or '-', ' | '.join(b) or '-')
        for f, pattern, reason in allow:
            if f == field and re.search(pattern, line): allowed[f + ': ' + reason] += 1; break
        else: bad[field].append(line)
    for f in sorted(set(same) | set(bad)):
        print('%-16s %6d same %5d different%s' % (f, same[f], len(bad[f]), ' %5d unreadable' % unread[f] if unread[f] else ''))
    for r, n in allowed.items(): print('allowed: %5d %s' % (n, r))
    for f in sorted(bad):
        if show and bad[f]: print('\n== ' + f)
        for line in bad[f][:show]: print(line)
    total = sum(len(v) for v in bad.values())
    print('\n%d same, %d different' % (sum(same.values()), total))
    return 1 if total else 0

def fixture(argv):
    """What swallow says, once it is what swiftc says: whole for a small file, or a count
    and a hash for each file (the sum of its lines' FNV-1a, so without an order)."""
    oracle, mine, out = argv[:3]
    if diff([oracle, mine, '--show', '20', '--allow', os.path.dirname(os.path.abspath(__file__)) + '/allow.txt']): return 'not written: they differ'
    lines = open(mine).read().split('\n')[:-1]
    if '--digest' in argv:
        files = collections.OrderedDict()
        for l in lines:
            h = 0xcbf29ce484222325
            for b in l.encode(): h = (h ^ b) * 0x100000001b3 & (1 << 64) - 1
            f = files.setdefault(l.split(':')[0], [0, 0])
            f[0] += 1; f[1] = f[1] + h & (1 << 64) - 1
        lines = ['%s %d %016x' % (p, n, h) for p, (n, h) in files.items()]
    else: lines = [l.split(':', 1)[1] for l in lines]
    with open(out, 'w') as f: f.write('\n'.join(lines) + '\n')

if __name__ == '__main__':
    commands = {'facts': facts, 'diff': diff, 'fixture': fixture}
    if len(sys.argv) < 3 or sys.argv[1] not in commands: sys.exit(__doc__)
    sys.exit(commands[sys.argv[1]](sys.argv[2:]))
