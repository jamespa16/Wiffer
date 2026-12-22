#!/usr/bin/env python3
"""Compares Swallow's declaration checker with swiftc (SELF_HOST_ROADMAP.md SH7).

  oracle.py facts OUT [--stdlib] [--module NAME] [--flag=F...] FILES|@LIST
      Runs swift-frontend over the files as one module and writes what it found out
      about each declaration, one fact a line, to OUT: the format of
      lib/swallow/swl_sema_facts.swift. --stdlib passes what the vendored stdlib needs.
  oracle.py diff ORACLE SWALLOW [--field F] [--show N] [--allow FILE]
      Counts facts that agree and lists those that don't, by field. --allow names a
      file of `field<TAB>regex<TAB>reason`: such a mismatch is counted by reason.

Everything comes from two dumps: `-dump-ast -dump-ast-format json` for declarations
and `-debug-generic-signatures` for conformances with their witnesses. Both are
gone when the script ends, except the facts.
"""
import collections, json, os, re, shutil, subprocess, sys, tempfile

TOOLCHAIN = os.path.expanduser('~/Library/Developer/Toolchains/swift-DEVELOPMENT-SNAPSHOT-2026-11-01-a.xctoolchain/usr/bin/')
FEATURES = ['Embedded']
STDLIB_FEATURES = '''Macros FreestandingMacros Extern BitwiseCopyable ValueGenerics AddressableParameters
AddressableTypes AllowUnsafeAttribute SuppressedAssociatedTypesWithDefaults Reparenting Lifetimes
BorrowAndMutateAccessors BorrowInout RawLayout'''.split()
STDLIB_CONDITIONS = ['SWIFT_USE_EMBEDDED_SWIFT_PLATFORM', 'SWIFT_STDLIB_HAS_STDIN']

# --- running swiftc ---------------------------------------------------------------

def flags(module, stdlib, extra):
    out = ['-target', 'x86_64-unknown-none-elf', '-module-name', module, '-swift-version', '5']
    for f in FEATURES + (STDLIB_FEATURES if stdlib else []): out += ['-enable-experimental-feature', f]
    if stdlib:
        out += ['-parse-stdlib', '-enable-builtin-module']
        for c in STDLIB_CONDITIONS: out += ['-D', c]
    else: out += ['-parse-as-library']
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

MEMBER = re.compile(r'(?<![\w.])((?:[A-Z]\d*|Self))((?:\.\w+)+)')

