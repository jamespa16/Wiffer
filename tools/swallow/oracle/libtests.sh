#!/usr/bin/env bash
# Compares the bodies of the libraries' own host tests (lib/L/tests, with hosttest/harness.swift)
# with the pinned swiftc's, as compare.sh x: does for programs.
#
#   tools/swallow/oracle/libtests.sh [LIB...]
#
# After `compare.sh build x:hello`. Not swallow and silgen: their tests are one module with
# swift-syntax, which compare.sh doesn't split. host.swift stands
# for the C headers of the tests. swiftc's side is kept in build/oracle/libtests: delete it after
# changing a library.
set -uo pipefail
cd "$(dirname "$0")/../../.."
O=build/oracle; T=tools/swallow/oracle; D=$O/libtests; mkdir -p $D
status=0

# A library with those that it needs, each once, and their files.
declare -a seen
visit() {
  local d x
  for x in ${seen[@]+"${seen[@]}"}; do [[ "$x" == "$1" ]] && return; done
  for d in $(cat "lib/$1/DEPS" 2> /dev/null); do visit "$d"; done
  seen+=("$1")
}
files() {
  local n
  seen=(); visit "$1"
  # shellcheck disable=SC2046
  for n in "${seen[@]}"; do ls lib/"$n"/*.swift; [[ ! -f "lib/$n/SRCS" ]] || ls $(cat "lib/$n/SRCS"); done
  ls lib/"$1"/tests/*.swift hosttest/*.swift $T/host.swift
  # shellcheck disable=SC2046
  [[ ! -f "lib/$1/TESTSRCS" ]] || ls $(cat "lib/$1/TESTSRCS")
}

if [[ $# == 0 ]]; then
  for d in lib/*/tests; do
    n=$(basename "$(dirname "$d")")
    [[ $n == swallow || $n == silgen ]] || set -- "$@" "$n"
  done
fi
for n in "$@"; do
  [[ $n != swallow && $n != silgen ]] || { echo "=== the tests of $n: not compared, they need swift-syntax"; status=1; continue; }
  files "$n" | awk 'NF && !s[$0]++' > "$D/$n.list"
  echo "=== the tests of $n: $(wc -l < "$D/$n.list" | tr -d ' ') files"
  if [[ ! -f "$D/$n.x" ]]; then
    flags=(--module main --flag=-parse-as-library "@$D/$n.list")
    { python3 $T/expressions.py usrs "$D/$n.usrs" "${flags[@]}" \
      && python3 $T/expressions.py facts "$D/$n.x" --usrs $O/Swift.usrs --usrs "$D/$n.usrs" --only "lib/$n/tests/|hosttest/" "${flags[@]}"; } > "$D/$n.log" 2>&1 \
      || { grep 'error:' "$D/$n.log" | sort -u | head -8; rm -f "$D/$n.x"; status=1; continue; }
  fi
  $O/swallow-facts -D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN --expressions --time --facts main --module SwiftShims lib/swallow/shims/SwiftShims.swift \
    --module Swift "@$O/Swift.list" --module main "@$D/$n.list" 2> "$D/$n.diag" | grep "^lib/$n/tests/\|^hosttest/" > "$D/$n.y"
  grep -E ' error: |^expressions|errors, ' "$D/$n.diag" | tail -8 | cut -c1-220
  python3 $T/expressions.py diff "$D/$n.x" "$D/$n.y" --show "${SHOW:-5}" --allow $T/allow-expressions.txt | grep -v ' 0 different$' || true
  python3 $T/expressions.py diff "$D/$n.x" "$D/$n.y" --show 0 --allow $T/allow-expressions.txt > /dev/null || status=1
done
exit $status
