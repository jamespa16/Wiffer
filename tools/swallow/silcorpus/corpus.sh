#!/usr/bin/env bash
# The SIL text corpus (SELF_HOST_ROADMAP.md SH5): the SIL that upstream swiftc
# prints for the kernel and every /bin program, compiled with build.sh's flags.
#   tools/swallow/silcorpus/corpus.sh                 every binary, forms Onone and Osize,
#                                                     and Raw for the RAW_PROGS below
#   tools/swallow/silcorpus/corpus.sh -f Raw js wc    these forms and binaries only
# Output (git-ignored): build/silcorpus/<form>/<binary>.sil.zst, and
# build/silcorpus/corpus.tsv: form, binary, text bytes, .zst bytes, lines,
# seconds, peak RSS in MB. A file that exists is kept unless -r is given.
#
#   Onone  -emit-sil -Onone   what the mandatory pipeline leaves
#   Osize  -emit-sil -Osize   the final SIL
#   Raw    -emit-silgen       SILGen's output, in ownership form
#
# build.sh stays untouched and is the only source of the flags: it runs once in
# build/silcorpus/mirror (a directory of symlinks to the tree, so the checkout's
# own build/ and its cache stamps are left alone) with a swiftc that only
# records each -emit-ir command line, which takes seconds.
#
# SILCORPUS_HEAVY=<command>: a wrapper for the compiles that need gigabytes
# (HEAVY_PROGS), e.g. a machine-wide lock. SILCORPUS_FLAGS: extra swiftc flags.
set -euo pipefail
cd "$(dirname "$0")/../../.."
C=build/silcorpus
RAW_PROGS=" hello args wc hexdump cat ls nc fetch "
HEAVY_PROGS=" kernel js browse vktest vkcompute vkspin "
FORMS=(); REDO=0
while [[ "${1:-}" == -* ]]; do case "$1" in
  -f) FORMS+=("$2"); shift 2;;
  -r) REDO=1; shift;;
  *) echo "usage: corpus.sh [-r] [-f Onone|Osize|Raw]... [binary...]" >&2; exit 2;;
