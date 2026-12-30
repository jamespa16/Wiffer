#!/usr/bin/env bash
# Writes lib/silgen/tests/cases/*.facts, what the host test expects: a line for each function
# and table of a case, and only while our raw SIL for the case is swiftc's. A case that starts
# with `// main` has statements outside of declarations.
#   fixtures.sh [case...]    (after build.sh; SILGEN=another binary)
set -euo pipefail
cd "$(dirname "$0")/../../.."
D=lib/silgen/tests/cases; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
git ls-files 'vendor/swift-stdlib/*.swift' > "$T/stdlib"
[[ $# -gt 0 ]] || set -- $(cd $D && ls *.swift | sed 's/\.swift$//')
for n; do
  main=; [[ "$(head -1 $D/$n.swift)" == "// main" ]] && main=1
  swiftc -emit-silgen -target x86_64-unknown-none-elf -enable-experimental-feature Embedded -enable-experimental-feature Extern -enable-experimental-feature BorrowAndMutateAccessors -wmo -Osize -module-name main \
    $([[ -n $main ]] || echo -parse-as-library) $D/$n.swift > "$T/ref.sil" 2> "$T/log" || { cat "$T/log"; bad=1; continue; }
  ${SILGEN:-build/silgen/silgen} $([[ -n $main ]] || echo --library) --sil "$T/our.sil" -D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN \
    --module SwiftShims lib/swallow/shims/SwiftShims.swift --module Swift "@$T/stdlib" --module main $D/$n.swift > "$T/log" 2>&1 || { tail -5 "$T/log"; bad=1; continue; }
  if python3 -I tools/swallow/silgen/compare.py "$T/our.sil" "$T/ref.sil" --facts $D/$n.facts > "$T/cmp" 2>&1; then echo "$n: $(wc -l < $D/$n.facts) items"
  else echo "$n: differs"; tail -${LINES_SHOWN:-12} "$T/cmp"; bad=1; fi
done
exit $bad
