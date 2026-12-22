#!/usr/bin/env python3
"""Patches vendor/swift-compiler-sources so that lib/nativesil can compile
Sources/{Basic,AST,SIL} as one Embedded Swift module (SELF_HOST_ROADMAP.md SH5).

  patch_compiler_sources.py               patch the vendored files in place
  patch_compiler_sources.py --check       only verify that everything is applied
  patch_compiler_sources.py --mechanical <src-dir> <out-dir> [more sources...]
      write a copy of another source dir (Sources/Optimizer) with only the
      mechanical rewrites applied (tools/swallow/check_optimizer.sh)

Idempotent. An edit whose old text and whose new text are both missing is an
error, so an upstream change can't silently drop a patch. The reason for each
edit is in vendor/swift-compiler-sources/PATCHES.md, by the tag given here.
"""
import os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from compiler_sources_edits import EDITS, RENAMES, Cut  # noqa: E402

ROOT = os.path.join(HERE, '..', '..', 'vendor', 'swift-compiler-sources', 'Sources')

# Protocols that upstream casts to at run time. Embedded Swift has no dynamic
# casts to protocols, so `x as? P` becomes the generated accessor `x.nsilAsP`
# (lib/nativesil/nsil_casts_generated.swift, by gen_nsil_casts.py).
CAST_PROTOCOLS = '''ForwardingInstruction ConversionInstruction OwnershipTransitionInstruction
ApplySite FullApplySite VerifiableInstruction UnaryInstruction StoringInstruction
SourceDestAddrInstruction VarDeclInstruction DebugVariableInstruction MetaInstruction
Deallocation LoadInstruction IndexingInstruction InitExistentialInstruction EnumInstruction
MarkDependenceInstruction CopyingInstruction Allocation ScopedInstruction
BeginBorrowInstruction AnyPackIndexInst ReturnInstruction MakeBorrowInstruction
Simplifiable OnoneSimplifiable LateOnoneSimplifiable
SingleValueForwardingInstruction'''.split()
PROTO = '(?:any )?(' + '|'.join(sorted(CAST_PROTOCOLS, key=len, reverse=True)) + r')\b'


def split_comment(line):
    """Code and trailing // comment (good enough: no // inside string literals here)."""
    i = line.find('//')
    return (line, '') if i < 0 else (line[:i], line[i:])


def code_lines(text, fn):
    out = []
    for line in text.split('\n'):
        code, comment = split_comment(line)
        out.append(fn(code) + comment)
    return '\n'.join(out)


def rewrite_case_let(text):
    """case let x as P [where cond]:  ->  case let x_ where x_.nsilAsP != nil [&& cond']:
                                              let x = x_.nsilAsP!"""
    pat = re.compile(r'^( *)case let (\w+) as ' + PROTO, re.M)
    pos = 0
    while True:
        m = pat.search(text, pos)
        if not m:
            return text
        ind, name, proto = m.groups()
        # The label ends at the first ':' outside parentheses, at the end of a line.
        i, depth = m.end(), 0
        while True:
            c = text[i]
            if c in '([{': depth += 1
            elif c in ')]}': depth -= 1
            elif c == ':' and depth == 0: break
            i += 1
        cond = text[m.end():i]
        rest = text[i + 1:]
        assert re.match(r'[ \t]*(//[^\n]*)?\n', rest), 'case label not at line end: ' + text[m.start():i + 40]
        get = f'{name}_.nsilAs{proto}'
        new = f'{ind}case let {name}_ where {get} != nil'
        w = re.match(r'\s*where\b', cond)
        if w:
            body = re.sub(r'(?<![\w.])' + name + r'(?!\w)', f'{get}!', cond[w.end():])
            assert ',' not in re.sub(r'\([^()]*\)', '', body), 'comma in case where: ' + cond
            new += cond[:w.start()] + cond[w.start():w.end()].replace('where', '&&') + ' (' + body.strip() + ')'
        else:
            assert not cond.strip(), 'unexpected case label: ' + cond
        nl = rest.index('\n')
        new += ':' + rest[:nl] + f'\n{ind}  let {name} = {get}!'
        text = text[:m.start()] + new + rest[nl:]
        pos = m.start() + len(new)


