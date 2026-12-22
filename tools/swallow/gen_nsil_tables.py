#!/usr/bin/env python3
"""Generates lib/nativesil/nsil_tables_generated.swift: the instruction kinds and
builtins, with their memory effects and ownership rules, from the C++ compiler's
own tables (vendor/swift-compiler-sources/{include,lib}, see SOURCE).

  gen_nsil_tables.py            write the file
  gen_nsil_tables.py --check    fail if the checked-in file is out of date

Rules which are code rather than a table row in upstream are marked `special`
here and written by hand in lib/nativesil/nsil_rules.swift; a kind that has
neither is an error. Needs `cc` for the preprocessor.
"""
import os, re, subprocess, sys, tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
V = os.path.join(ROOT, 'vendor/swift-compiler-sources')
OUT = os.path.join(ROOT, 'lib/nativesil/nsil_tables_generated.swift')


def preprocess(text):
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, 'x.c')
        with open(p, 'w') as f: f.write(text)
        return subprocess.run(['cc', '-E', '-P', '-I', os.path.join(V, 'include'), p],
                              check=True, capture_output=True, text=True).stdout


def rows(text):
    return [[x.strip() for x in m.split('|')] for m in re.findall(r'@@(.*?)@@', text, re.S)]


def lower(cls):
    if cls.startswith('COM'): return 'com' + cls[3:]
    return cls[0].lower() + cls[1:]


# --- instruction kinds -------------------------------------------------------
def row(cat): return f'(ID, NAME, PARENT, MEM, REL) @@ID|NAME|PARENT|MEM|REL|{cat}@@'
INSTS = rows(preprocess(f'''
#define SINGLE_VALUE_INST{row('single')}
#define MULTIPLE_VALUE_INST{row('multiple')}
#define NON_VALUE_INST{row('none')}
#define TERMINATOR{row('term')}
#define NODE(ID, PARENT)
#include "swift/SIL/SILNodes.def"
'''))
assert len(INSTS) > 200, len(INSTS)
KINDS = [r[0] for r in INSTS]

# --- builtins ----------------------------------------------------------------
BUILTINS = rows(preprocess('''
#define BUILTIN(Id, Name, Attrs) @@Id|Name|Attrs|misc@@
#define BUILTIN_SIL_OPERATION(Id, Name, Cat) @@Id|Name|""|sil@@
#include "swift/AST/Builtins.def"
'''))
BUILTINS = [[r[0], re.sub(r'"\s*"', '', r[1]).strip('"'), r[2].strip('"'), r[3]] for r in BUILTINS]
BIDS = [b[0] for b in BUILTINS]
assert len(set(BIDS)) == len(BIDS) > 200


def source(p):
    with open(os.path.join(V, p)) as f: return f.read()


def macro_rows(text, macro, skip_defines=True):
    if skip_defines:  # rows inside a #define are the reference storage ones, below
        text = re.sub(r'#define(?:[^\n]*\\\n)*[^\n]*\n', '\n', text)
    return re.findall(r'^' + macro + r'\((\w+),\s*(\w+)\)', text, re.M)


def fill(table, pairs, suffix='Inst'):
    for rule, name in pairs:
        k = name + suffix
        assert k not in table, k
        table[k] = rule


# Result ownership (lib/SIL/IR/ValueOwnership.cpp).
vo = source('lib/SIL/IR/ValueOwnership.cpp')
VALUE = {}
fill(VALUE, [(o.lower(), n) for o, n in macro_rows(vo, 'CONSTANT_OWNERSHIP_INST')])
fill(VALUE, [(o.lower() + 'OrNone', n) for o, n in macro_rows(vo, 'CONSTANT_OR_NONE_OWNERSHIP_INST')])
fill(VALUE, [('forwarding', n) for n in re.findall(r'^FORWARDING_OWNERSHIP_INST\((\w+)\)', vo, re.M)])
# ReferenceStorage.def: weak is never loadable, unowned sometimes, unmanaged unchecked.
fill(VALUE, [('ownedOrNone', 'StrongCopyWeakValue'), ('owned', 'LoadWeak'), ('owned', 'LoadUnowned'),
             ('unowned', 'RefToUnowned'), ('unowned', 'UnownedToRef'), ('ownedOrNone', 'StrongCopyUnownedValue'),
             ('none', 'RefToUnmanaged'), ('unowned', 'UnmanagedToRef'), ('ownedOrNone', 'StrongCopyUnmanagedValue')])
SPECIAL_VALUE = 'RawPointerToRef StructExtract TupleExtract Enum UncheckedOwnershipConversion Apply EndApply ' \
                'Load DropDeinit PartialApply Builtin'.split()
fill(VALUE, [('special', n) for n in SPECIAL_VALUE])

