#!/usr/bin/env bash
# traps.sh <workdir>: runs traps/bounds.swift, built by answers.sh with OPTS="Onone Ours" in
# <workdir>, for many shapes of loops and ranges. What our passes make of it must trap where
# the unoptimized program does, and nowhere else. Moving a check in front of a loop may lose
# output that comes before the trap, but not more than swiftc's own passes lose.
set -uo pipefail
W="$1" T="$1/bounds/traps"; mkdir -p "$T"
max=9223372036854775807 min=-9223372036854775808
same=0 bad=0 trapped=0 early=0 earlier=0
# From, to, more. Nothing with a range that lets a loop run (nearly) for ever.
ranges() {
  local n=$1
  for r in "0 0" "0 $n" "0 $((n + 1))" "1 $n" "-1 $n" "$n $((n + 1))" "$((n > 0 ? n - 1 : 0)) $n" "3 1" "$((max - 1)) $max" "$min $((min + 2))"; do
    for k in 0 1 $((n - 1)); do echo "$r $k"; done
  done
  echo "0 $n $max"; echo "0 $n $min"; echo "0 $n -1"; echo "2 $n -2"
}
for shape in ${SHAPES:-$(seq 0 42)}; do
  for n in 0 1 2 5; do
    while read -r x y k; do
      a="$shape $n $x $y $k"
      for o in Onone.up Ours.up Ours.our; do
        z=(); [[ $o == *.up ]] && z=(--foreign)
        # shellcheck disable=SC2086
        "$W/slwrun" ${z[@]+"${z[@]}"} "$W/bounds/$o.elf" $a > "$T/$o" 2> /dev/null
      done
      if grep -q '^\[error\|^\[too long\|^\[system call\|^\[stopped\|no such shape' "$T/Onone.up" "$T/Ours.our" "$T/Ours.up"; then
        echo "BAD  $a: $(tail -n 1 "$T/Onone.up" "$T/Ours.our" "$T/Ours.up" | tr '\n' ' ')"; bad=$((bad + 1)); continue
      fi
      want="$(cat "$T/Onone.up")" our="$(cat "$T/Ours.our")" up="$(cat "$T/Ours.up")"
      if [[ "$want" == "$our" ]]; then
        same=$((same + 1)); [[ "$want" == *"[trap]" ]] && trapped=$((trapped + 1))
      elif [[ "$want" == *"[trap]" && "$our" == *"[trap]" && "${want%"[trap]"}" == "${our%"[trap]"}"* && ${#our} -ge ${#up} && "$up" == *"[trap]" ]]; then
        early=$((early + 1)); trapped=$((trapped + 1))
      else
        echo "BAD  $a"; echo "  Onone: $want" | head -3; echo "  ours:  $our" | head -3; echo "  Osize: $up" | head -3; bad=$((bad + 1))
      fi
      [[ ${#up} -lt ${#our} && "$up" == *"[trap]" ]] && earlier=$((earlier + 1))
    done < <(ranges "$n")
  done
done
echo "$same the same as -Onone, $early trap before output that -Onone still has ($earlier times swiftc's passes do so and ours don't or less), $bad bad; $trapped of them trap"
[[ $bad == 0 ]]
