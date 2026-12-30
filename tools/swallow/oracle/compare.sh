#!/usr/bin/env bash
# Compares Swallow's declaration checker with the pinned swiftc over real code.
#
#   tools/swallow/oracle/compare.sh [build] [stdlib] [cases] [reached] [fixtures] [swallow] [kernel] [<program>...] [all]
#
# build: only the comparison's own program. stdlib, a program, kernel, swallow (lib/swallow itself): every fact about every
# declaration of that module. cases: vendor/swift-tests/embedded, one file at a time.
# reached: the witness tables of reached.txt. fixtures: writes the files that the host
# tests compare with (lib/swallow/tests/sema), if there is no difference.
#
# x:<program>, x:lib/<library>, x:<file>.swift: every expression, pattern and loop of the bodies of that
# program, or of one library or file by itself (expressions.py), with the time for each.
# x:stdlib: those of the stdlib's own bodies. x:kernel: with shims/Bridge.swift for bridge.h.
# compiler: those of our compiler's own sources, all its libraries as one module (SH10), a
# twelfth of the files at a time: about 5 minutes, 1.4 GB of memory and 400 MB of disk.
#
# The files of each program are in build/silcorpus/cmd (tools/swallow/silcorpus), or
# $SILCORPUS/cmd. Everything made is in build/oracle; delete it after changing what is
# compared, since swiftc's side is kept. The first run builds the front end (minutes,
# about 4 GB).
set -euo pipefail
cd "$(dirname "$0")/../../.."
O=build/oracle; T=tools/swallow/oracle; CMD="${SILCORPUS:-build/silcorpus}/cmd"
CONDITIONS=(-D SWIFT_USE_EMBEDDED_SWIFT_PLATFORM -D SWIFT_STDLIB_HAS_STDIN)
SWIFT=swiftc
# Only macOS has an SDK to name.
SDK=(); if command -v xcrun > /dev/null; then SDK=(-sdk "$(xcrun --show-sdk-path)"); fi
mkdir -p $O/src $O/cases