def mechanical(text, module):
    # [imports] One module: there is nothing to import.
    text = re.sub(r'^((?:@_exported )?import (?:AST|Basic|SIL|ASTBridging|BasicBridging|SILBridging|OptimizerBridging))$',
                  r'// \1', text, flags=re.M)
    # [type-names] AST.Type and SIL.Type (and the TypeArrays) can't both be `Type`.
    text = text.replace('AST.`Type`', 'ASTType')
    if module == 'AST':
        text = code_lines(text, lambda c: re.sub(r'(?<![.\w`])Type(?![\w`])', 'ASTType',
                                          re.sub(r'(?<![.\w])TypeArray\b', 'ASTTypeArray', c)))
    # [qualifiers] The modules are gone, so are their names as qualifiers.
    text = code_lines(text, lambda c: re.sub(r'(?<![.\w])(?:AST|SIL|Basic|ASTBridging|Optimizer)\.(?=[`\w])', '', c))
    # [swift-syntax-names] swift-syntax (same module, lib/swallow) owns these names.
    def names(c):
        c = re.sub(r'(?<![.\w])Identifier\b(?!\()', 'ASTIdentifier', c)
        c = re.sub(r'(?<![.\w])SourceRange\b', 'ASTSourceRange', c)
        return re.sub(r'(?<![.\w])Diagnostic(?=\W)(?!:)', 'SILDiagnostic', c)
    text = code_lines(text, names)
    # [any-context] Embedded Swift can't call a generic function with, or on, an
    # existential, and the sources do both all the time. A context fits into an
    # existential without boxing.
    text = code_lines(text, lambda c: re.sub(r'\bsome (Mutating)?Context\b', r'any \1Context', c))
    # [protocol-casts]
    text = re.sub(r'\bas(\??) \(SingleValueInstruction & ForwardingInstruction\)', r'as\1 SingleValueForwardingInstruction', text)
    text = rewrite_case_let(text)
    def casts(c):
        c = re.sub(r'\s+as\? ' + PROTO, r'.nsilAs\1', c)
        c = re.sub(r'\s+as! ' + PROTO, r'.nsilAs\1!', c)
        # `is P` as a pattern: after `case`, `,` or `(` with nothing before it.
        c = re.sub(r'((?:\bcase|^\s*|,|\()\s*)is ' + PROTO, r'\1NsilProtocolPattern.\2', c)
        return re.sub(r'\s+is ' + PROTO, r'.nsilAs\1 != nil', c)
    return code_lines(text, casts)


def apply_edits(path, text, check, errors, stats):
    for tag, old, new, count in EDITS.get(path, []):
        if isinstance(old, Cut):
            a = text.find(old.first)
            b = -1 if a < 0 else len(text) if old.before is None else text.find(old.before, a + len(old.first))
            old = text[a:b] if a >= 0 and b >= 0 else old.first + '<cut>'
        assert old not in new, f'{path}: [{tag}] would apply twice'
        n_old = text.count(old)
        if n_old == count:
            text = text.replace(old, new)
            stats['applied'] += 1
            if check:
                errors.append(f'{path}: [{tag}] not applied: {old[:60]!r}')
        elif n_old == 0 and new in text:
            stats['present'] += 1
        else:
            errors.append(f'{path}: [{tag}] matches {n_old} times, expected {count}: {old[:70]!r}')
    return text


def main():
    args = sys.argv[1:]
    if args[:1] == ['--mechanical']:
        src, out = args[1], args[2]
        for d, _, files in os.walk(src):
            for f in sorted(files):
                if f.endswith('.swift'):
                    p = os.path.join(d, f)
                    q = os.path.join(out, os.path.relpath(p, src))
                    os.makedirs(os.path.dirname(q), exist_ok=True)
                    with open(p) as h: t = h.read()
                    with open(q, 'w') as h: h.write(mechanical(t, 'Optimizer'))
        return
    check = args == ['--check']
    errors, stats = [], {'applied': 0, 'present': 0}
    for old, new in RENAMES:
        a, b = os.path.join(ROOT, old), os.path.join(ROOT, new)
        if os.path.exists(a):
            if check: errors.append(f'{old}: not renamed to {new}')
            else: os.replace(a, b)
        elif not os.path.exists(b):
            errors.append(f'{old}: missing')
    seen = set()
    for module in ('Basic', 'AST', 'SIL'):
        for d, _, files in os.walk(os.path.join(ROOT, module)):
            for f in sorted(files):
                if not f.endswith('.swift') or f == 'Registration.swift':
                    continue
                p = os.path.join(d, f)
                rel = os.path.relpath(p, ROOT)
                seen.add(rel)
                with open(p) as h: before = h.read()
                # Edits are written against the upstream text plus the
                # mechanical rewrites, which are themselves idempotent.
                text = mechanical(before, module)
                if text != before and check:
                    errors.append(f'{rel}: mechanical rewrites not applied')
                text = apply_edits(rel, text, check, errors, stats)
                assert mechanical(text, module) == text, f'{rel}: rewrites are not idempotent'
                if text != before and not check:
                    with open(p, 'w') as h: h.write(text)
    for path in EDITS:
        if path not in seen:
            errors.append(f'{path}: edited file is missing')
    if errors:
        print('patch_compiler_sources: FAILED\n  ' + '\n  '.join(errors), file=sys.stderr)
        sys.exit(1)
    print(f"patch_compiler_sources: {stats['applied']} edits applied, {stats['present']} already there")


if __name__ == '__main__':
    main()
