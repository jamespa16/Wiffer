#!/usr/bin/env bash
# The comparisons that are run by hand, because they take an hour or more and find other things
# than the fixed files do: generated programs, and the libraries' own host tests.
#
#   tools/swallow/oracle/generated.sh [SEED...] [libs[:LIB]...] [growth]
#
# SEED, a number: a program of each generator from it (pairs.py sN, rN, kN, oN and aN; declare.py N, cN, gN, hN
# and dN; mutate.py with one of the everyday files), about twenty minutes. libs: libtests.sh, for all
# or for one library. growth: growth.py, about ten minutes. Without arguments: 1, libs, growth.
# Take a seed that nobody has had. It needs the front end's library (`compare.sh build`,
# 8 GB if it isn't there), then about 2 GB.
#
# What each one prints is in build/oracle/generated. `silent`, what only swiftc refuses, and
# `differs`, another tree, are failures; `ours`, what only Swallow refuses, is to be looked at:
# lib/swallow/README.md names the known ones.
set -uo pipefail
cd "$(dirname "$0")/../../.."
T=tools/swallow/oracle; O=build/oracle; D=$O/generated; mkdir -p $D
status=0
[[ $# -gt 0 ]] || set -- 1 libs growth
for what in "$@"; do
  [[ "$what" =~ ^([0-9]+|libs(:.+)?|growth)$ ]] || { echo "'$what' is no seed, libs, libs:LIB or growth" >&2; exit 2; }
done
$T/compare.sh build || exit 1
[[ -f $O/Swift.usrs ]] || python3 $T/expressions.py usrs $O/Swift.usrs --stdlib "@$O/Swift.list" || exit 1

# generator NAME COMMAND...
generator() {
  local n="$1" bad=0 silent ours differs; shift
  "$@" > "$D/$n.log" 2>&1 || bad=1
  silent=$(grep -c '^silent:' "$D/$n.log"); ours=$(grep -c '^ours:' "$D/$n.log")
  # A line for each, or the count of facts.
  differs=$(grep -c '^differs:' "$D/$n.log"); [[ $differs != 0 ]] || differs=$(awk '/ different$/ { n += $(NF - 1) } END { print n + 0 }' "$D/$n.log")
  echo "$n: $silent silent, $differs different, $ours only ours$([[ $bad == 0 ]] || echo ", exit not 0")"
  grep '^silent:\|^differs:\|crashes\|^Traceback' "$D/$n.log" | head -5 | cut -c1-220
  # `ours` alone also makes a generator's exit 1; anything else that does is a failure.
  if (( silent + differs > 0 || (bad == 1 && ours == 0) )); then status=1; fi
}
for what in "$@"; do
  case "$what" in
  libs) $T/libtests.sh || status=1 ;;
  libs:*) $T/libtests.sh "${what#libs:}" || status=1 ;;
  growth) python3 $T/growth.py > $D/growth.log 2>&1; grep '^\*\|^no answer\|^Traceback' $D/growth.log | cut -c1-220; tail -1 $D/growth.log
    grep -q ' families grow faster ' $D/growth.log || status=1 ;;
  *)
    for form in "s$what" "r$what" "k$what" "o$what" "a$((what % 36))"; do generator "pairs-$form" python3 $T/pairs.py "$form"; done
    for seed in "$what" "c$what" "g$what" "h$what" "d$what"; do generator "declare-$seed" python3 $T/declare.py "$seed"; done
    files=(lib/swallow/tests/expr/everyday*.swift); file=$(basename "${files[$((what % ${#files[@]}))]}" .swift)
    generator "mutate-$file-$what" python3 $T/mutate.py "$file" "$what" ;;
  esac
done
exit $status
