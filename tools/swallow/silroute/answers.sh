#!/usr/bin/env bash
# answers.sh <stdlib.decls> <workdir> [program.swift...]: programs built by swiftc and by
# silroute from swiftc's SIL, run in the interpreter (slwrun), and what they say compared.
# Each is one file on top of libwiffer; default: answers/*.swift and user/hello.
# Needs silroute, slwrun and wld in <workdir> (build-silroute.sh, run/build-run.sh,
# tools/wld/build-wld.sh). OPTS: "Osize Onone" or one of them; "Ours" is -Osize with
# lib/silopt's passes in place of swiftc's performance pipeline (a silroute built with --silopt).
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
    if ! "$W/silroute" object "$DECLS" "$b.sil" "$b.our.o" --verify ${ours[@]+"${ours[@]}"} > "$b.our.log" 2>&1; then
      echo "BAD  $n -$o: not lowered"; sed -n '/^not lowered/,$p' "$b.our.log" | cut -c1-220 | head -40; bad=$((bad + 1)); continue
    fi
    ok=1
    for k in up our; do
      "$W/wld" "${LINK[@]}" "$b.$k.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$b.$k.elf" > "$b.$k.link" 2>&1 || { echo "BAD  $n -$o: link ($k)"; head -3 "$b.$k.link"; ok=0; continue; }
      z=(); [[ $k == up ]] && z=(--foreign)
      "$W/slwrun" ${z[@]+"${z[@]}"} "$b.$k.elf" > "$b.$k.out" 2> "$b.$k.err"
    done
    [[ $ok == 0 ]] || "$W/silroute" check "$b.sil" "$b.our.elf" > "$b.check" 2>&1 || { echo "BAD  $n -$o: check"; head -5 "$b.check"; ok=0; }
    if [[ $ok == 1 ]] && cmp -s "$b.up.out" "$b.our.out" && ! grep -q '^\[error\|^\[too long\|^\[system call' "$b.our.out"; then
      echo "same $n -$o: $(wc -l < "$b.our.out" | tr -d ' ') lines, $(tail -1 "$b.our.out")"; same=$((same + 1))
    else
      echo "BAD  $n -$o: different answers"; diff "$b.up.out" "$b.our.out" | head -12; bad=$((bad + 1))
    fi
  done
done
# And `check` must see what is wrong: the last program's SIL against a program in which one
# function has another name, and one whose body became a trap.
if [[ $bad == 0 ]]; then
  # Not in a function that `main` inlines: one it refers to.
  f="$(sed -n '/^sil .*@main /,/^}/s/.*function_ref @\([^ ]*\) .*/\1/p' "$b.sil" | head -1)"
  F="$f" perl -pe 's/\@\Q$ENV{F}\E(?![\w\$])/\@$ENV{F}renamed/g' "$b.sil" > "$b.bad1.sil"
  F="$f" perl -ne 'if ($in) { if (/^}/) { $in = 0; print "  unreachable\n}\n" } elsif (/^bb0/) { print } next } print; $in = 1 if /^sil .*\@\Q$ENV{F}\E :.*\{/' "$b.sil" > "$b.bad2.sil"
  "$W/silroute" object "$DECLS" "$b.bad2.sil" "$b.bad2.o" > "$b.bad2.log" 2>&1 &&
    "$W/wld" "${LINK[@]}" "$b.bad2.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$b.bad2.elf" 2>&1
  for k in "$b.bad1.sil $b.our.elf and isn't there" "$b.sil $b.bad2.elf no more than a trap"; do
    read -r x y z <<< "$k"
    if [[ -f "$y" ]] && ! "$W/silroute" check "$x" "$y" > "$b.bad.check" 2>&1 && grep -q "$z.*@$f" "$b.bad.check"; then
      echo "same check: $(grep -m1 "$z.*@$f" "$b.bad.check" | cut -c1-120)"; same=$((same + 1))
    else
      echo "BAD  check sees nothing wrong with $f in $y"; bad=$((bad + 1))
    fi
  done
  rm -f "$b".bad*
fi
# A function that is only used where the back end proved that nothing gets is no mistake
# (program.o.unreached). It is one without that list, and it is one if a call is simply gone.
lost() { # <what> <sil> <elf> <callee>
  if "$W/silroute" check "$2" "$3" > "$c.lost.check" 2>&1; then echo "BAD  check: $1: nothing found"; bad=$((bad + 1))
  elif grep -qF "a function is used and isn't there" "$c.lost.check" && grep -qF "@$4 in @" "$c.lost.check"; then echo "same check: $1: found"; same=$((same + 1))
  else echo "BAD  check: $1: not what it found"; head -3 "$c.lost.check"; bad=$((bad + 1)); fi
}
c="$W/classes/Osize"
if [[ $bad == 0 && -f "$c.our.elf" ]]; then
  # The functions that went away, with the lists of them.
  if "$W/silroute" check "$c.sil" "$c.our.elf" | grep -q '; [1-9][0-9]* uses in code that is never reached;'; then
    cp "$c.our.elf" "$c.lost.elf"; : > "$c.lost.o.unreached"
    gone="$(comm -23 <(cut -f2 "$c.our.o.unreached" | sort -u) <(llvm-nm --defined-only "$c.our.elf" | awk '{print $NF}' | sort -u) |
      while IFS= read -r f; do grep -qF "sil shared @$f : " "$c.sil" || grep -qF "@$f : " "$c.sil" && echo "$f" && break; done)"
    lost "no list of what is unreachable" "$c.sil" "$c.lost.elf" "$gone"
  else echo "BAD  check: nothing in classes is unreachable any more: another example is needed"; bad=$((bad + 1)); fi
  # One call taken out of the SIL, the only one of its function, which returns nothing.
  f="$(perl -e '
    while (<>) { while (/function_ref \@(\S+) :/g) { $n{$1}++ } $sil{$1} = 1 if /^sil .*?\@(\S+) : .*\{/; $in = /\@main / ? 1 : 0 if /^sil /;
      $r{$1} = $2 if /^  (%\d+) = function_ref \@(\S+) :/; push @c, $r{$1} if /^  %\d+ = apply (%\d+)\(.*-> \(\)/ && $in }
    for (@c) { if (defined $_ && $n{$_} == 1 && $sil{$_}) { print; last } }' "$c.sil")"
  F="$f" perl -pe '$r = $1 if /^  (%\d+) = function_ref \@\Q$ENV{F}\E :/; $r = "" if /^\}/; s/^(  %\d+ = )apply \Q$r\E\(.*/$1tuple ()/ if $r;' "$c.sil" > "$c.lost.sil"
  if [[ -n "$f" ]] && "$W/silroute" object "$DECLS" "$c.lost.sil" "$c.lost.o" > "$c.lost.log" 2>&1 &&
     "$W/wld" "${LINK[@]}" "$c.lost.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$c.lost.elf" >> "$c.lost.log" 2>&1; then
    lost "a call that is gone" "$c.sil" "$c.lost.elf" "$f"
  else echo "BAD  check: no program without the call of '$f'"; tail -3 "$c.lost.log"; bad=$((bad + 1)); fi
  rm -f "$c".lost*
fi
echo "$same the same, $bad bad"
[[ $bad == 0 ]]
