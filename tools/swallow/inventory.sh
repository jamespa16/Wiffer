#!/usr/bin/env bash
# SH0 inventories and baseline numbers (SELF_HOST_ROADMAP.md).
#   tools/swallow/inventory.sh        full build.sh run with a swiftc wrapper
#   tools/swallow/inventory.sh --analyze   only re-run the analysis
#
# build.sh stays untouched: a `swiftc` shim on PATH wraps every `-emit-ir`
# compile (the kernel and each /bin program). For each it
#   1. runs the real compile as-is, recording wall time and peak RSS
#      (build/swallow/baseline.tsv), and
#   2. repeats it with `-emit-sil` at -Osize (the final SIL) and at -Onone
#      (what the mandatory pipeline leaves), into build/swallow/sil/.
# analyze.py then writes tools/swallow/{reached,sil-insts,features}.txt.
# The step-2 compiles add to the wall time of the build, not to baseline.tsv.
set -euo pipefail
cd "$(dirname "$0")/../.."
W=build/swallow
if [[ "${1:-}" != --analyze ]]; then
  rm -rf "$W"; mkdir -p "$W/bin" "$W/sil"
  REAL="$(command -v swiftc)"
  cat > "$W/bin/swiftc" <<SHIM
#!/usr/bin/env bash
REAL="$REAL"; W="$PWD/$W"
args=("\$@"); out=""; emit=0
for ((i=0;i<\${#args[@]};i++)); do
  [[ "\${args[i]}" == -emit-ir ]] && emit=1
  [[ "\${args[i]}" == -o ]] && out="\${args[i+1]}"
done
if (( ! emit )); then exec "\$REAL" "\$@"; fi
name="\$(basename "\$out" .ll)"; name="\${name%.raw}"
s=\$(date +%s)
"$PWD/tools/swallow/timed.sh" "\$W/\$name.time" "\$REAL" "\$@"; rc=\$?
e=\$(date +%s)
rss=\$(awk '/maximum resident/{print \$1}' "\$W/\$name.time" 2>/dev/null)
printf '%s\t%s\t%s\n' "\$name" "\$((e-s))" "\${rss:-0}" >> "\$W/baseline.tsv"
(( rc == 0 )) || exit \$rc
for mode in Osize Onone; do
  a=(); for x in "\${args[@]}"; do
    case "\$x" in -emit-ir) a+=(-emit-sil);; -Osize) a+=(-\$mode);; *.ll) a+=("\$W/sil/\$name.\$mode.sil");; *) a+=("\$x");; esac
  done
  [[ "\$mode" == Onone ]] && a+=(-Onone)
  "\$REAL" "\${a[@]}" 2>/dev/null || echo "sil \$mode failed: \$name" >> "\$W/sil-failures.txt"
done
exit 0
SHIM
  chmod +x "$W/bin/swiftc"
  s=$(date +%s)
  PATH="$PWD/$W/bin:$PATH" WIFFER_COMPILER=upstream WIFFER_REBUILD=1 ./build.sh 2>&1 | tee "$W/build.log" | tail -5
  echo "total build.sh wall: $(( $(date +%s) - s )) s" | tee "$W/total.txt"
fi
python3 -B tools/swallow/analyze.py "$W"
