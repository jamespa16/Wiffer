#!/usr/bin/env bash
# Compares our raw SIL for generated programs with swiftc's: bodies, tables and globals. What
# swiftc refuses is taken out first, and counted.
#   generated.sh accesses [part...]    accesses.py, parts 0 to 6
#   generated.sh patterns [seed...]    patterns.py, 400 functions a seed
#   generated.sh expressions [seed...]  expressions.py, 200 functions a seed
#   generated.sh cleanups [seed...]    cleanups.py, 150 functions and 50 types a seed
#   generated.sh generics [seed...]    generics.py, 100 generic functions a seed, each used twice
# After build.sh; SILGEN=another binary, KEEP=a directory for the programs and the SIL.
set -euo pipefail
cd "$(dirname "$0")/../../.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
git ls-files 'vendor/swift-stdlib/*.swift' > "$T/stdlib"
G=${1:?accesses, patterns, expressions, cleanups or generics}; shift
[[ $# -gt 0 ]] || { [[ $G == accesses ]] && set -- 0 1 2 3 4 5 6 || set -- 1 2 3; }
for p; do
  python3 tools/swallow/silgen/$G.py "$T/a.swift" "$p"; refused=0; ok=
  for _ in $(seq 40); do
    swiftc -emit-silgen -target x86_64-unknown-none-elf -enable-experimental-feature Embedded -enable-experimental-feature Extern -wmo -Osize \
      -module-name main -parse-as-library "$T/a.swift" > "$T/ref.sil" 2> "$T/log" && { ok=1; break; }
    n=$(python3 - "$T" "$p" <<'P'
import re, sys
t = sys.argv[1]
source = open(t + '/a.swift').read().split('\n')
log = open(t + '/log').read()
bad = {int(x) for x in re.findall(r'a\.swift:(\d+):\d+: error', log)}
if not bad:
    # A crash names what it was at.
    at = re.findall(r'a\.swift:(\d+):', ' '.join(re.findall(r'^\d+\.\s+While [^\n]*', log, re.M)))
    if at: bad = {int(at[-1])}; print('part ' + sys.argv[2] + ': swiftc crashes on ' + ' '.join(source[bad and int(at[-1]) - 1].split('(')[0].split()[:3]), file=sys.stderr)
if not bad or any(not re.match(r'(func|struct|class|enum) (\w+_\d+_|[fT]\d+[ab]?\b)', source[i - 1]) for i in bad): sys.exit('swiftc refuses the declarations, or crashes: ' + str(sorted(bad)[:5]) + log[-300:])
open(t + '/a.swift', 'w').write('\n'.join(l for i, l in enumerate(source, 1) if i not in bad))
print(len(bad))
P
    ) || { head -5 "$T/log"; exit 1; }
    refused=$((refused + n))
  done
  [[ -n $ok ]] || { echo "part $p: swiftc still refuses some"; exit 1; }
  ${SILGEN:-build/silgen/silgen} --library --sil "$T/our.sil" -D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN \
    --module SwiftShims lib/swallow/shims/SwiftShims.swift --module Swift "@$T/stdlib" --module main "$T/a.swift" > "$T/log" 2>&1 || true
  echo "== part $p, $refused refused by swiftc"
  grep '^invalid\|: error:\|not supported\|internal error' "$T/log" | grep -v _SwiftStdlibVersion | sed 's/.*a\.swift/a.swift/' | head -10 || true
  # Everything equal: the facts are written.
  python3 -I tools/swallow/silgen/compare.py "$T/our.sil" "$T/ref.sil" --facts "$T/facts" 2>&1 | tail -${LINES_SHOWN:-20} || true
  [[ -z ${KEEP:-} ]] || cp "$T/a.swift" "$T/our.sil" "$T/ref.sil" "$KEEP/"
  [[ -f "$T/facts" ]] || bad=1; rm -f "$T/facts"
done
exit $bad