# The front end as a library of its own, optimised, then the checker, not.
if [[ ! -f $O/libSwlFront.a || -n "$(find lib/swallow/*.swift vendor/swift-syntax/Sources -name '*.swift' ! -name 'swl_sema*' ! -name 'swl_expr*' ! -name 'swl_stmt*' -newer $O/libSwlFront.a | head -1)" ]]; then
  echo "building the front end"
  rm -f $O/src/*
  # shellcheck disable=SC2046
  for f in $(ls lib/swallow/*.swift | grep -v 'swl_\(sema\|expr\|stmt\)') $(cat lib/swallow/SRCS); do
    sed 's/#if !hasFeature(Embedded)/#if false/; s/#if hasFeature(Embedded)/#if true/' "$f" > "$O/src/$(basename "$f")"
  done
  "$SWIFT" -O -Xfrontend -sil-verify-none -Xllvm -sil-disable-pass=copy-propagation -wmo -parse-as-library -enable-testing \
    -module-name SwlFront -package-name swallow -swift-version 5 ${SDK[@]+"${SDK[@]}"} -emit-module \
    -emit-module-path $O/SwlFront.swiftmodule -emit-library -static -o $O/libSwlFront.a $O/src/*.swift 2> $O/front.log
fi
# The checker is built again only if it changed.
if [[ ! -f $O/swallow-facts || -n "$(find $O/libSwlFront.a $T/facts_main.swift lib/swallow/swl_sema*.swift lib/swallow/swl_expr*.swift lib/swallow/swl_stmt*.swift -newer $O/swallow-facts | head -1)" ]]; then
rm -rf $O/src $O/swallow-facts; mkdir -p $O/src
for f in $(ls lib/swallow/*.swift | grep 'swl_\(sema\|expr\|stmt\)') $T/facts_main.swift; do { printf '@_spi(RawSyntax) @_spi(ExperimentalLanguageFeatures) @_spi(Compiler) @testable import SwlFront; '; cat "$f"; } > "$O/src/$(basename "$f")"; done
"$SWIFT" -Onone -D SWL_TRACE -wmo -parse-as-library -module-name SwlFacts -package-name swallow -import-objc-header hosttest/host.h -swift-version 5 ${SDK[@]+"${SDK[@]}"} \
  -I $O $O/src/*.swift $O/libSwlFront.a -o $O/swallow-facts 2> $O/facts.log || { grep error: $O/facts.log; exit 1; }
fi

git ls-files 'vendor/swift-stdlib/*.swift' > $O/Swift.list
status=0
# facts MODULE LIST OUT, diff NAME
facts() { $O/swallow-facts "${CONDITIONS[@]}" --facts "$1" --module SwiftShims lib/swallow/shims/SwiftShims.swift --module Swift "@$O/Swift.list" ${2:+--module "$1" "$2"} > "$3.facts" 2> "$3.diag"; }
differences() {
  tail -1 "$O/$1.diag"
  python3 $T/oracle.py diff "$O/$1.oracle" "$O/$1.facts" --show "${SHOW:-5}" --allow $T/allow.txt | grep -v ' 0 different$' || true
  if ! python3 $T/oracle.py diff "$O/$1.oracle" "$O/$1.facts" --show 0 --allow $T/allow.txt > /dev/null || ! grep -q '^0 errors' "$O/$1.diag"; then status=1; fi
}
oracle() { local out="$O/$1.oracle"; shift; [[ -f "$out" ]] || python3 $T/oracle.py facts "$out" "$@"; }

# A program's files. The kernel's own as they are now: the corpus can be older.
sources() {
  if [[ "$1" == kernel ]]; then { ls ./*.swift | sed 's|^\./||'; grep '/.*\.swift$' "$CMD/$1"; } > "$O/$1.list"
  else grep '\.swift$' "$CMD/$1" > "$O/$1.list"; fi
}
program() {
  local n="$1" module="$1" flags=()
  case "$n" in
  kernel) module=main; flags=(--flag=-import-objc-header --flag=bridge.h --flag=-parse-as-library) ;;
  swallow)
    flags=(--flag=-parse-as-library --flag=-package-name --flag=swallow); CONDITIONS+=(--package-name swallow)
    # shellcheck disable=SC2046
    ls lib/swallow/*.swift $(cat lib/swallow/SRCS) > $O/swallow.list ;;
  esac
  [[ "$n" == swallow ]] || sources "$n"
  echo "=== $n"
  oracle "$n" --module "$module" ${flags[@]+"${flags[@]}"} "@$O/$n.list"
  facts "$module" "@$O/$n.list" "$O/$n"
  differences "$n"
}
bodies() {
  local what="$1" n flags=(--module main) facts=main main=(); n="$(basename "$what" .swift)"
  main=(--module main "@$O/$n.list")
  case "$what" in
  stdlib) n=SwiftX; flags=(--stdlib); facts=Swift; main=(); cp $O/Swift.list $O/SwiftX.list ;;
  *.swift) flags+=(--flag=-parse-as-library); echo "$what" > "$O/$n.list" ;;
  lib/*) flags+=(--flag=-parse-as-library); ls "$what"/*.swift > "$O/$n.list" ;;
  kernel)
    flags+=(--flag=-import-objc-header --flag=bridge.h --flag=-parse-as-library)
    main=(--module Bridge lib/swallow/shims/Bridge.swift "${main[@]}")
    sources "$n" ;;
  *) sources "$n" ;;
  esac
  echo "=== expressions of $what"
  [[ -f $O/Swift.usrs ]] || python3 $T/expressions.py usrs $O/Swift.usrs --stdlib "@$O/Swift.list"
  # Again if a file of it has changed since.
  [[ -f "$O/$n.x" && -z "$(xargs -I{} find {} -newer "$O/$n.x" < "$O/$n.list")" ]] || python3 $T/expressions.py facts "$O/$n.x" --usrs $O/Swift.usrs "${flags[@]}" "@$O/$n.list"
  $O/swallow-facts "${CONDITIONS[@]}" --expressions --time --facts $facts --module SwiftShims lib/swallow/shims/SwiftShims.swift \
    --module Swift "@$O/Swift.list" ${main[@]+"${main[@]}"} > "$O/$n.y" 2> "$O/$n.xdiag" || { tail -5 "$O/$n.xdiag"; status=1; }
  grep -E ' error: |^expressions|^check|errors, ' "$O/$n.xdiag" | tail -${SHOW:-5}
  python3 $T/expressions.py diff "$O/$n.x" "$O/$n.y" --show "${SHOW:-5}" --allow $T/allow-expressions.txt || status=1
}
stdlib() { echo "=== stdlib"; oracle Swift --stdlib "@$O/Swift.list"; facts Swift "" "$O/Swift"; differences Swift; }

compiler() {
  local n=compiler p f=lib/swallow/shims/SwiftShims.swift k=12 flags=(--module main --flag=-parse-as-library --flag=-package-name --flag=swallow)
  echo "=== expressions of our compiler"
  # shellcheck disable=SC2046
  ls lib/{asm,codegen,nativesil,silgen,silload,sillower,silopt,siltext,swallow}/*.swift $(cat lib/{nativesil,silopt,swallow}/SRCS) > $O/$n.list
  [[ -f $O/Swift.usrs ]] || python3 $T/expressions.py usrs $O/Swift.usrs --stdlib "@$O/Swift.list"
  python3 $T/expressions.py usrs $O/$n.usrs "${flags[@]}" "@$O/$n.list"
  $O/swallow-facts "${CONDITIONS[@]}" --package-name swallow --expressions --facts main --module SwiftShims $f --module Swift "@$O/Swift.list" --module main "@$O/$n.list" > $O/$n.y 2> $O/$n.xdiag || status=1
  tail -1 $O/$n.xdiag; if ! grep -q '^0 errors' $O/$n.xdiag; then grep ' error: ' $O/$n.xdiag | head -5; status=1; fi
  for ((p = 1; p <= k; p++)); do
    python3 $T/expressions.py facts $O/$n.px --usrs $O/Swift.usrs --usrs $O/$n.usrs "${flags[@]}" --part $p/$k "@$O/$n.list"
    awk -F: -v p=$p -v k=$k 'FNR == NR { if ((FNR - 1) % k == p - 1) w[$0] = 1; next } $1 in w' $O/$n.list $O/$n.y > $O/$n.py
    python3 $T/expressions.py diff $O/$n.px $O/$n.py --show "${SHOW:-5}" --allow $T/allow-expressions.txt | { grep -v ' 0 different$' || true; } || status=1
  done
  rm $O/$n.y $O/$n.px $O/$n.py $O/$n.usrs
}

[[ $# -gt 0 ]] || set -- stdlib cases
[[ "$1" != all ]] || set -- stdlib cases swallow $(ls "$CMD") reached
for what in "$@"; do
  case "$what" in
  build) ;;
  compiler) compiler ;;
  stdlib) stdlib ;;
  cases) echo "=== cases"; python3 $T/cases.py $O/swallow-facts $O/Swift.list $O/cases || status=1 ;;
  reached)
    echo "=== reached"; mkdir -p $O/lists; cp $O/Swift.list $O/lists/
    for n in $(ls "$CMD"); do grep '\.swift$' "$CMD/$n" > "$O/lists/$n.list"; done
    $T/reached.sh $O/swallow-facts $O/lists ;;
  fixtures)
    echo "=== fixtures"; F=lib/swallow/tests/sema
    stdlib
    python3 $T/oracle.py fixture $O/Swift.oracle $O/Swift.facts $F/stdlib.digest --digest | tail -1
    for n in signatures conformances members lookup inference classes; do
      python3 $T/oracle.py facts "$O/$n.oracle" --module main --flag=-parse-as-library "$F/$n.swift"
      facts main "$F/$n.swift" "$O/$n"
      python3 $T/oracle.py fixture "$O/$n.oracle" "$O/$n.facts" "$F/$n.facts" | tail -1
    done
    F=lib/swallow/tests/expr
    for n in calls statements existentials values classes keypaths members casts opaque names programs gaps everyday everyday2 everyday3 everyday4 everyday5 everyday6 everyday7 everyday8 everyday9 everyday10 everyday11 everyday12 everyday13 everyday14 everyday15 everyday16 dependent contexts imported superclasses opened lowlevel generics moveonly borrowing ranking everyday17 everyday18 everyday19 everyday20 everyday21 everyday22 everyday23 everyday24 everyday25 everyday26; do
      SHOW=0 bodies "$F/$n.swift"
      python3 $T/expressions.py fixture "$O/$n.x" "$O/$n.y" "$F/$n.facts" --allow $T/allow-expressions.txt || status=1
    done
    for f in lib/swallow/tests/decl/*.swift; do
      grep -q "\"$(basename "$f" .swift)\"" lib/swallow/tests/sema_tests.swift || { echo "$f isn't in the list of sema_tests.swift"; status=1; }
    done ;;
  x:*) bodies "${what#x:}" ;;
  *) program "$what" ;;
  esac
done
exit $status
