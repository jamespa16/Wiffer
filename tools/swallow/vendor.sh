#!/usr/bin/env bash
# Reproduces vendor/ from pinned upstream checkouts (SELF_HOST_ROADMAP.md SH0).
#   tools/swallow/vendor.sh <swift-checkout> <swift-syntax-checkout>
# Fetch the checkouts into a scratch dir OUTSIDE the repo (downloads are
# untrusted data), at the commits in vendor/*/SOURCE:
#   git init swift && cd swift && git remote add o https://github.com/swiftlang/swift.git
#   git fetch --depth 1 o 2b0c27dbdd76ed8b7b5b82bc52980f13bcb8a85d && git checkout FETCH_HEAD
#   git clone --depth 1 --branch swift-DEVELOPMENT-SNAPSHOT-2026-11-01-a \
#       https://github.com/swiftlang/swift-syntax.git
# Re-running overwrites the vendored files, then re-apply vendor/*/PATCHES.md.
# SOURCE, LICENSE.txt and PATCHES.md are checked in and left alone.
set -euo pipefail
SW="${1:?swift checkout}"; SS="${2:?swift-syntax checkout}"
cd "$(dirname "$0")/../.."
V=vendor
cp_tree() { # src dst  (no .docc, no CMake files, no hidden files)
  mkdir -p "$2"
  rsync -a --delete --exclude '*.docc' --exclude 'CMakeLists.txt' --exclude '.*' "$1/" "$2/"
}

# --- swift-stdlib: the EMBEDDED list of stdlib/public/core, gyb expanded ----
D=$V/swift-stdlib/core; rm -rf "$D"; mkdir -p "$D"
# Upstream also appends files to the embedded list outside split_embedded_sources
# (SIMDVector.swift, EmbeddedRuntime.swift, ...).
{ awk '/^split_embedded_sources/,/^\)/' "$SW/stdlib/public/core/CMakeLists.txt" |
    awk '$1=="EMBEDDED"{print $2}'
  awk '/^ *list\(APPEND SWIFTLIB_EMBEDDED_SOURCES/,/\)/' "$SW/stdlib/public/core/CMakeLists.txt" |
    grep -oE '[A-Za-z0-9_+]+\.swift'
} > $V/swift-stdlib/EMBEDDED_SOURCES.txt
while read -r f; do
  mkdir -p "$D/$(dirname "$f")"
  case "$f" in
    *.gyb) PYTHONPATH="$SW/utils" python3 -B "$SW/utils/gyb.py" -DCMAKE_SIZEOF_VOID_P=8 \
             -o "$D/${f%.gyb}" "$SW/stdlib/public/core/$f" ;;
    *) cp "$SW/stdlib/public/core/$f" "$D/$f" ;;
  esac
done < $V/swift-stdlib/EMBEDDED_SOURCES.txt
cp "$SW/stdlib/public/core/GroupInfo.json" "$D/" 2>/dev/null || true

# --- swift-syntax ------------------------------------------------------------
for m in SwiftSyntax SwiftParser SwiftOperators SwiftDiagnostics SwiftBasicFormat \
         SwiftParserDiagnostics SwiftIfConfig SwiftLexicalLookup _SwiftSyntaxCShims; do
  cp_tree "$SS/Sources/$m" $V/swift-syntax/Sources/$m
done
cp_tree "$SS/Tests/SwiftParserTest" $V/swift-syntax/Tests/SwiftParserTest
# The parts of non-vendored modules the parser tests use
# (tools/swallow/parsertests transforms them along with the tests).
mkdir -p $V/swift-syntax/Tests/Support
for f in _SwiftSyntaxTestSupport/{IncrementalParseTestUtils,LocationMarkers,Syntax+Assertions,SyntaxComparison} \
         _SwiftSyntaxGenericTestSupport/{AssertEqualWithDiff,String+TrimmingTrailingWhitespace} \
         SwiftIDEUtils/FixItApplier \
         SwiftSyntaxBuilder/{ListBuilder,ResultBuilderExtensions,ConvenienceInitializers} \
         SwiftSyntaxBuilder/generated/{ResultBuilders,BuildableNodes}; do
  cp "$SS/Sources/$f.swift" $V/swift-syntax/Tests/Support/
done
cp "$SS/Package.swift" $V/swift-syntax/Package.swift.upstream

# --- swift-compiler-sources --------------------------------------------------
cp_tree "$SW/SwiftCompilerSources/Sources/SIL" $V/swift-compiler-sources/Sources/SIL
cp_tree "$SW/SwiftCompilerSources/Sources/Optimizer" $V/swift-compiler-sources/Sources/Optimizer
cp_tree "$SW/SwiftCompilerSources/Sources/AST" $V/swift-compiler-sources/Sources/AST
cp_tree "$SW/SwiftCompilerSources/Sources/Basic" $V/swift-compiler-sources/Sources/Basic
# Inputs of tools/swallow/gen_nsil_{tables,diags}.py (instruction kinds, memory effects,
# ownership rules, builtins); never compiled.
for f in include/swift/SIL/SILNodes.def include/swift/AST/{Builtins,ReferenceStorage,DiagnosticsSIL}.def \
         lib/SIL/IR/{OperandOwnership,ValueOwnership}.cpp; do
  mkdir -p "$V/swift-compiler-sources/$(dirname "$f")"
  cp "$SW/$f" "$V/swift-compiler-sources/$f"
done
mkdir -p $V/swift-compiler-sources/docs
cp_tree "$SW/docs/SIL" $V/swift-compiler-sources/docs/SIL
cp "$SW/docs/ABI/TypeLayout.rst" $V/swift-compiler-sources/docs/
# lib/nativesil compiles these files; see vendor/swift-compiler-sources/PATCHES.md.
python3 tools/swallow/patch_compiler_sources.py

# --- swift-tests -------------------------------------------------------------
cp_tree "$SW/test/embedded" $V/swift-tests/embedded
cp_tree "$SW/test/SILOptimizer" $V/swift-tests/SILOptimizer
mkdir -p $V/swift-tests/SIL
cp "$SW"/test/SIL/memory_lifetime{,_failures}.sil $V/swift-tests/SIL/

# --- ucd ---------------------------------------------------------------------
cp_tree "$SW/utils/gen-unicode-data/Data/17" $V/ucd/17
cp_tree "$SW/utils/gen-unicode-data/Sources" $V/ucd/gen-unicode-data/Sources
cp "$SW/utils/gen-unicode-data/README.md" $V/ucd/gen-unicode-data/
cp "$SW/utils/UnicodeData/GraphemeBreakTest.txt" "$SW/utils/UnicodeData/COPYRIGHT.txt" $V/ucd/

for n in swift-stdlib swift-syntax swift-compiler-sources swift-tests ucd; do
  [[ $n == swift-syntax ]] && L="$SS/LICENSE.txt" || L="$SW/LICENSE.txt"
  cp "$L" $V/$n/LICENSE.txt
done
du -sh $V/*
