#!/usr/bin/env bash
# gen.sh <workdir>: <program>.<level>.sil here from tools/swallow/silroute/answers/*.swift, and
# <program>.txt, what swiftc's own build of it says (from answers.sh, run before in <workdir>).
# HEAVY: a command in front of the optimizing compiles.
set -euo pipefail
cd "$(dirname "$0")/../../.."
W="$1" F=lib/sillower/fixtures
# classes.swift needs all of libwiffer: only answers.sh runs it.
for n in ${PROGRAMS:-flow layouts numbers objects values existentials structs paths}; do
  p=tools/swallow/silroute/answers/$n.swift
  mkdir -p "$W/fix-$n"; cp "$p" "$W/fix-$n/main.swift"
  for o in ${OPTS:-Onone Osize}; do
    H=(${HEAVY:-}); [[ $o == Onone ]] && H=()
    ${H[@]+"${H[@]}"} swiftc -target x86_64-unknown-none-elf -enable-experimental-feature Embedded -wmo \
      -Xfrontend -disable-stack-protector -Xfrontend -disable-swift-specific-llvm-optzns \
      "-$o" -module-name "$n" -emit-sil "$W/fix-$n/main.swift" $F/prelude.swift -o "$W/fix-$n/$o.sil"
    T=(); [[ $n == existentials ]] && T=(--tables)
    python3 $F/trim.py ${T[@]+"${T[@]}"} < "$W/fix-$n/$o.sil" > "$F/$n.$o.sil"
    grep -v '^\[' "$W/$n/$o.up.out" > "$W/fix-$n/$o.txt"
  done
  # Upstream's levels must agree with each other too.
  for o in ${OPTS:-Onone Osize}; do cp "$W/fix-$n/$o.txt" "$F/$n.txt.$o"; done
  set -- "$F/$n.txt."*; for f in "$@"; do cmp "$1" "$f"; done
  mv "$1" "$F/$n.txt"; rm -f "$F/$n.txt."*
done
