#!/usr/bin/env bash
# programs.sh [program...]: /bin programs, or ../silroute/answers/<program>.swift and cases/<program>.swift,
# from source by our compiler alone (build.sh's swallow)
# and by swiftc, both -Osize (LEVEL) and linked with wld, run in the interpreter (slwrun) with the same
# arguments, and what they say compared. Default: hello cat wc ls nc. programs.py does the
# same in QEMU with what this leaves in $W.
# OUT: where swallow is (build/silgen). TOOLS: where slwrun and wld are (built there if they
# aren't). HEAVY: a command in front of each compile. LIMIT: seconds for one of ours.
# FLAGS: more options for ours, such as --verify. LEVEL=-Onone: both without optimization
# (another W then: swiftc's objects stay there).
set -uo pipefail
cd "$(dirname "$0")/../../.."
LEVEL=${LEVEL:--Osize}; O=${OUT:-build/silgen} W=${W:-build/silgen/programs$([[ $LEVEL == -Onone ]] && echo .Onone)} H=(${HEAVY:-}); B=${TOOLS:-$W}
mkdir -p "$W" "$B"
[[ $# -gt 0 ]] || set -- hello cat wc ls nc
[[ -x "$B/slwrun" ]] || tools/swallow/silroute/run/build-run.sh "$B/slwrun" || exit 1
[[ -x "$B/wld" ]] || tools/wld/build-wld.sh "$B/wld" || exit 1
LIB=(user/libwiffer/*.swift abi/*.swift heap.swift)
SFLAGS=(-target x86_64-unknown-none-elf -enable-experimental-feature Embedded -enable-experimental-feature Extern -wmo "$LEVEL"
  -Xfrontend -disable-stack-protector -Xfrontend -disable-swift-specific-llvm-optzns)
OURS=() COPT=-Os; [[ $LEVEL == -Onone ]] && OURS=(-Onone) COPT=-O0
TABLES="$(swiftc -print-target-info -target x86_64-unknown-none-elf |
  sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a"
for f in start font; do clang -target x86_64-unknown-none-elf -c user/libwiffer/$f.S -o "$W/$f.o" || exit 1; done
seq 1 3000 | sed 's/$/ some words of text/' > "$W/text.txt"; printf 'no newline at the end' > "$W/short.txt"; : > "$W/empty.txt"
# The arguments of each run; a line is a run. slwrun reads the host's files and knows no
# directories or sockets: those are for programs.py.
runs() {
  case "$1" in
    cat) printf '%s\n' "" "$W/short.txt" "$W/text.txt $W/empty.txt $W/short.txt" "$W/missing $W/short.txt" "- $W/short.txt" ;;
    wc) printf '%s\n' "" "$W/text.txt" "$W/text.txt $W/empty.txt $W/short.txt" "$W/missing" ;;
    ls) printf '%s\n' "" "$W/missing /" ;;
    nc) printf '%s\n' "" "-v host 99999" "-l 0" "-l -v 80" "-v 10.0.2.2 80" "name 80" ;;
    *) printf '\n' ;;
  esac
}
code() { # the bytes of .text and .rodata
  python3 - "$1" <<'EOF'
import struct, sys
b = open(sys.argv[1], 'rb').read()
at, (size, n, names) = struct.unpack_from('<Q', b, 40)[0], struct.unpack_from('<HHH', b, 58)
s = [struct.unpack_from('<IIQQQQ', b, at + k * size) for k in range(n)]
name = lambda x: b[s[names][4] + x[0]:].split(b'\0', 1)[0]
print(sum(x[5] for x in s if name(x).startswith((b'.text', b'.rodata'))))
EOF
}
bad=0
for n; do
  D="$W/$n" M="user/$n/main.swift"; mkdir -p "$D"
  # The small programs of answers.sh, too. Top-level code is only allowed in main.swift.
  for f in {tools/swallow/silroute/answers,tools/swallow/compile/cases}/"$n.swift"; do
    if [[ ! -f "user/$n/main.swift" && -f "$f" ]]; then M="$D/main.swift"; cmp -s "$f" "$M" || cp "$f" "$M"; fi
  done
  # What swiftc's program should say where swiftc is wrong: written down, and swiftc isn't asked.
  E="tools/swallow/compile/cases/$n.expected" both=(up our); [[ -f "$E" ]] && both=(our)
  if [[ ! -f "$E" ]] && [[ ! -f "$D/up.o" || -n "$(find "$M" "${LIB[@]}" -newer "$D/up.o")" ]]; then
    if ! ${H[@]+"${H[@]}"} swiftc "${SFLAGS[@]}" -module-name "$n" -emit-ir "$M" "${LIB[@]}" -o "$D/up.ll" 2> "$D/up.log" ||
       ! clang -target x86_64-unknown-none-elf "$COPT" -fPIC -ffunction-sections -Wno-override-module -c "$D/up.ll" -o "$D/up.o" 2>> "$D/up.log"; then
      echo "BAD  $n: swiftc failed"; grep -m3 error: "$D/up.log"; bad=$((bad + 1)); continue
    fi
    rm -f "$D/up.ll"
  fi
  rm -f "$D/our.o" "$D/our.elf"
  # shellcheck disable=SC2086
  if ! SWALLOW_TIMES=1 ${H[@]+"${H[@]}"} perl -e 'alarm shift; exec @ARGV' "${LIMIT:-600}" "$O/swallow" ${OURS[@]+"${OURS[@]}"} ${FLAGS:-} -o "$D/our.o" --outline "$D/our.outline" \
    --stdlib "@$O/stdlib.list" --module "$n" "$M" "${LIB[@]}" > "$D/our.log" 2>&1 || [[ ! -f "$D/our.o" ]]; then
    echo "BAD  $n: no object"; grep -E '^after|^raw: |^canonical: .*[^s]$|^optimized: .*[^s]$|error|^not lowered|^no object|^can.t' "$D/our.log" | cut -c1-260 | head "-${N:-20}"; bad=$((bad + 1)); continue
  fi
  ok=1
  for k in "${both[@]}"; do
    "$B/wld" -T user/user.ld --gc-sections -z max-page-size=0x1000 "$D/$k.o" "$W/start.o" "$W/font.o" "$TABLES" -o "$D/$k.elf" > "$D/$k.link" 2>&1 || { echo "BAD  $n: link ($k)"; head -5 "$D/$k.link"; ok=0; }
  done
  [[ $ok == 1 ]] || { bad=$((bad + 1)); continue; }
  "$O/swallow" check "$D/our.outline" "$D/our.elf" > "$D/our.check" 2>&1 || { echo "BAD  $n: check"; head -5 "$D/our.check"; ok=0; }
  count=0
  while IFS= read -r args; do
    count=$((count + 1))
    for k in "${both[@]}"; do
      # The same argv[0] for both.
      cp "$D/$k.elf" "$D/$n"; z=(); [[ $k == up ]] && z=(--foreign)
      # shellcheck disable=SC2086
      perl -e 'alarm shift; exec @ARGV' 120 "$B/slwrun" ${z[@]+"${z[@]}"} "$D/$n" $args > "$D/$k.$count.out" 2> "$D/$k.$count.err" < /dev/null
    done
    [[ -f "$E" ]] && { cat "$E"; echo '[exit 0]'; } > "$D/up.$count.out"
    if ! cmp -s "$D/up.$count.out" "$D/our.$count.out"; then
      echo "BAD  $n $args: different answers"; diff "$D/up.$count.out" "$D/our.$count.out" | head -6; head -3 "$D/our.$count.err"; ok=0
    # What slwrun says at the end comes right behind the program's last byte.
    elif ! tail -1 "$D/our.$count.out" | grep -Eq '\[exit -?[0-9]+\]$'; then
      echo "BAD  $n $args: neither ends: $(tail -1 "$D/our.$count.out" | cut -c1-200)"; ok=0
    fi
  done < <(runs "$n")
  if [[ $ok == 1 ]]; then echo "same $n: $count runs; .text + .rodata swiftc $([[ -f "$E" ]] && echo "not asked" || code "$D/up.elf"), ours $(code "$D/our.elf")"; else bad=$((bad + 1)); fi
done
exit $((bad > 0))
