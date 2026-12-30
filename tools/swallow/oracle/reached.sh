#!/usr/bin/env bash
# Every witness table that Wiffer's binaries keep (tools/swallow/reached.txt) has to be
# a conformance that swallow's declaration checker finds.
#   tools/swallow/oracle/reached.sh SWALLOW-FACTS LISTDIR
# LISTDIR has a `<program>.list` with the source files of each program (kernel.list is
# module `main`) and Swift.list with the stdlib's.
set -euo pipefail
export LC_ALL=C # comm wants the order that sort made
cd "$(dirname "$0")/../../.."
tool="$1"; lists="$2"; out="$(mktemp)"; trap 'rm -f "$out"' EXIT
for list in "$lists"/*.list; do
  m="$(basename "$list" .list)"
  [[ "$m" == Swift ]] && continue
  [[ "$m" == kernel ]] && m=main
  "$tool" -D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN --conformances --facts Swift --facts "$m" \
    --module SwiftShims lib/swallow/shims/SwiftShims.swift --module Swift "@$lists/Swift.list" --module "$m" "@$list" 2>/dev/null >> "$out"
done
sed -n '/^## Witness tables/,$p' tools/swallow/reached.txt | sed -n 's/ | [0-9]* binaries$//p' | sort -u > "$out.reached"
sort -u "$out" > "$out.found"
echo "reached: $(wc -l < "$out.reached"), found: $(comm -12 "$out.reached" "$out.found" | wc -l), missing:"
comm -23 "$out.reached" "$out.found"
rm -f "$out.reached" "$out.found"
