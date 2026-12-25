#!/usr/bin/env bash
# The standard library through lib/silgen (after build.sh; SILGEN=another binary), against
# swiftc's raw SIL of it, which tools/swallow/silcorpus/stdlib.sh writes. 15 s and 600 MB, the
# comparison 1 min. Exit 1:
# - a global or table differs from swiftc's in a way that stdlib.explained doesn't name, or one
#   that it names is equal now;
# - other numbers of functions that aren't equal, fail or are invalid than its first lines say.
# Differences in functions are listed by cause in $OUT/stdlib.cmp, not explained one by one.
set -euo pipefail
cd "$(dirname "$0")/../../.."
O=${OUT:-build/silgen}; REF=${SILCORPUS:-build/silcorpus}/Stdlib/Swift.sil.zst; E=tools/swallow/silgen/stdlib.explained; mkdir -p "$O"
[[ -f "$REF" ]] || { echo "no $REF: tools/swallow/silcorpus/stdlib.sh writes it (or SILCORPUS=folder)"; exit 2; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
zstd -dcq "$REF" > "$T/ref.sil"; git ls-files 'vendor/swift-stdlib/*.swift' > "$T/list"
${SILGEN:-$O/silgen} --library --sil "$T/our.sil" -D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN \
  --module SwiftShims lib/swallow/shims/SwiftShims.swift --module Swift "@$T/list" > "$O/stdlib.log" 2>&1 || true
[[ -s "$T/our.sil" ]] || { tail -5 "$O/stdlib.log"; exit 1; }
bad=0; python3 -I tools/swallow/silgen/compare.py "$T/our.sil" "$T/ref.sil" --list --explained $E > "$O/stdlib.cmp" || bad=1
{ sed -n 's/^functions: .* \([0-9]* invalid, [0-9]* errors\),.*/\1/p' "$O/stdlib.log"
  sed -n 's/^\([0-9]*\) of \([0-9]*\) functions made; \([0-9]*\) equal.*/\1 of \2 made, \3 equal/p' "$O/stdlib.cmp"; } > "$T/now"
sed -n 's/^= //p' $E > "$T/before"
sed 's/^/functions: /' "$T/now"
cmp -s "$T/now" "$T/before" || { echo "functions: other numbers than in $E:"; sed 's/^/  /' "$T/before"; bad=1; }
sed -n '/^explained: /p; /^tables and globals that differ/,/^[^ ]/p' "$O/stdlib.cmp" | awk '!seen[$0]++' | grep '^explained\|^tables\|^  '
exit $bad