# Operand ownership (lib/SIL/IR/OperandOwnership.cpp).
oo = source('lib/SIL/IR/OperandOwnership.cpp')
OPERAND = {}
def lc(s): return s[0].lower() + s[1:]
fill(OPERAND, [(lc(o), n) for o, n in macro_rows(oo, 'OPERAND_OWNERSHIP')])
fill(OPERAND, [('never', n) for n in re.findall(r'^SHOULD_NEVER_VISIT_INST\((\w+)\)', oo, re.M)])
fill(OPERAND, [('forwarding', n) for n in re.findall(r'^FORWARDING_OWNERSHIP\((\w+)\)', oo, re.M)])
fill(OPERAND, [('forwardingAny', n) for n in re.findall(r'^FORWARDING_ANY_OWNERSHIP\((\w+)\)', oo, re.M)])
fill(OPERAND, [('forwardingAny', n) for n in re.findall(r'^AGGREGATE_OWNERSHIP\((\w+)\)', oo, re.M)])
fill(OPERAND, [('instantaneousUse', 'StrongCopyWeakValue'), ('instantaneousUse', 'StrongCopyUnownedValue'),
               ('instantaneousUse', 'StrongCopyUnmanagedValue'), ('never', 'StrongRetainUnowned'),
               ('never', 'UnownedRetain'), ('pointerEscape', 'RefToUnowned'), ('pointerEscape', 'UnownedToRef'),
               ('pointerEscape', 'RefToUnmanaged'), ('trivialUse', 'UnmanagedToRef'),
               ('trivialUse', 'LoadWeak'), ('trivialUse', 'LoadUnowned'), ('destroyingConsume', 'UnownedRelease'),
               ('instantaneousUse', 'StoreWeak'), ('instantaneousUse', 'StoreUnowned')])
SPECIAL_OPERAND = '''ConvertEscapeToNoEscape BeginBorrow MakeBorrow BorrowedFrom DeallocPartialRef SelectEnum
Branch StoreBorrow DropDeinit BeginApply Apply TryApply PartialApply Yield Return ReturnBorrow Assign AssignOrInit
Store CopyBlockWithoutEscaping MarkDependence MarkDependenceAddr BeginDeallocRef KeyPath TupleAddrConstructor
Builtin'''.split()
fill(OPERAND, [('special', n) for n in SPECIAL_OPERAND])
# Every hand written rule must still be hand written upstream, and vice versa.
hand = set(re.findall(r'OperandOwnershipClassifier::\s*visit(\w+)Inst\((?!INST)', oo))
assert hand == set(SPECIAL_OPERAND), hand ^ set(SPECIAL_OPERAND)

for k, r in zip(KINDS, INSTS):
    assert k in OPERAND, 'no operand ownership rule: ' + k
    if r[5] == 'single': assert k in VALUE, 'no result ownership rule: ' + k
extra = (set(OPERAND) | set(VALUE)) - set(KINDS)
assert not extra, extra

BVALUE, BOPERAND = {}, {}
fill(BVALUE, [(o.lower(), n) for o, n in macro_rows(vo, 'CONSTANT_OWNERSHIP_BUILTIN')], '')
fill(BVALUE, [('unownedOrNone', n) for n in re.findall(r'^UNOWNED_OR_NONE_DEPENDING_ON_RESULT\((\w+)\)', vo, re.M)], '')
fill(BVALUE, [('ownedOrNone', n) for n in re.findall(r'^OWNED_OR_NONE_DEPENDING_ON_RESULT\((\w+)\)', vo, re.M)], '')
fill(BOPERAND, [(lc(o), n) for o, n in macro_rows(oo, 'BUILTIN_OPERAND_OWNERSHIP')], '')
fill(BOPERAND, [('never', n) for n in re.findall(r'^SHOULD_NEVER_VISIT_BUILTIN\((\w+)\)', oo, re.M)], '')
for b in BUILTINS:
    if b[3] == 'sil':
        BVALUE.setdefault(b[0], 'none'); BOPERAND.setdefault(b[0], 'never')
    else:
        if b[0] not in BVALUE:
            assert b[0] in ('TypeJoin', 'TriggerFallbackDiagnostic'), b[0]  # gone before SIL
            BVALUE[b[0]] = 'none'
        BOPERAND.setdefault(b[0], 'special')

