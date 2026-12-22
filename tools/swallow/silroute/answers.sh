#!/usr/bin/env bash
# answers.sh <stdlib.decls> <workdir> [program.swift...]: programs built by swiftc and by
# silroute from swiftc's SIL, run in the interpreter (slwrun), and what they say compared.
# Each is one file on top of libwiffer; default: answers/*.swift and user/hello.
# Needs silroute, slwrun and wld in <workdir> (build-silroute.sh, run/build-run.sh,
# tools/wld/build-wld.sh). OPTS: "Osize Onone" or one of them; "Ours" is -Osize with
# lib/silopt's passes in place of swiftc's performance pipeline (a silroute built with --silopt).
# Its answers may also be those that swiftc gives without that pipeline: the order in which a
# scope's variables are destroyed at its end is up to the optimizer.
# HEAVY: a command in front of the optimizing compiles.
set -uo pipefail
cd "$(dirname "$0")/../../.."
DECLS="$1" W="$2"; shift 2
PROGRAMS=("$@")
[[ ${#PROGRAMS[@]} -gt 0 ]] || PROGRAMS=(user/hello/main.swift tools/swallow/silroute/answers/*.swift)
FLAGS=(-target x86_64-unknown-none-elf -enable-experimental-feature Embedded -enable-experimental-feature Extern -wmo
  -Xfrontend -disable-stack-protector -Xfrontend -disable-swift-specific-llvm-optzns)
LIB=(user/libwiffer/*.swift abi/*.swift heap.swift)
# What String's comparison and hashing need.
TABLES="$(swiftc -print-target-info -target x86_64-unknown-none-elf |
  sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a"
LINK=(-T user/user.ld --gc-sections -z max-page-size=0x1000)
clang -target x86_64-unknown-none-elf -c user/libwiffer/start.S -o "$W/start.o" || exit 1
clang -target x86_64-unknown-none-elf -c user/libwiffer/font.S -o "$W/font.o" || exit 1
clang -target x86_64-unknown-none-elf -O1 -fPIC -ffreestanding -c tools/swallow/silroute/answers/extra.c -o "$W/extra.o" || exit 1
same=0 bad=0
for p in "${PROGRAMS[@]}"; do
  n="$(basename "$p" .swift)"; [[ "$n" == main ]] && n="$(basename "$(dirname "$p")")"
  # Top-level code is only allowed in main.swift.
  mkdir -p "$W/$n"; cp "$p" "$W/$n/main.swift"
  for o in ${OPTS:-Osize Onone}; do
    b="$W/$n/$o"; H=(${HEAVY:-}); c=-Os; [[ $o == Onone ]] && H=() c=-O0
    level="-$o" early=() ours=()
    [[ $o == Ours ]] && level=-Osize early=(-Xfrontend -disable-sil-perf-optzns) ours=(--optimize)
    if ! ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" "$level" ${early[@]+"${early[@]}"} -module-name "$n" -emit-sil "$W/$n/main.swift" "${LIB[@]}" -o "$b.sil" 2> "$b.log" ||
       ! ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" "$level" -module-name "$n" -emit-ir "$W/$n/main.swift" "${LIB[@]}" -o "$b.up.ll" 2>> "$b.log" ||
       ! clang -target x86_64-unknown-none-elf "$c" -fPIC -Wno-override-module -c "$b.up.ll" -o "$b.up.o" 2>> "$b.log"; then
      echo "BAD  $n -$o: swiftc failed"; grep -m3 'error:' "$b.log"; bad=$((bad + 1)); continue
    fi
    if ! "$W/silroute" object "$DECLS" "$b.sil" "$b.our.o" ${ours[@]+"${ours[@]}"} > "$b.our.log" 2>&1; then
      echo "BAD  $n -$o: not lowered"; sed -n '/^not lowered/,$p' "$b.our.log" | cut -c1-220 | head -40; bad=$((bad + 1)); continue
    fi
    ok=1 kinds="up our"
    if [[ $o == Ours ]]; then
      kinds="up early our"
      ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" "$level" "${early[@]}" -module-name "$n" -emit-ir "$W/$n/main.swift" "${LIB[@]}" -o "$b.early.ll" 2>> "$b.log" &&
        clang -target x86_64-unknown-none-elf "$c" -fPIC -Wno-override-module -c "$b.early.ll" -o "$b.early.o" 2>> "$b.log" ||
        { echo "BAD  $n -$o: swiftc failed without its passes"; bad=$((bad + 1)); continue; }
    fi
    for k in $kinds; do
      "$W/wld" "${LINK[@]}" "$b.$k.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$b.$k.elf" > "$b.$k.link" 2>&1 || { echo "BAD  $n -$o: link ($k)"; head -3 "$b.$k.link"; ok=0; continue; }
      z=(); [[ $k == our ]] || z=(--foreign)
      "$W/slwrun" ${z[@]+"${z[@]}"} "$b.$k.elf" > "$b.$k.out" 2> "$b.$k.err"
    done
    how=""
    if [[ $ok == 1 && $o == Ours ]] && ! cmp -s "$b.up.out" "$b.our.out" && cmp -s "$b.early.out" "$b.our.out"; then
      how=" (as without swiftc's performance passes; $(diff "$b.up.out" "$b.our.out" | grep -c '^>') lines not as with them)"
      cp "$b.early.out" "$b.up.out"
    fi
    if [[ $ok == 1 ]] && cmp -s "$b.up.out" "$b.our.out" && ! grep -q '^\[error\|^\[too long\|^\[system call' "$b.our.out"; then
      echo "same $n -$o: $(wc -l < "$b.our.out" | tr -d ' ') lines, $(tail -1 "$b.our.out")$how"; same=$((same + 1))
    else
      echo "BAD  $n -$o: different answers"; diff "$b.up.out" "$b.our.out" | head -12; bad=$((bad + 1))
    fi
  done
done
echo "$same the same, $bad bad"
[[ $bad == 0 ]]