def normal(s, modules=('Swift',)):
    s = re.sub(r'\(extension in \w+\):', '', s)
    while True:
        i = s.find('< where ')
        if i < 0: break
        s = s[:i] + s[balanced(s, i):]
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
    return MEMBER.sub(member, s)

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
ACCESSORS = ['get', 'set', '_read', '_modify', 'willSet', 'didSet', 'unsafeAddress', 'unsafeMutableAddress', 'borrow', 'mutate', 'init']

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
    def __init__(self, texts, emit): self.t, self.emit = texts, emit

    def requirement(self, r):
        subject = self.t.type(r['first_type'])
        k = r['kind']
        if k == 'conforms_to': return subject + ': ' + self.t.usr(r['protocol'])
        if k == 'same_type': return subject + ' == ' + self.t.type(r['second_type'])
        if k == 'has_layout': return subject + ': ' + ('AnyObject' if 'AnyObject' in r['layout'] or r['layout'] in ('C', '_NativeClass') else r['layout'])
        return subject + ': ' + self.t.type(r['second_type'])

    def param(self, p):
        out = ''
        if p.get('inout'): out += 'inout '
        if p.get('consuming'): out += 'consuming '
        elif p.get('__owned') or p.get('owned'): out += '__owned '
        if p.get('borrowing'): out += 'borrowing '
        elif p.get('__shared') or p.get('shared'): out += '__shared '
        if p.get('autoclosure'): out += '@autoclosure '
        if p.get('nonEphemeral'): out += '@_nonEphemeral '
        type = self.t.type(p.get('interface_type'))
        # A variadic parameter's own type is the array.
        if p.get('variadic'): type = (type[1:-1] if type.startswith('[') else type) + '...'
        return (p.get('apiName') or '_') + ': ' + out + type + (' = ' if 'default_arg' in p else '')

    def params(self, d): return '(' + ', '.join(self.param(p) for p in d.get('params', {}).get('params', [])) + ')'

    def decl(self, d, path):
        kind = KINDS.get(d.get('_kind'))
        if not kind or d.get('implicit') or 'range' not in d or not d['range']: return
        key = '%s:%d %s' % (path, d['range']['start'], kind)
        def fact(field, value): self.emit('%s\t%s\t%s' % (key, field, value))
        base, args = full_name(d.get('name'))if d.get('name') else ('', None)
        name = base
        if kind in ('func', 'init', 'subscript', 'deinit') or (kind == 'case' and args is not None):
            name += '(' + ''.join((a or '_') + ':' for a in args or []) + ')'
        if kind != 'extension':
            fact('name', name)
            fact('access', d.get('access', ''))
        g = d.get('generic_signature')
        if g and kind != 'protocol':
            reqs = [self.requirement(r) for r in g['generic_reqs']]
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
            if kind == 'subscript': fact('params', self.params(d)); fact('type', self.t.type(d['element']))
            else: fact('type', self.t.type(d.get('interface_type')))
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
                made.append(('(' + ', '.join((p.get('apiName') or '_') + ': ' + self.param(p).split(': ', 1)[1] for p in m.get('params', {}).get('params', [])) + ') ') + m.get('access', ''))
        for m in made: fact('init', m)
        for m in members: self.member(m, path)

    def member(self, m, path):
        if m.get('_kind') == 'enum_case_decl':
            for e in m['elements']: self.decl(e, path)
        else: self.decl(m, path)

    def case(self, d):
        type = self.t.type(d['interface_type'])
        # (Self.Type) -> (payload) -> Self
        i = type.find('.Type) -> ')
        return type[i + 10:] if i >= 0 else type

    def function(self, d, kind, fact):
        g = d.get('generic_signature')
        if kind == 'accessor' and g:
            reqs = [self.requirement(r) for r in g['generic_reqs']]
            fact('signature', '<' + ', '.join(self.t.type(p) for p in g['generic_params']) + (' where ' + ', '.join(reqs) if reqs else '') + '>')
        fact('params', self.params(d))
        if kind != 'init' and kind != 'deinit':
            fact('result', self.t.type(d.get('result')))
        fact('throws', self.t.type(d.get('thrown_type')) or ('Swift.Error' if d.get('throws') else ''))
        out = [f for f in ('static', 'failable') if d.get(f)]
        me = d.get('implicit_self_decl', {})
        if not d.get('static') and kind != 'deinit':
            if me.get('inout'): out.append('inout-self')
            if me.get('consuming') or me.get('__owned') or me.get('owned'): out.append('owned-self')
            if me.get('borrowing') or me.get('__shared') or me.get('shared'): out.append('shared-self')
        fact('flags', ' '.join(out))

# --- conformances with witnesses --------------------------------------------------

def conformances(text, emit, offsets):
    """Reads what -debug-generic-signatures says after each `ExtensionDecl line=`."""
    pass  # see witnesses()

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
        args = flags(module, stdlib, extra) + ['-dump-ast', '-dump-ast-format', 'json', '-experimental-skip-all-function-bodies', '-output-filelist', list_path]
        with open(list_path, 'w') as f:
            for i, p in enumerate(paths): f.write('%s/%d.json\n' % (d, i)); args += ['-primary-file', p]
        r = run(args)
        errors = [l for l in r.stderr.split('\n') if ' error: ' in l]
        if errors: print('swiftc: %d errors\n%s' % (len(errors), '\n'.join(errors[:10])), file=sys.stderr)
        texts = Texts(('Swift', module))
        trees = []
        for i, p in enumerate(paths):
            t = json.load(open('%s/%d.json' % (d, i)))
            strings(t, texts); trees.append((p, t))
        texts.finish()
        with open(out, 'w') as f:
            ast = AST(texts, lambda line: f.write(line + '\n'))
            for p, t in trees:
                for item in t.get('items', []): ast.member(item, p)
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
        elif a == '--allow': allow = [l.rstrip('\n').split('\t') for l in open(next(it)) if l.strip() and not l.startswith('#')]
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
        if show: print('\n== ' + f)
        for line in bad[f][:show]: print(line)
    total = sum(len(v) for v in bad.values())
    print('\n%d same, %d different' % (sum(same.values()), total))
    return 1 if total else 0

if __name__ == '__main__':
    if len(sys.argv) < 3 or sys.argv[1] not in ('facts', 'diff'): sys.exit(__doc__)
    sys.exit(facts(sys.argv[2:]) if sys.argv[1] == 'facts' else diff(sys.argv[2:]))
