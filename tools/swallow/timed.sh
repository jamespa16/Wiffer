#!/usr/bin/env bash
# timed.sh OUT COMMAND...: runs the command and writes to OUT how long it took and the most memory
# it had, on macOS and on Linux in the same words:
#   <seconds> real ...
#   <bytes>  maximum resident set size
# Its exit status is the command's.
out="$1"; shift
if [[ "$(uname -s)" == Darwin ]]; then exec /usr/bin/time -l -o "$out" "$@"; fi
/usr/bin/time -f '%e real %M' -o "$out" "$@"; rc=$?
# GNU time counts in KiB, and says first if the command failed.
awk '$2 == "real" { print $1 " real"; printf "%.0f  maximum resident set size\n", $3 * 1024 }' "$out" > "$out.tmp" && mv "$out.tmp" "$out"
exit $rc
