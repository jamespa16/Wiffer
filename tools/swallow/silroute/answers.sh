#!/usr/bin/env bash
# answers.sh <stdlib.decls> <workdir> [program.swift...]: programs built by swiftc and by
# silroute from swiftc's SIL, run in the interpreter (slwrun), and what they say compared.
# Each is one file on top of libwiffer; default: answers/*.swift and user/hello.
# Needs silroute, slwrun and wld in <workdir> (build-silroute.sh, run/build-run.sh,
# tools/wld/build-wld.sh). OPTS: "Osize Onone" or one of them; "Ours" is -Osize with
# lib/silopt's passes in place of swiftc's performance pipeline (a silroute built with --silopt).
# "Silgen" is -Onone with all passes of lib/silopt from swiftc's raw SIL (-emit-silgen), checked
# against what the passes made, since specialised functions have other names than swiftc's;
# STDLIB_SIL: the standard library's functions for that (lib/silopt/README.md, SILOPT_STDLIB).
# HEAVY: a command in front of the optimizing compiles.
set -uo pipefail
export LC_ALL=C # comm wants the order that sort made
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
    b="$W/$n/$o"; H=(${HEAVY:-}); c=-Os; [[ $o == Onone || $o == Silgen ]] && H=() c=-O0
    level="-$o" early=() ours=() plain=() from="$b.sil" s="$b.sil"
    if [[ $o == Silgen ]]; then
      level=-Onone from="$b.raw.sil" s="$b.outline" ours=(--silgen "${STDLIB_SIL:?}" --outline "$b.outline")
      # The text of a call of `BinaryInteger.init` leaves open which: positions tell.
      { swiftc "${FLAGS[@]}" -Onone -module-name "$n" -emit-silgen "$W/$n/main.swift" "${LIB[@]}" -o "$b.plain.sil" &&
        swiftc "${FLAGS[@]}" -Onone -module-name "$n" -emit-silgen -Xllvm -sil-print-debuginfo "$W/$n/main.swift" "${LIB[@]}" -o "$b.pos.sil" &&
        python3 -I tools/swallow/silcorpus/label_requirements.py "$b.pos.sil" < "$b.plain.sil" > "$from"; } 2> "$b.log" || { echo "BAD  $n -$o: -emit-silgen failed"; bad=$((bad + 1)); continue; }
    fi
    [[ $o == Ours ]] && level=-Osize early=(-Xfrontend -disable-sil-perf-optzns) s="$b.outline" ours=(--optimize --outline "$b.outline")
    if ! ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" "$level" ${early[@]+"${early[@]}"} -module-name "$n" -emit-sil "$W/$n/main.swift" "${LIB[@]}" -o "$b.sil" 2> "$b.log" ||
       ! ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" "$level" -module-name "$n" -emit-ir "$W/$n/main.swift" "${LIB[@]}" -o "$b.up.ll" 2>> "$b.log" ||
       ! clang -target x86_64-unknown-none-elf "$c" -fPIC -Wno-override-module -c "$b.up.ll" -o "$b.up.o" 2>> "$b.log"; then
      echo "BAD  $n -$o: swiftc failed"; grep -m3 'error:' "$b.log"; bad=$((bad + 1)); continue
    fi
    [[ $o == Onone || $o == Silgen ]] && plain=(--no-inline)
    if ! "$W/silroute" object "$DECLS" "$from" "$b.our.o" --verify ${plain[@]+"${plain[@]}"} ${ours[@]+"${ours[@]}"} > "$b.our.log" 2>&1; then
      echo "BAD  $n -$o: not lowered"; sed -n '/^not lowered/,$p' "$b.our.log" | cut -c1-220 | head -40; bad=$((bad + 1)); continue
    fi
    ok=1
    for k in up our; do
      "$W/wld" "${LINK[@]}" "$b.$k.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$b.$k.elf" > "$b.$k.link" 2>&1 || { echo "BAD  $n -$o: link ($k)"; head -3 "$b.$k.link"; ok=0; continue; }
      z=(); [[ $k == up ]] && z=(--foreign)
      "$W/slwrun" ${z[@]+"${z[@]}"} "$b.$k.elf" > "$b.$k.out" 2> "$b.$k.err"
    done
    [[ $ok == 1 ]] || { bad=$((bad + 1)); continue; }
    if ! "$W/silroute" check "$s" "$b.our.elf" > "$b.check" 2>&1; then
      echo "BAD  $n -$o: check failed"; head -5 "$b.check"; ok=0
    fi
    # What a destroyer frees, and how much, is only to be seen before the back end inlines
    # swift_deallocClassInstance: the same program without that.
    if ! SILROUTE_BOXES="$b.boxes" "$W/silroute" object "$DECLS" "$from" "$b.box.o" --no-inline ${ours[@]+"${ours[@]}"} > "$b.box.log" 2>&1 ||
       ! tools/swallow/silroute/boxes.py "$b.boxes" "$b.box.o" > "$b.boxcheck" 2>&1; then
      echo "BAD  $n -$o: what closures and boxes release"; head -5 "$b.boxcheck" | cut -c1-400; ok=0
    fi
    if grep -q '^@keypath' "$b.up.ll" && ! tools/swallow/silroute/keypaths.py "$b.up.ll" "$b.our.o" > "$b.keypaths" 2>&1; then
      echo "BAD  $n -$o: other key path objects"; head -5 "$b.keypaths" | cut -c1-400; ok=0
    fi
    if cmp -s "$b.up.out" "$b.our.out" && ! grep -q '^\[error\|^\[too long\|^\[system call' "$b.our.out"; then
      [[ $ok == 1 ]] || { echo "     (but the same answers)"; bad=$((bad + 1)); continue; }
      echo "same $n -$o: $(wc -l < "$b.our.out" | tr -d ' ') lines, $(tail -1 "$b.our.out")"; same=$((same + 1))
    else
      echo "BAD  $n -$o: different answers"; diff "$b.up.out" "$b.our.out" | head -12; bad=$((bad + 1))
    fi
  done
