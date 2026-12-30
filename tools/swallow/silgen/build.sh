#!/usr/bin/env bash
# Builds build/silgen/silgen (main.swift), the development tool of lib/silgen, in three
# parts, so that a change of lib/silgen costs seconds:
#   SwlFront   lib/swallow's front end with swift-syntax, optimised (minutes, 4 GB)
#   SwlMiddle  the checker, nativesil, siltext and silload
#   silgen     lib/silgen and main.swift
# HEAVY: a command in front of the first two, such as a machine-wide lock.
# OUT: another folder than build/silgen, to go on with that one meanwhile. ONLY=middle: no silgen.
set -euo pipefail
cd "$(dirname "$0")/../../.."
O=${OUT:-build/silgen}; T=tools/swallow/silgen; H=(${HEAVY:-})
# Only macOS has an SDK to name.
SDK=(); if command -v xcrun > /dev/null; then SDK=(-sdk "$(xcrun --show-sdk-path)"); fi
FLAGS=(-wmo -parse-as-library -package-name swallow -swift-version 5 ${SDK[@]+"${SDK[@]}"} -I "$O")
mkdir -p $O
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
# copy DIR PREFIX FILE...: the files as they are when compiled for Embedded Swift
copy() {
  local dir="$1" first="$2" f; shift 2; rm -rf "$dir"; mkdir -p "$dir"
  for f in "$@"; do
    { printf '%s' "$first"; sed 's/#if !hasFeature(Embedded)/#if false/; s/#if hasFeature(Embedded)/#if true/' "$f"; } > "$dir/$(echo "$f" | tr / _)"
  done
}
FRONT="@_spi(RawSyntax) @_spi(ExperimentalLanguageFeatures) @_spi(Compiler) @testable import SwlFront; "
# shellcheck disable=SC2046
if stale $O/libSwlFront.a "-O" $(ls lib/swallow/*.swift | grep -v 'swl_\(sema\|expr\|stmt\)') vendor/swift-syntax/Sources; then
  echo "building the front end"
  copy $O/src1 "" $(ls lib/swallow/*.swift | grep -v 'swl_\(sema\|expr\|stmt\)') $(cat lib/swallow/SRCS)
  ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" -O -Xfrontend -sil-verify-none -Xllvm -sil-disable-pass=copy-propagation -enable-testing -module-name SwlFront \
    -emit-module -emit-module-path $O/SwlFront.swiftmodule -emit-library -static -o $O/libSwlFront.a $O/src1/*.swift 2> $O/front.log || { grep error: $O/front.log; exit 1; }
  made $O/libSwlFront.a
fi
# shellcheck disable=SC2046
if stale $O/libSwlMiddle.a "${MIDDLE:-}" $(ls lib/swallow/swl_{sema,expr,stmt}*.swift) lib/nativesil/*.swift lib/siltext/*.swift lib/silload/*.swift vendor/swift-compiler-sources/Sources $O/libSwlFront.a; then
  echo "building the checker and SIL"
  copy $O/src2 "$FRONT" lib/swallow/swl_{sema,expr,stmt}*.swift lib/{nativesil,siltext,silload}/*.swift $(cat lib/nativesil/SRCS)
  ${H[@]+"${H[@]}"} swiftc "${FLAGS[@]}" ${MIDDLE:--Onone} -enable-testing -module-name SwlMiddle \
    -emit-module -emit-module-path $O/SwlMiddle.swiftmodule -emit-library -static -o $O/libSwlMiddle.a $O/src2/*.swift 2> $O/middle.log || { grep error: $O/middle.log; exit 1; }
  made $O/libSwlMiddle.a
fi
if [[ "${ONLY:-}" != middle ]] && stale $O/silgen "" lib/silgen/*.swift $T/main.swift $O/libSwlMiddle.a; then
  copy $O/src3 "$FRONT@testable import SwlMiddle; " lib/silgen/*.swift $T/main.swift
  swiftc "${FLAGS[@]}" -Onone -g -module-name silgen -import-objc-header hosttest/host.h $O/src3/*.swift $O/libSwlMiddle.a $O/libSwlFront.a -o $O/silgen 2> $O/silgen.log || { grep error: $O/silgen.log; exit 1; }
  made $O/silgen
fi