esac; done
FORMS_GIVEN=${#FORMS[@]}
(( FORMS_GIVEN )) || FORMS=(Onone Osize Raw)
mkdir -p "$C"

# 1. Record the command lines.
record() {
  local M="$C/mirror" B="$C/bin" real f t
  real="$(command -v swiftc)"
  rm -rf "$M" "$B" "$C/cmd"; mkdir -p "$M/build" "$B" "$C/cmd"
  for f in *; do [[ "$f" == build ]] || ln -s "$PWD/$f" "$M/$f"; done
  cat > "$B/swiftc" <<SHIM
#!/usr/bin/env bash
emit=0; out=""; prev=""
for x in "\$@"; do
  [[ "\$x" == -emit-ir ]] && emit=1
  [[ "\$prev" == -o ]] && out="\$x"
  prev="\$x"
done
(( emit )) || exec "$real" "\$@"
n="\$(basename "\$out" .ll)"; n="\${n%.raw}"
printf '%s\n' "\$@" > "$PWD/$C/cmd/\$n"; : > "\$out"
SHIM
  # What build.sh runs on the (empty) results. cp ends the run: after the user
  # programs comes packaging, and it must not write through the symlinks.
  for t in clang ld.lld llvm-nm llvm-objdump; do
    printf '#!/usr/bin/env bash\n[[ "${1:-}" == --version ]] && exec "%s" --version\nexit 0\n' "$(command -v $t)" > "$B/$t"
  done
  printf '#!/usr/bin/env bash\nexit 1\n' > "$B/cp"
  chmod +x "$B"/*
  PATH="$PWD/$B:$PATH" WIFFER_COMPILER=upstream "$M/build.sh" > "$C/record.log" 2>&1 || true
  grep -q '^OK: user programs' "$C/record.log" || { echo "corpus.sh: recording failed: $C/record.log" >&2; exit 1; }
  rm -rf "$M" "$B"
}
record

# Smallest first (by source bytes), so there is something to work on early.
if (( $# )); then PROGS=("$@"); else
  PROGS=($(for f in "$C"/cmd/*; do
    printf '%s %s\n' "$(grep '\.swift$' "$f" | xargs cat | wc -c)" "$(basename "$f")"; done | sort -n | awk '{print $2}'))
fi

# 2. Emit.
emit() { # <form> <binary>
  local form="$1" p="$2" out="$C/$1/$2.sil.zst" x mode=() a=()
  [[ -f "$C/cmd/$p" ]] || { echo "corpus.sh: no such binary: $p" >&2; return 1; }
  [[ -f "$out" && "$REDO" == 0 ]] && return 0
  case "$form" in
    Onone) mode=(-emit-sil -Onone);; Osize) mode=(-emit-sil -Osize);; Raw) mode=(-emit-silgen -Onone);;
    *) echo "corpus.sh: no such form: $form" >&2; return 1;;
  esac
  while IFS= read -r x; do case "$x" in
    -emit-ir|-Osize|-o|*.ll) ;; *) a+=("$x");;
  esac; done < "$C/cmd/$p"
  mkdir -p "$C/$form"
  local run=(); [[ "$HEAVY_PROGS" == *" $p "* && -n "${SILCORPUS_HEAVY:-}" ]] && run=($SILCORPUS_HEAVY)
  # With a bridging header (the kernel) the driver runs two jobs and puts what
  # they print on stderr, so `-o -` gives nothing: go through a file. The module
  # is `main` as in build.sh, which the name of that file would change.
  local to=-
  if [[ " ${a[*]} " == *" -import-objc-header "* ]]; then
    to="$C/$form.$p.sil"
    [[ " ${a[*]} " == *" -module-name "* ]] || a+=(-module-name main)
  fi
  if ! { ${run[@]+"${run[@]}"} /usr/bin/time -l -o "$C/time.$form.$p" swiftc "${a[@]}" "${mode[@]}" ${SILCORPUS_FLAGS:-} -o "$to" \
           2> "$C/err.$form.$p" && { [[ "$to" == - ]] || { cat "$to" && rm -f "$to"; }; }; } |
       tee >(wc -lc > "$C/wc.$form.$p") | zstd -q -3 -f -o "$out.tmp"; then
    echo "FAIL $form/$p: see $C/err.$form.$p" >&2; rm -f "$out.tmp"; return 1
  fi
  mv "$out.tmp" "$out"; while [[ ! -s "$C/wc.$form.$p" ]]; do sleep 0.1; done
  # One line per file; a redone one replaces its line. (The time is the
  # compiler's own, without waiting for SILCORPUS_HEAVY.)
  touch "$C/corpus.tsv"
  awk -F'\t' -v f="$form" -v p="$p" '!($1==f && $2==p)' "$C/corpus.tsv" > "$C/corpus.tmp"; mv "$C/corpus.tmp" "$C/corpus.tsv"
  [[ -s "$C/wc.$form.$p" ]] && (( $(awk '{print $2}' "$C/wc.$form.$p") > 0 )) || { echo "FAIL $form/$p: no output" >&2; rm -f "$out"; return 1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$form" "$p" "$(awk '{print $2}' "$C/wc.$form.$p")" "$(wc -c < "$out" | tr -d ' ')" \
    "$(awk '{print $1}' "$C/wc.$form.$p")" "$(awk '/ real/{printf "%d", $1+0.5; exit}' "$C/time.$form.$p")" \
    "$(awk '/maximum resident/{r=$1; if (r>1e7) r/=1048576; else r/=1024; printf "%d", r}' "$C/time.$form.$p")" | tee -a "$C/corpus.tsv"
  rm -f "$C/wc.$form.$p" "$C/time.$form.$p" "$C/err.$form.$p"
}
status=0
for p in "${PROGS[@]}"; do
  for form in "${FORMS[@]}"; do
    (( FORMS_GIVEN || $# )) || [[ "$form" != Raw || "$RAW_PROGS" == *" $p "* ]] || continue
    emit "$form" "$p" || status=1
  done
done
exit $status