done
trap_in() { # <elf> <function> <out>: the same program, but the function starts with ud2
  python3 - "$1" "$2" "$3" <<'EOF'
import struct, subprocess, sys
b = bytearray(open(sys.argv[1], 'rb').read())
at = [int(l.split()[0], 16) for l in subprocess.check_output(['llvm-nm', sys.argv[1]], text=True).splitlines() if l.split()[-1] == sys.argv[2]]
start, size, n = struct.unpack_from('<Q', b, 32)[0], *struct.unpack_from('<HH', b, 54)
for k in range(n):
    kind, _, offset, address, _, length = struct.unpack_from('<IIQQQQ', b, start + k * size)
    if at and kind == 1 and address <= at[0] < address + length:
        b[offset + at[0] - address:offset + at[0] - address + 2] = b'\x0f\x0b'
        open(sys.argv[3], 'wb').write(b)
EOF
}
# And `check` must see what is wrong: the last program's SIL against a program in which one
# function has another name, and one whose body became a trap.
if [[ $bad == 0 ]]; then
  # Not in a function that `main` inlines: one it refers to, and that the program has.
  called() { sed -n '/^sil .*@main /,/^}/s/.*function_ref @\([^ ]*\) .*/\1/p' "$1" |
    while IFS= read -r f; do llvm-nm --defined-only "$b.our.elf" | awk '{print $NF}' | grep -qxF "$f" && echo "$f" && break; done; }
  g="$(called "$s")" f="$(called "$b.sil")"
  F="$g" perl -pe 's/\@\Q$ENV{F}\E(?![\w\$])/\@$ENV{F}renamed/g' "$s" > "$b.bad1.sil"
  F="$f" perl -ne 'if ($in) { if (/^}/) { $in = 0; print "  unreachable\n}\n" } elsif (/^bb0/) { print } next } print; $in = 1 if /^sil .*\@\Q$ENV{F}\E :.*\{/' "$b.sil" > "$b.bad2.sil"
  if [[ $o == Ours || $o == Silgen ]]; then
    # The passes would move or inline the trap: ud2 goes into the finished program.
    f="$g"; trap_in "$b.our.elf" "$f" "$b.bad2.elf"
  else
    # (With --no-inline, or the trap is.)
    "$W/silroute" object "$DECLS" "$b.bad2.sil" "$b.bad2.o" --no-inline > "$b.bad2.log" 2>&1 &&
      "$W/wld" "${LINK[@]}" "$b.bad2.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$b.bad2.elf" 2>&1
  fi
  for k in "$g $b.bad1.sil $b.our.elf and isn't there" "$f $s $b.bad2.elf no more than a trap"; do
    read -r f x y z <<< "$k"
    if [[ ! -f "$y" ]]; then
      echo "BAD  check: no program to look at with $f wrong"; tail -3 "$b.bad2.log" 2> /dev/null; bad=$((bad + 1))
    elif ! "$W/silroute" check "$x" "$y" > "$b.bad.check" 2>&1 && grep -q "$z.*@$f" "$b.bad.check"; then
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
for o in Osize Ours; do
c="$W/classes/$o" s="$W/classes/$o.sil" ours=()
[[ $o == Ours ]] && s="$c.outline" ours=(--optimize --outline "$c.lost.outline")
if [[ $bad == 0 && -f "$c.our.elf" ]]; then
  # The functions that went away, with the lists of them.
  if "$W/silroute" check "$s" "$c.our.elf" | grep -q '; [1-9][0-9]* uses in code that is never reached;'; then
    cp "$c.our.elf" "$c.lost.elf"; cp "$c.our.o.inlined" "$c.lost.o.inlined"; : > "$c.lost.o.unreached"
    gone="$(comm -23 <(cut -f2 "$c.our.o.unreached" | sort -u) <(llvm-nm --defined-only "$c.our.elf" | awk '{print $NF}' | sort -u) |
      while IFS= read -r f; do grep -qF "@$f : " "$s" && echo "$f" && break; done)"
    lost "-$o: no list of what is unreachable" "$s" "$c.lost.elf" "$gone"
  else echo "BAD  check -$o: nothing in classes is unreachable any more: another example is needed"; bad=$((bad + 1)); fi
  # The calls of one function taken out of the SIL: one that returns nothing, that only main
  # calls, and that the program has.
  llvm-nm --defined-only "$c.our.elf" | awk '{print $NF}' | sort -u > "$c.lost.there"
  f="$(perl -e '
    open(T, shift); while (<T>) { chomp; $there{$_} = 1 }
    while (<>) { while (/function_ref \@(\S+) :/g) { $n{$1}++ } $sil{$1} = 1 if /^sil .*?\@(\S+) : .*\{/; ($in, %r) = (/\@main / ? 1 : 0) if /^sil /;
      $r{$1} = $2 if /^  (%\d+) = function_ref \@(\S+) :/; /^  %\d+ = apply (%\d+)\(.*-> \(\)/ && $in && defined $r{$1} or next; $n{$r{$1}}--; push @c, delete $r{$1} }
    for (@c) { if ($n{$_} == 0 && $sil{$_} && $there{$_}) { print; last } }' "$c.lost.there" "$c.sil")"
  F="$f" perl -pe '$r = $1 if /^  (%\d+) = function_ref \@\Q$ENV{F}\E :/; $r = "" if /^\}/; s/^(  %\d+ = )apply \Q$r\E\(.*/$1tuple ()/ if $r;' "$c.sil" > "$c.lost.sil"
  if [[ -n "$f" ]] && "$W/silroute" object "$DECLS" "$c.lost.sil" "$c.lost.o" ${ours[@]+"${ours[@]}"} > "$c.lost.log" 2>&1 &&
     "$W/wld" "${LINK[@]}" "$c.lost.o" "$W/start.o" "$W/font.o" "$W/extra.o" "$TABLES" -o "$c.lost.elf" >> "$c.lost.log" 2>&1; then
    lost "-$o: a call that is gone" "$s" "$c.lost.elf" "$f"
  else echo "BAD  check: no program without the call of '$f'"; tail -3 "$c.lost.log"; bad=$((bad + 1)); fi
  rm -f "$c".lost*
fi
done
# And boxes.py must see a destroyer that isn't its box's: of another size, and one that
# releases something at another offset.
for o in ${OPTS:-Osize Onone}; do
  c="$W/classes/$o"; [[ $bad == 0 && -s "$c.boxes" ]] || continue
  for k in size reference; do
    K="$k" perl -pe 'if (!$done && /swift_release/) { $done = 1; $ENV{K} eq "size" ? s/\t(\d+)\t/"\t" . ($1 + 8) . "\t"/e : s/(\d+):swift_release/($1 + 8) . ":swift_release"/e }' "$c.boxes" > "$c.bad.boxes"
    if ! cmp -s "$c.boxes" "$c.bad.boxes" && ! tools/swallow/silroute/boxes.py "$c.bad.boxes" "$c.box.o" > "$c.bad.check" 2>&1 && grep -q ' 1 WRONG' "$c.bad.check"; then
      echo "same check: -$o: a box's destroyer with another $k: found"; same=$((same + 1))
    else echo "BAD  check: -$o: a box's destroyer with another $k: not found"; tail -2 "$c.bad.check" | cut -c1-300; bad=$((bad + 1)); fi
  done
  rm -f "$c".bad.*
done
# A function that is only a trap after what it uses was inlined is no mistake, but one that
# branches, or uses something that does more, is.
trap_only() { # <what> <the lines of f in SIL> <found?>
  local d="$W/trap" said=0
  printf 'sil @main : {\n  %%1 = function_ref @f // user\n  return \n}\nsil @f : {\n%b  return \n}\nsil @stop : {\n}\nsil @works : {\n  return \n}\n' "$2" > "$d.sil"
  "$W/silroute" check "$d.sil" "$d.elf" > "$d.check" 2>&1 || said=1
  if [[ $said == "$3" && ($3 == 0 || "$(grep -c 'no more than a trap.*@f$' "$d.check")" == 1) ]] && grep -q 'functions of the SIL' "$d.check"; then echo "same check: a trap $1"; same=$((same + 1))
  else echo "BAD  check: a trap $1"; head -4 "$d.check"; bad=$((bad + 1)); fi
}
printf '.globl main,wiffer_init,wiffer_exit\n.type main,@function\nmain: call f\nwiffer_init: wiffer_exit: ret\n.size main,6\n.type f,@function\nf: ud2\n.size f,2\n' |
  clang -target x86_64-unknown-none-elf -x assembler -c - -o "$W/trap.o"
"$W/wld" "${LINK[@]}" "$W/trap.o" "$W/start.o" "$W/font.o" "$TABLES" -o "$W/trap.elf"
printf 'stop\nworks\n' > "$W/trap.o.inlined"
u='  %1 = function_ref @'
trap_only "that was inlined" "${u}stop // user\n" 0
trap_only "behind a branch" "bb1:\n${u}stop // user\n" 1
trap_only "after another call" "${u}works // user\n${u}stop // user\n" 1
trap_only "after a store" "  store %0 to %1\n${u}stop // user\n" 1
trap_only "in place of a call" "${u}works // user\n" 1
trap_only "in place of a value" "" 1
rm -f "$W"/trap.*
echo "$same the same, $bad bad"
[[ $bad == 0 ]]
