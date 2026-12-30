#!/usr/bin/env bash
# Builds the host tool `silroute` (main.swift) as one Embedded Swift module.
# Usage: build-silroute.sh [-Onone|-Osize|-O] [--silopt] [out]
# -O by default: the tool is run far more often than built, and takes a fifth to a third less time
# than with -Osize.
# --silopt: with lib/silopt, for `silroute object ... --optimize` and `--silgen`.
set -euo pipefail
cd "$(dirname "$0")/../../.."
OPT=-O
if [[ "${1:-}" == -O* ]]; then OPT="$1"; shift; fi
LIBS=(asm codegen nativesil siltext silload sillower) MORE=()
if [[ "${1:-}" == --silopt ]]; then LIBS+=(silopt); MORE=(-D SILOPT tools/swallow/silroute/silopt/*.swift lib/silopt/tests/silopt_{library,filecheck}.swift); shift; fi
OUT="${1:-build/tools/silroute}"
mkdir -p "$(dirname "$OUT")"
LINK=()
RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
case "$TRIPLE" in
  *apple*) EMB="$RES/embedded/$(echo "$TRIPLE" | sed 's/-apple-.*/-apple-macos/')"
    # Otherwise dyld binds every weak symbol, and each swift_retain goes through a stub.
    LINK=(-Xlinker -no_exported_symbols) ;;
  *) EMB="$RES/embedded/$TRIPLE" LINK=(-lm) ;; # libm is a library of its own on Linux
esac
SRCS=()
for l in "${LIBS[@]}"; do
  SRCS+=(lib/$l/*.swift)
  # shellcheck disable=SC2206
  if [[ -f lib/$l/SRCS ]]; then SRCS+=($(cat lib/$l/SRCS)); fi
done
swiftc -enable-experimental-feature Embedded -wmo -parse-as-library "$OPT" \
  -Xfrontend -disable-swift-specific-llvm-optzns \
  -module-name silroute -import-objc-header hosttest/host.h \
  "${SRCS[@]}" ${MORE[@]+"${MORE[@]}"} tools/swallow/silroute/*.swift tools/swallow/silroute/hostfiles/*.swift hosttest/runtime.swift \
  "$EMB/libswiftUnicodeDataTables.a" "$EMB/libswiftEmbeddedPlatformPOSIX.a" ${LINK[@]+"${LINK[@]}"} -o "$OUT"