# --- output ------------------------------------------------------------------
o = []
w = o.append
w('''// Generated by tools/swallow/gen_nsil_tables.py from vendor/swift-compiler-sources
// (include/swift/SIL/SILNodes.def, include/swift/AST/Builtins.def,
// lib/SIL/IR/{ValueOwnership,OperandOwnership}.cpp). Don't edit.
''')
w('/// One case per concrete SIL instruction class, in upstream order.')
w('public enum NsilInstKind: UInt8 {')
for i in range(0, len(KINDS), 4): w('  case ' + ', '.join(lower(k) for k in KINDS[i:i + 4]))
w('}\n')
w('public enum NsilInstCategory: UInt8 { case single, multiple, none, term }')
w('''/// How the ownership of a single-value instruction's result is determined.
enum NsilResultRule: UInt8 {
  case none, owned, guaranteed, unowned       // constant
  case ownedOrNone, guaranteedOrNone, unownedOrNone  // none if trivial or an address
  case forwarding                             // the stored forwarding ownership, none if trivial
  case special
}
/// The ownership constraint of an instruction's operands.
enum NsilOperandRule: UInt8 {
  case nonUse, trivialUse, instantaneousUse, unownedInstantaneousUse, forwardingUnowned
  case pointerEscape, bitwiseEscape, borrow, destroyingConsume, forwardingConsume
  case interiorPointer, anyInteriorPointer, guaranteedForwarding, endBorrow, reborrow, debugUse
  case forwarding, forwardingAny              // from the stored forwarding ownership
  case special, never
}
''')
w('extension NsilInstKind {')
def table(name, typ, fn, indent='  '):
    groups = {}
    for r in INSTS: groups.setdefault(fn(r), []).append(lower(r[0]))
    big = max(groups, key=lambda g: len(groups[g]))
    w(f'  var {name}: {typ} {{\n    switch self {{')
    for g in sorted(groups):
        if g == big: continue
        ks = groups[g]
        lines = [', '.join('.' + k for k in ks[i:i + 4]) for i in range(0, len(ks), 4)]
        w('    case ' + ',\n         '.join(lines) + f':\n      return {g}')
    w(f'    default: return {big}\n    }}\n  }}')
table('category', 'NsilInstCategory', lambda r: '.' + r[5])
table('memBehavior', 'BridgedMemoryBehavior', lambda r: '.' + r[3])
table('mayRelease', 'Bool', lambda r: 'true' if r[4] == 'MayRelease' else 'false')
table('isRefCounting', 'Bool', lambda r: 'true' if r[2] == 'RefCountingInst' else 'false')
table('resultRule', 'NsilResultRule', lambda r: '.' + VALUE.get(r[0], 'none'))
table('operandRule', 'NsilOperandRule', lambda r: '.' + OPERAND[r[0]])
w('  /// The name in textual SIL.')
w('  public var name: StaticString {\n    switch self {')
for r in INSTS: w(f'    case .{lower(r[0])}: return "{r[1]}"')
w('    }\n  }\n')
w('  /// All kinds with their textual names, for a parser\'s lookup table.')
w('  public static func forEach(_ body: (NsilInstKind, StaticString) -> ()) {')
w(f'    for raw in 0 ..< {len(KINDS)} {{')
w('      let kind = NsilInstKind(rawValue: UInt8(raw))!\n      body(kind, kind.name)\n    }\n  }\n')
w('  /// Allocates the instruction object of this kind, not yet in a block.')
w('  func allocate() -> Instruction {\n    let inst: Instruction\n    switch self {')
for r in INSTS: w(f'    case .{lower(r[0])}: inst = {r[0]}()')
w('    }\n    inst.nsilKind = self\n    return inst\n  }\n}\n')

w('extension BridgedInstruction {')
w('  public enum BuiltinValueKind: UInt16 {\n    case None')
for i in range(0, len(BIDS), 6): w('    case ' + ', '.join(BIDS[i:i + 6]))
w('  }\n}\n')
w('extension BridgedInstruction.BuiltinValueKind {')
def btable(name, typ, val):
    groups = {}
    for b in BUILTINS: groups.setdefault(val(b), []).append(b[0])
    big = max(groups, key=lambda g: len(groups[g]))
    w(f'  var {name}: {typ} {{\n    switch self {{')
    for g in sorted(groups):
        if g == big: continue
        ks = groups[g]
        lines = [', '.join('.' + k for k in ks[i:i + 5]) for i in range(0, len(ks), 5)]
        w('    case ' + ',\n         '.join(lines) + f':\n      return {g}')
    w(f'    default: return {big}\n    }}\n  }}')
btable('isReadNone', 'Bool', lambda b: 'true' if 'n' in b[2] else 'false')
btable('resultRule', 'NsilResultRule', lambda b: '.' + BVALUE[b[0]])
btable('operandRule', 'NsilOperandRule', lambda b: '.' + BOPERAND[b[0]])
w('  /// The name without type suffixes ("add", not "add_Int64").')
w('  public var baseName: StaticString {\n    switch self {\n    case .None: return ""')
for b in BUILTINS: w(f'    case .{b[0]}: return "{b[1]}"')
w('    }\n  }')
w(f'  static var nsilCount: Int {{ {len(BIDS) + 1} }}\n}}')
text = '\n'.join(o) + '\n'
if sys.argv[1:] == ['--check']:
    with open(OUT) as f: ok = f.read() == text
    if not ok: sys.exit('gen_nsil_tables: ' + OUT + ' is out of date')
else:
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'w') as f: f.write(text)
print(f'gen_nsil_tables: {len(KINDS)} instruction kinds, {len(BIDS)} builtins')
