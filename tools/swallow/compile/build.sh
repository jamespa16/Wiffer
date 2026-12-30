#!/usr/bin/env bash
# Builds build/silgen/swallow (main.swift), the compiler without swiftc's front end: source to
# object, all in memory. For development, in parts and not Embedded, with those of
# tools/swallow/silgen/build.sh, which this runs first:
#   SwlBack    lib/silopt with upstream's optimizer, lib/asm, lib/codegen, lib/sillower
#   swallow    lib/silgen and this folder
# and stdlib.list, the library's files, for --stdlib.
# HEAVY: a command in front of the large parts. MIDDLE, BACK, LAST: other options than -Onone
# (-Onone -g) for the checker with SIL, the optimizer with the code generator, and the rest.
set -euo pipefail
cd "$(dirname "$0")/../../.."
O=${OUT:-build/silgen}; T=tools/swallow/compile; H=(${HEAVY:-})
# Only macOS has an SDK to name.
SDK=(); if command -v xcrun > /dev/null; then SDK=(-sdk "$(xcrun --show-sdk-path)"); fi
OUT=$O ONLY=middle bash tools/swallow/silgen/build.sh
FLAGS=(-wmo -parse-as-library -package-name swallow -swift-version 5 ${SDK[@]+"${SDK[@]}"} -I "$O")
# For --stdlib: what `git ls-files` lists, in the same order, but without git.
find vendor/swift-stdlib -name '*.swift' | LC_ALL=C sort > "$O/stdlib.list"
# stale OUT OPTIONS INPUT...: whether OUT was made from something else. By content, like build.sh's
# cache: after `git archive` or `cp -p` the times say nothing. `made OUT` notes what `stale` saw.
# (An OUT from before there were notes: by the times.)
stale() {
  local out="$1" options="$2"; shift 2
  KEY="$(find "$@" \( -name '*.swift' -o -name '*.a' \) -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum | { cat; echo "$options ${FLAGS[*]}"; } | shasum | cut -d' ' -f1)"
  if [[ -f "$out" && -f "$out.key" ]]; then [[ "$(cat "$out.key")" != "$KEY" ]]; else
    [[ ! -f "$out" || -n "$(find "$@" \( -name '*.swift' -o -name '*.a' \) -newer "$out" | head -1)" ]]; fi
}
made() { echo "$KEY" > "$1.key"; }
copy() {
  local dir="$1" first="$2" f; shift 2; rm -rf "$dir"; mkdir -p "$dir"
  for f in "$@"; do
    { printf '%s' "$first"; sed 's/#if !hasFeature(Embedded)/#if false/; s/#if hasFeature(Embedded)/#if true/' "$f"; } > "$dir/$(echo "$f" | tr / _)"
  done
}
FRONT="@_spi(RawSyntax) @_spi(ExperimentalLanguageFeatures) @_spi(Compiler) @testable import SwlFront; @testable import SwlMiddle; "
if stale $O/libSwlBack.a "${BACK:-}" lib/{silopt,asm,codegen,sillower}/*.swift vendor/swift-compiler-sources/Sources $O/libSwlMiddle.a; then
  echo "building the optimizer and the code generator"
  # shellcheck disable=SC2046
  copy $O/src4 "@testable import SwlMiddle; " lib/{silopt,asm,codegen,sillower}/*.swift $(cat lib/silopt/SRCS)
  ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" ${BACK:--Onone} -enable-testing -module-name SwlBack \
    -emit-module -emit-module-path $O/SwlBack.swiftmodule -emit-library -static -o $O/libSwlBack.a $O/src4/*.swift 2> $O/back.log || { grep error: $O/back.log | sort -u | head -40; exit 1; }
  made $O/libSwlBack.a
fi
if stale $O/swallow "${LAST:-}" lib/silgen/*.swift $T/*.swift tools/swallow/silroute/{hostfiles/*,silopt/outline,check}.swift $O/libSwlMiddle.a $O/libSwlBack.a; then
  copy $O/src5 "$FRONT@testable import SwlBack; " lib/silgen/*.swift $T/*.swift tools/swallow/silroute/{hostfiles/*,silopt/outline,check}.swift
  swiftc "${FLAGS[@]}" ${LAST:--Onone -g} -module-name swallow -import-objc-header hosttest/host.h $O/src5/*.swift $O/libSwlBack.a $O/libSwlMiddle.a $O/libSwlFront.a -o $O/swallow 2> $O/swallow.log || { grep error: $O/swallow.log | sort -u; exit 1; }
  made $O/swallow
fi
