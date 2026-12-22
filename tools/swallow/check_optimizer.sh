#!/bin/bash
# Typechecks upstream's Sources/Optimizer against lib/nativesil: the test of how faithful
# the lib's API is. Nothing here is built into the lib. The passes are copied to a work
# directory, and get only the mechanical rewrites of patch_compiler_sources.py.
#
#   tools/swallow/check_optimizer.sh WORKDIR [file-name-pattern to leave out]...
#
# Prints the errors grouped by message and by file; the full log is WORKDIR/check.log.
# About 1 GB of memory and 10 seconds.
set -e
cd "$(dirname "$0")/../.."
work="$1"; [ -n "$work" ] || { sed -n 2,9p "$0"; exit 2; }
shift
export PYTHONDONTWRITEBYTECODE=1
mkdir -p "$work"
rm -rf "$work/Optimizer"
python3 tools/swallow/patch_compiler_sources.py --mechanical vendor/swift-compiler-sources/Sources/Optimizer "$work/Optimizer"
# Forced by the one module, or by the missing C++ side:
python3 - "$work/Optimizer" <<'P'
import os, sys
root = sys.argv[1]
os.remove(root + '/PassManager/PassRegistration.swift')     # see optimizer_bridging_stub.swift
def edit(f, old, new, before=None, count=1):
    p = os.path.join(root, f); s = open(p).read()
    if before is not None: old = s[s.index(old):s.index(before) if before else None]
    assert s.count(old) == count, (f, old[:50])
    open(p, 'w').write(s.replace(old, new))
# Aliases that only made sense with module qualifiers.
edit('Utilities/OptUtils.swift', 'typealias Type = `Type`', '')
edit('FunctionPasses/ClosureSpecialization.swift', 'private typealias Cloner = Cloner<FunctionPassContext>',
     'private typealias PassCloner = Cloner<FunctionPassContext>')
edit('FunctionPasses/ClosureSpecialization.swift', 'inout Cloner)', 'inout PassCloner)', count=4)
# Free functions that a method hides now.
edit('Utilities/GenericSpecialization.swift', 'func specializeVTable(forClassType classType: Type,\n', 'func optSpecializeVTable(forClassType classType: Type,\n')
edit('ModulePasses/MandatoryPerformanceOptimizations.swift', ' specializeVTable(forClassType:', ' optSpecializeVTable(forClassType:', count=2)
# Registration of the tests with C++.
edit('Utilities/Test.swift', 'public func registerOptimizerTests()', '', before='')
P
python3 tools/swallow/gen_nsil_casts.py --out "$work/casts.swift" "$work/Optimizer"
files=()
while IFS= read -r f; do
  for pattern in "$@"; do case "$f" in *$pattern*) continue 2;; esac; done
  files+=("$f")
done < <(find "$work/Optimizer" -name '*.swift' | sort)
lib=()
for f in lib/nativesil/*.swift $(cat lib/nativesil/SRCS); do
  [ "$f" = lib/nativesil/nsil_casts_generated.swift ] || lib+=("$f")
done
# File names must differ within a module.
for i in "${!files[@]}"; do
  b="$(basename "${files[$i]}")"
  for l in "${lib[@]}"; do
    if [ "$(basename "$l")" = "$b" ]; then
      mv "${files[$i]}" "$(dirname "${files[$i]}")/Optimizer$b"; files[$i]="$(dirname "${files[$i]}")/Optimizer$b"
      echo "renamed: $b (also in $l)"
    fi
  done
done
swiftc -typecheck -target "${TARGET:-x86_64-unknown-none-elf}" -enable-experimental-feature Embedded -wmo -parse-as-library \
  "${lib[@]}" "$work/casts.swift" tools/swallow/optimizer_bridging_stub.swift \
  "${files[@]}" > "$work/check.log" 2>&1 || true
python3 - "$work" "${#files[@]}" <<'P'
import re, sys, collections
work, n = sys.argv[1], sys.argv[2]
seen, by, per = set(), collections.defaultdict(list), collections.Counter()
for l in open(work + '/check.log', errors='replace'):
    m = re.match(r'(\S+?):(\d+):(\d+): error: (.*)', l)
    if not m and l.startswith('error:'): print(l.strip()); seen.add(l)
    if not m or m.groups() in seen: continue
    seen.add(m.groups())
    short = m[1].split('/Optimizer/')[-1]
    by[m[4]].append(f'{short}:{m[2]}')
    per[short] += 1
restricted = sum('EmbeddedRestrictions' in l and 'warning:' in l for l in open(work + '/check.log', errors='replace'))
for msg, at in sorted(by.items(), key=lambda x: -len(x[1])):
    print(f'{len(at):4}  {msg}   [{", ".join(at[:3])}{", ..." if len(at) > 3 else ""}]')
print(f'{len(seen)} errors in {len(per)} of {n} files; {restricted} Embedded-restriction warnings')
P
