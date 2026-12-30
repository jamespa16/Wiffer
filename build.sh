#!/usr/bin/env bash
# Build a freestanding x86-64 kernel (no external runtime) and a bootable Limine ISO.
set -euo pipefail
cd "$(dirname "$0")"
# Globs in byte order on every machine: the order of the sources is part of the
# cache keys and of the output, and wbuild uses the same.
export LC_ALL=C
# SH12 (SELF_HOST_ROADMAP.md): WIFFER_PRINT_COMMANDS=1 prints every command a
# full build runs, one per line, shell-quoted, in order, and runs and writes
# nothing (the cache is ignored). `./run.sh --hosttest build` compares that
# with `wbuild --dry-run` (lib/build). So every build command goes through
# run, run_to or run_quiet, or prints its own line. One thing differs from a
# real run: ENTRY_SYMS, which is read from the linked kernel, is printed as
# $ENTRY_SYMS.
PRINT=0
if [[ "${WIFFER_PRINT_COMMANDS:-0}" == 1 ]]; then PRINT=1; fi
quoted() { # <args...>: them, shell-quoted, into $QUOTED
  local a q="'\\''"
  QUOTED=""
  for a in "$@"; do
    [[ "$a" =~ ^[A-Za-z0-9_@%+=:,./-]+$ ]] || a="'${a//\'/$q}'"
    QUOTED+="${QUOTED:+ }$a"
  done
}
print_cmd() { quoted "$@"; printf '%s\n' "$QUOTED"; }
run() { if (( PRINT )); then print_cmd "$@"; else "$@"; fi; }
run_quiet() { if (( PRINT )); then quoted "$@"; printf '%s\n' "$QUOTED 2>/dev/null"; else "$@" 2>/dev/null; fi; }
run_to() { # <file> <command...>: its output to the file
  local out="$1"; shift
  if (( PRINT )); then quoted "$@"; printf '%s\n' "$QUOTED > $out"; else "$@" > "$out"; fi
}
say() { (( PRINT )) || echo "$@"; }
unstamp() { (( PRINT )) || rm -f "$1"; } # forget a cached stage before rebuilding it
stamp() { (( PRINT )) || printf '%s\n' "$2" > "$1"; }

(( PRINT )) || mkdir -p build
# WIFFER_JOBS bounds simultaneous whole-module Swift compilations (memory heavy).
JOBS="${WIFFER_JOBS:-4}"
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || { echo "invalid WIFFER_JOBS: $JOBS" >&2; exit 1; }
(( PRINT )) || mkdir -p build/cache
# Include tool versions/locations and this script in every compilation key.
TOOLCHAIN=""
(( PRINT )) || TOOLCHAIN="$(for tool in swiftc clang ld.lld; do command -v "$tool"; "$tool" --version; done)"
# SH3 (SELF_HOST_ROADMAP.md): WIFFER_NOLTO=1 compiles plain objects instead of
# LTO bitcode; WIFFER_LINKER=wld (implies NOLTO) links them with lib/wld's
# host driver, build/tools/wld (tools/wld/build-wld.sh). Default: LTO + ld.lld.
# SH6: WIFFER_COMPILER=sil-route (implies wld) takes the optimized SIL from
# swiftc and makes objects of it with lib/sillower and lib/codegen, through the host
# tool build/tools/silroute, which then looks at each program again: is all that it uses
# in it? WIFFER_COMPILER=sil-route-verified: every function's SIL is verified, too.
# SH9, SH10: the default, WIFFER_COMPILER=swallow: the kernel and the programs are made from
# source by our own compiler alone, the host tool build/tools/swallowc/swallow, which swiftc
# makes first. An error of it fails the build: swiftc never steps in, and a program that
# tools/swallow/compile/PROGRAMS doesn't name is an error, too. What it makes gets silroute's check.
# WIFFER_COMPILER=upstream: all of it by swiftc. When something fails, that says whether our
# compiler is to blame; swallow-programs, which leaves only the kernel to swiftc, says in which half.
COMPILER="${WIFFER_COMPILER:-swallow}" SIL_VERIFY=()
[[ "$COMPILER" == sil-route-verified ]] && COMPILER=sil-route SIL_VERIFY=(--verify)
OURS_KERNEL=0; [[ "$COMPILER" == swallow ]] && OURS_KERNEL=1
[[ "$COMPILER" == swallow-programs ]] && COMPILER=swallow
[[ "$COMPILER" == upstream || "$COMPILER" == sil-route || "$COMPILER" == swallow ]] || { echo "invalid WIFFER_COMPILER: $COMPILER" >&2; exit 1; }
LINKER="${WIFFER_LINKER:-lld}"; [[ "$COMPILER" == sil-route ]] && LINKER=wld
# SH10, SH13: WIFFER_STAGE1=1, with our compiler only: build/user/swallow, too, our compiler made
# by itself as a program for Wiffer, and everything exactly as Wiffer's own `wbuild` makes it: with
# our assembler (WIFFER_ASM=swallow), our linker (WIFFER_LINKER=wld) and wbuild's archive writer.
# rootfs.tar has the compiler, as /bin/swallow, and the Unicode tables, and build/reference.sha256
# the hashes that `wbuild verify` compares with in Wiffer. For the self-host image.
STAGE1="${WIFFER_STAGE1:-0}"
[[ "$STAGE1" == 0 || "$STAGE1" == 1 ]] || { echo "invalid WIFFER_STAGE1: $STAGE1 (0 or 1)" >&2; exit 1; }
if [[ "$STAGE1" == 1 ]]; then
  (( OURS_KERNEL )) || { echo "WIFFER_STAGE1=1 needs WIFFER_COMPILER=swallow" >&2; exit 1; }
  LINKER=wld WIFFER_ASM=swallow
fi
# SH5: WIFFER_SILOPT=1 with sil-route: swiftc stops before its performance pipeline, for
# which lib/silopt's passes run in silroute. 1: /bin's programs, all: the kernel as well.
# They are checked against what those passes leave (--outline), not swiftc's SIL.
SILOPT="${WIFFER_SILOPT:-0}"; [[ "$COMPILER" == sil-route ]] || SILOPT=0
[[ "$SILOPT" == 0 || "$SILOPT" == 1 || "$SILOPT" == all ]] || { echo "invalid WIFFER_SILOPT: $SILOPT (0, 1 or all)" >&2; exit 1; }
SIL_EARLY=() SIL_TOOL=() SIL_SOURCES=() KERNEL_EARLY=() KERNEL_OPTIMIZE=()
KERNEL_CHECK=build/kernel.sil
[[ "$SILOPT" != 0 ]] && SIL_EARLY=(-Xfrontend -disable-sil-perf-optzns) SIL_TOOL=(--silopt) \
  SIL_SOURCES=(lib/silopt/*.swift lib/silopt/SRCS lib/silopt/tests/silopt_{library,filecheck}.swift tools/swallow/silroute/silopt)
[[ "$SILOPT" == all ]] && KERNEL_EARLY=("${SIL_EARLY[@]}") KERNEL_CHECK=build/kernel.outline KERNEL_OPTIMIZE=(--optimize --outline "$KERNEL_CHECK")
[[ "$LINKER" == lld || "$LINKER" == wld ]] || { echo "invalid WIFFER_LINKER: $LINKER" >&2; exit 1; }
NOLTO="${WIFFER_NOLTO:-0}"; [[ "$LINKER" == wld ]] && NOLTO=1
TOOLCHAIN+=$'\n'"nolto=$NOLTO linker=$LINKER"
cache_key() {
  (( PRINT )) && return 0
  { printf '%s\n' "$TOOLCHAIN"; python3 tools/build-key.py build.sh tools/build-key.py "$@"; } |
    python3 -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())'
}
cache_hit() { # <stamp> <key> <outputs...>
  local stamp="$1" key="$2" output; shift 2
  [[ "$PRINT" == 0 && "${WIFFER_REBUILD:-0}" != 1 && -f "$stamp" && "$(cat "$stamp")" == "$key" ]] || return 1
  for output in "$@"; do [[ -f "$output" ]] || return 1; done
}
SWIFT_RESOURCES="$(swiftc -print-target-info -target x86_64-unknown-none-elf |
  sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
UNICODE_TABLES="$SWIFT_RESOURCES/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a"
if [[ "$LINKER" == wld ]]; then
  wld_key="$(cache_key lib/wld/*.swift tools/wld/*.swift tools/wld/wld_host.h tools/wld/build-wld.sh hosttest/runtime.swift)"
  if ! cache_hit build/cache/wld "$wld_key" build/tools/wld; then
    unstamp build/cache/wld
    run tools/wld/build-wld.sh build/tools/wld
    stamp build/cache/wld "$wld_key"
  fi
  TOOLCHAIN+=$'\n'"$wld_key"
fi
# Codegen for non-LTO objects: one section per function/object so
# --gc-sections can drop what is unreachable (LTO internalizes instead).
NOLTO_CG=(-O2 -ffunction-sections -fdata-sections)

# Kernel codegen flags shared by Swift (via -Xcc) and C:
#   no red zone (interrupts clobber below %rsp), kernel code model (Limine
#   loads us in the top 2 GiB). SSE is on (Phase D): kernel_main enables it
#   before any other code runs, and the interrupt stubs fxsave/fxrstor it.
KFLAGS=(-mno-red-zone -mcmodel=kernel)
XCC=(); for f in "${KFLAGS[@]}"; do XCC+=(-Xcc "$f"); done

# SH2 (SELF_HOST_ROADMAP.md): WIFFER_ASM=swallow assembles the .S files with
# lib/asm through a host driver (tools/asm/wiffer_as.swift, Embedded Swift
# built for the host like the host tests) instead of clang. The mode is part
# of every cache key, so switching it rebuilds.
ASM_MODE="${WIFFER_ASM:-clang}"
case "$ASM_MODE" in
  clang) assemble() { run clang -target x86_64-unknown-none-elf "$@"; } ;;
  swallow)
    (( PRINT )) || mkdir -p build/tools
    asm_key="$(cache_key lib/asm/*.swift tools/asm/*.swift hosttest/host.h hosttest/runtime.swift)"
    if cache_hit build/cache/wiffer-as "$asm_key" build/tools/wiffer-as; then
      echo "CACHED: build/tools/wiffer-as"
    else
      unstamp build/cache/wiffer-as
      HOST_RES="$(swiftc -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')"
      HOST_TRIPLE="$(swiftc -print-target-info | sed -n 's/.*"unversionedTriple": "\(.*\)".*/\1/p' | head -1)"
      HOST_LINK=()
      case "$HOST_TRIPLE" in
        *apple*) HOST_EMB="$HOST_RES/embedded/$(echo "$HOST_TRIPLE" | sed 's/-apple-.*/-apple-macos/')" ;;
        *) HOST_EMB="$HOST_RES/embedded/$HOST_TRIPLE" HOST_LINK=(-lm) ;; # libm is a library of its own on Linux
      esac
      run swiftc -enable-experimental-feature Embedded -wmo -parse-as-library -Osize \
        -Xfrontend -disable-swift-specific-llvm-optzns -import-objc-header hosttest/host.h \
        lib/asm/*.swift tools/asm/*.swift hosttest/runtime.swift \
        "$HOST_EMB/libswiftUnicodeDataTables.a" "$HOST_EMB/libswiftEmbeddedPlatformPOSIX.a" ${HOST_LINK[@]+"${HOST_LINK[@]}"} \
        -o build/tools/wiffer-as
      stamp build/cache/wiffer-as "$asm_key"
      say "OK: build/tools/wiffer-as"
    fi
    TOOLCHAIN+=$'\n'"asm=swallow $asm_key"
    assemble() { run build/tools/wiffer-as "$@"; } ;;
  *) echo "invalid WIFFER_ASM: $ASM_MODE (clang or swallow)" >&2; exit 1 ;;
esac

# The declarations of the standard library, which a program's SIL leaves out, are
# made once from vendor/swift-stdlib.
STDLIB_DECLS=build/silcorpus/Stdlib/Swift.decls
if [[ "$COMPILER" == sil-route ]]; then
  silroute_key="$(cache_key lib/{asm,codegen,nativesil,siltext,silload,sillower}/*.swift lib/nativesil/SRCS \
    tools/swallow/silroute/*.swift tools/swallow/silroute/hostfiles tools/swallow/silroute/build-silroute.sh \
    tools/swallow/silcorpus/local tools/swallow/silcorpus/stdlib.sh \
    vendor/swift-compiler-sources vendor/swift-stdlib/core hosttest/host.h hosttest/runtime.swift ${SIL_SOURCES[@]+"${SIL_SOURCES[@]}"})"
  if ! cache_hit build/cache/silroute "$silroute_key" build/tools/silroute "$STDLIB_DECLS"; then
    unstamp build/cache/silroute
    run tools/swallow/silroute/build-silroute.sh ${SIL_TOOL[@]+"${SIL_TOOL[@]}"} build/tools/silroute
    run tools/swallow/silcorpus/stdlib.sh
    stamp build/cache/silroute "$silroute_key"
  fi
  TOOLCHAIN+=$'\n'"compiler=sil-route${SIL_VERIFY[*]+ ${SIL_VERIFY[*]}} $silroute_key"
fi

OURS=" " OURS_KEY=""
if [[ "$COMPILER" == swallow ]]; then
  for prog in $(cat tools/swallow/compile/PROGRAMS); do
    [[ -f "user/$prog/main.swift" ]] || { echo "error: tools/swallow/compile/PROGRAMS: no such program: $prog" >&2; exit 1; }
    OURS+="$prog "
  done
  for main in user/*/main.swift; do
    prog="$(basename "$(dirname "$main")")"
    [[ "$prog" == libwiffer || "$OURS" == *" $prog "* ]] ||
      { echo "error: tools/swallow/compile/PROGRAMS doesn't list $prog" >&2; exit 1; }
  done
  [[ "$STAGE1" == 1 ]] && OURS+="swallow "
  OURS_KEY="$(cache_key lib/{asm,codegen,nativesil,silgen,silload,sillower,silopt,siltext,swallow}/*.swift \
    lib/{nativesil,silopt,swallow}/SRCS lib/swallow/shims tools/swallow/compile/*.swift tools/swallow/compile/build.sh \
    tools/swallow/silgen/build.sh tools/swallow/silroute/check.swift tools/swallow/silroute/silopt/outline.swift \
    tools/swallow/silroute/hostfiles vendor/swift-syntax/Sources vendor/swift-compiler-sources vendor/swift-stdlib hosttest/host.h)"
  if ! cache_hit build/cache/swallowc "$OURS_KEY" build/tools/swallowc/swallow build/tools/swallowc/stdlib.list; then
    unstamp build/cache/swallowc
    run env LC_ALL=C OUT=build/tools/swallowc MIDDLE=-O BACK=-O LAST=-O tools/swallow/compile/build.sh
    stamp build/cache/swallowc "$OURS_KEY"
  fi
fi

# 1. Swift -> LLVM IR.
#    (heap on: _swift_allocate etc. are implemented in heap.swift/platform.swift)
#    -disable-stack-protector : no __stack_chk_guard/__stack_chk_fail
#    -disable-swift-specific-llvm-optzns : Swift's LLVM ARC passes treat
#      swift_retain as touching nothing but the refcount, and moved a copy's
#      retain past Embedded Swift's inlined uniqueness check (an atomic load
#      of that same refcount): `var b = a; b[i] = x` then wrote into `a`'s
#      buffer too, breaking copy-on-write (fs_selftest copyOnWrite).
#    -import-objc-header      : bridge.h, the residual inline-asm functions (machine.swift wraps them)
#    lib/bytes/reader.swift   : the shared bounds-checked ByteReader (Part 7's
#      packet and DNS/DHCP parsers use it); it is the one lib/ file the
#      kernel compiles in directly. Other lib/ modules join this list as
#      the kernel needs them.
#    KERNEL_CRYPTO (Phase 8A getrandom): lib/crypto's ChaChaDRBG and what it
#      needs (ChaCha20, SHA-256, the shared helpers and tables). LTO drops
#      the unused parts (AES tables, Poly1305, SHA-512).
#    KERNEL_USB (USB1-USB3): lib/usb (descriptors, HID, the xHCI ring and
#      context layer) for xhci.swift; pure, host-tested (--hosttest usb).
KERNEL_USB=(lib/usb/*.swift)
KERNEL_CRYPTO=(lib/crypto/common.swift lib/crypto/tables.swift lib/crypto/sha2.swift lib/crypto/chacha.swift
  lib/crypto/drbg.swift)
kernel_mark=""; (( OURS_KERNEL )) && kernel_mark=" (swallow)"
kernel_key="$([[ -n "$kernel_mark" ]] && TOOLCHAIN+=$'\n'"compiler=swallow $OURS_KEY"
  cache_key *.swift abi/*.swift lib/bytes/reader.swift "${KERNEL_CRYPTO[@]}" "${KERNEL_USB[@]}" \
  bridge.h cpu.S font.S fonts linker.ld "$UNICODE_TABLES")"
[[ "$SILOPT" == all ]] && kernel_key+=" silopt"
if cache_hit build/cache/kernel "$kernel_key" build/kernel.elf; then
  echo "CACHED: build/kernel.elf$kernel_mark"
else
unstamp build/cache/kernel
if (( OURS_KERNEL )); then
# The whole compiler, as for the programs below. Bridge.swift declares what bridge.h has. The
# compiler does what steps 2 and 3 do for upstream's IR (SlwOptions.kernel).
run build/tools/swallowc/swallow --kernel --parse-as-library -o build/kernel.o --outline build/kernel.outline \
  --stdlib @build/tools/swallowc/stdlib.list --module Bridge lib/swallow/shims/Bridge.swift \
  --module main *.swift abi/*.swift lib/bytes/reader.swift "${KERNEL_CRYPTO[@]}" "${KERNEL_USB[@]}"
else
KEMIT=(-emit-ir) KMID=build/kernel.raw.ll
[[ "$COMPILER" == sil-route ]] && KEMIT=(-emit-sil) KMID=build/kernel.sil
run swiftc \
  -target x86_64-unknown-none-elf \
  -enable-experimental-feature Embedded -enable-experimental-feature SymbolLinkageMarkers -enable-experimental-feature Extern \
  -wmo -parse-as-library -Osize \
  -Xfrontend -disable-stack-protector \
  -Xfrontend -disable-swift-specific-llvm-optzns \
  -import-objc-header bridge.h \
  "${XCC[@]}" \
  ${KERNEL_EARLY[@]+"${KERNEL_EARLY[@]}"} "${KEMIT[@]}" *.swift abi/*.swift lib/bytes/reader.swift "${KERNEL_CRYPTO[@]}" "${KERNEL_USB[@]}" -o "$KMID"

if [[ "$COMPILER" == sil-route ]]; then
# 2, 3. silroute does what steps 2 and 3 do for upstream's IR (SlwOptions.kernel).
run build/tools/silroute object "$STDLIB_DECLS" build/kernel.sil build/kernel.o kernel ${KERNEL_OPTIMIZE[@]+"${KERNEL_OPTIMIZE[@]}"} ${SIL_VERIFY[@]+"${SIL_VERIFY[@]}"}
else

# 2. Drop @llvm.used, which pins embedded runtime stubs
#    (swift_isClassType, _swift_fatalError, ...) so they survive DCE.
#    Then make Swift see kernel-image data at its lower-half alias. Swift keeps
#    tag bits in the top nibble of String literal and object pointers, which
#    0xffffffff8xxxxxxx addresses collide with. FrameAllocator.mapLowerHalf
#    maps the image again at H - 0xffff800000000000 (PML4[255] = PML4[511]):
#    - String literals: "(address - 32) | flags" becomes
#      "(address - (32 + 0xffff800000000000)) | flags" (as a signed i64).
#      Inside statically initialised objects (e.g. an array literal of
#      structs holding Strings, like the shell's command table) the flag bit
#      is folded in: "address + (2^63 - 32)" becomes
#      "address + (2^63 - 32 - 0xffff800000000000)" (mod 2^64, signed).
#    - Static objects (empty-array/box singletons, statically initialised
#      objects "...Tv_", "...Tv_r"): every use, but not the definition, goes
#      through inttoptr(ptrtoint + 0x800000000000), which LLVM can't see through.
ALIAS='inttoptr (i64 add (i64 ptrtoint (ptr \1 to i64), i64 140737488355328) to ptr)'
STATIC_OBJ='@"(\$es[0-9]+_swiftEmpty[^"]*|\$es[0-9]+_empty[A-Za-z]*Storage[^"]*|[^"]*Tv_r?)"'
run_to build/kernel.ll sed -E -e '/^@llvm\.used = /d' \
  -e 's/sub \(i64 ptrtoint \(ptr (@\.str[^ ]*|@"\.str[^"]*") to i64\), i64 32\)/sub (i64 ptrtoint (ptr \1 to i64), i64 -140737488355296)/g' \
  -e 's/add \(i64 ptrtoint \(ptr (@\.str[^ ]*|@"\.str[^"]*") to i64\), i64 9223372036854775776\)/add (i64 ptrtoint (ptr \1 to i64), i64 -9223231299366420512)/g' \
  -e "s/ ($STATIC_OBJ)/ $ALIAS/g" \
  build/kernel.raw.ll
#    Any String literal reference left in another form would point into the
#    high kernel image and crash at run time, so refuse to build.
UNREWRITTEN=(grep -qE 'ptrtoint \(ptr (@\.str[^ ]*|@"\.str[^"]*") to i64\), i64 (32|9223372036854775776)\)' build/kernel.ll)
if (( PRINT )); then
  quoted "${UNREWRITTEN[@]}"; printf '%s\n' "! $QUOTED"
elif "${UNREWRITTEN[@]}"; then
  echo "error: String literal reference not rewritten to the lower-half alias" >&2; exit 1
fi

# 3. IR / C -> LTO bitcode objects. Codegen is deferred to the linker so unused
#    runtime functions (e.g. swift_intToFloat32, which can't codegen without SSE)
#    get internalized and deleted first.
if [[ "$NOLTO" == 1 ]]; then KLTO=("${NOLTO_CG[@]}" "${KFLAGS[@]}"); else KLTO=(-flto); fi
run clang -target x86_64-unknown-none-elf "${KLTO[@]}" -Wno-override-module \
  -c build/kernel.ll -o build/kernel.o
fi
fi
#    Interrupt stubs + GDT reload: plain assembly, so a real object (not LTO).
assemble "${KFLAGS[@]}" -c cpu.S -o build/cpu.o
#    The console font (.incbin of fonts/spleen-8x16.psfu).
assemble "${KFLAGS[@]}" -c font.S -o build/font.o

# 4. Link. Only ENTRY(kernel_main), the Limine requests, and what they reach is kept.
#    libswiftUnicodeDataTables: the Unicode normalization/grapheme tables that
#    String ==, < and hashing need (prebuilt for x86_64-unknown-none-elf). Its
#    code uses only PC-relative relocations (fine in the top 2 GiB), no red zone.
#    WIFFER_LINKER=wld also runs the entry-point SSE check below itself.
if [[ "$LINKER" == wld ]]; then
  run build/tools/wld -T linker.ld --gc-sections -z max-page-size=0x1000 \
    '--no-simd=kernel_main,ap_entry,*kernelEntry*,*apEnterStack*' \
    build/kernel.o build/cpu.o build/font.o "$UNICODE_TABLES" -o build/kernel.elf
else
run ld.lld -T linker.ld -nostdlib -static --gc-sections -z norelro -z max-page-size=0x1000 \
  --build-id=none --lto-O2 build/kernel.o build/cpu.o build/font.o \
  "$UNICODE_TABLES" -o build/kernel.elf
fi

if [[ "$COMPILER" == sil-route ]]; then
  run build/tools/silroute check "$KERNEL_CHECK" build/kernel.elf kernel_main
  run rm build/kernel.sil
fi
(( OURS_KERNEL )) && run build/tools/swallowc/swallow check build/kernel.outline build/kernel.elf kernel_main

# 5. Verify: no undefined symbols (swift_retain etc. are compiled in, but
#    there is no external runtime), and no SSE in the entry point, which runs
#    before SSE is enabled: kernel_main (the @_cdecl thunk) and the Swift
#    kernelEntry it calls (see kernel.swift).
if (( PRINT )); then
  print_cmd llvm-nm -u build/kernel.elf
elif [[ -n "$(llvm-nm -u build/kernel.elf)" ]]; then
  echo "error: undefined symbols:" >&2; llvm-nm -u build/kernel.elf >&2; exit 1
fi
#    The AP entry (Phase R) is the same: ap_entry and its Swift continuation.
if (( PRINT )); then
  print_cmd llvm-nm build/kernel.elf
  print_cmd llvm-objdump -d '--disassemble-symbols=$ENTRY_SYMS' build/kernel.elf
else
ENTRY_SYMS="kernel_main,ap_entry$(llvm-nm build/kernel.elf | awk '$3 ~ /kernelEntry|apEnterStack/ { printf ",%s", $3 }')"
if llvm-objdump -d --disassemble-symbols="$ENTRY_SYMS" build/kernel.elf | grep -qE '%[xy]mm'; then
  echo "error: SSE instructions in $ENTRY_SYMS (runs before SSE is enabled)" >&2; exit 1
fi
fi
say "OK: build/kernel.elf$kernel_mark"
stamp build/cache/kernel "$kernel_key"
fi

# 5b. Phase 6C: user programs. Each user/<prog>/ (but libwiffer) is one
#     Embedded Swift module: its *.swift (main.swift has the top-level
#     code), libwiffer, abi/syscalls.swift, the kernel's heap.swift (the
#     same allocator, its frames from map()), and the lib/ libraries named in
#     user/<prog>/LIBS with their DEPS, transitively (lib/README.md). No
#     tag-bit rewriting: user addresses are all below 2^47. Position-
#     independent code (LTO with -relocation-model=pic) so it links at
#     0x100_0000_0000 (user/user.ld). The programs go into rootfs /bin.
#     Same -disable-swift-specific-llvm-optzns as the kernel (copy-on-write).
(( PRINT )) || mkdir -p build/user
assemble -c user/libwiffer/start.S -o build/user/start.o
assemble -c user/libwiffer/font.S -o build/user/font.o # Phase 6F: Spleen, for GUIs
declare -a USER_LIB_ORDER=()
user_lib_visit() { # <lib>: append it after its DEPS, once
  local n="$1" d
  for d in "${USER_LIB_ORDER[@]+"${USER_LIB_ORDER[@]}"}"; do [[ "$d" == "$n" ]] && return 0; done
  [[ -d "lib/$n" ]] || { echo "error: no such lib: $n" >&2; exit 1; }
  if [[ -f "lib/$n/DEPS" ]]; then for d in $(cat "lib/$n/DEPS"); do user_lib_visit "$d"; done; fi
  USER_LIB_ORDER+=("$n")
}
USER_PROGS=()
PIDS=()
# Let outstanding compilers finish before returning, including on a failed job.
trap 'for pid in ${PIDS[@]+"${PIDS[@]}"}; do wait "$pid" || true; done' EXIT
# All dependency manifests are cheap to hash and also detect added/removed deps.
MANIFESTS=(lib/*/DEPS lib/*/SRCS lib/*/USERSRCS)
build_user() {
  local prog="$1" key="$2"; shift 2
  local module="${prog//-/_}" # an identifier
  local -a SRCS=("$@")
  unstamp "build/cache/user-$prog"
  local emit=(-emit-ir) mid="build/user/$prog.ll"
  [[ "$COMPILER" == sil-route ]] && emit=(-emit-sil) mid="build/user/$prog.sil"
  local check="$mid" optimize=() ours=0
  [[ "$OURS" == *" $prog "* ]] && ours=1
  [[ "$SILOPT" != 0 ]] && check="build/user/$prog.outline" optimize=(--optimize --outline "build/user/$prog.outline")
  local options=() stack=()
  # Itself, with the stack that cmpStackBytes in its main.swift says.
  [[ "$prog" == swallow ]] && options=(--package-name swallow --parse-as-library) stack=(-z "stack-size=$STAGE1_STACK")
  if (( ours )); then
  # The whole compiler: sources (the standard library's, too) to an object.
  run build/tools/swallowc/swallow ${options[@]+"${options[@]}"} -o "build/user/$prog.o" --outline "build/user/$prog.outline" \
    --stdlib @build/tools/swallowc/stdlib.list --module "$module" "${SRCS[@]}"
  else
  run swiftc -target x86_64-unknown-none-elf -enable-experimental-feature Embedded -enable-experimental-feature Extern -wmo -Osize \
    -Xfrontend -disable-stack-protector -Xfrontend -disable-swift-specific-llvm-optzns \
    ${LIB_FLAGS[@]+"${LIB_FLAGS[@]}"} -module-name "$module" \
    ${SIL_EARLY[@]+"${SIL_EARLY[@]}"} "${emit[@]}" "${SRCS[@]}" -o "$mid"
  if [[ "$COMPILER" == sil-route ]]; then
    run build/tools/silroute object "$STDLIB_DECLS" "$mid" "build/user/$prog.o" ${optimize[@]+"${optimize[@]}"} ${SIL_VERIFY[@]+"${SIL_VERIFY[@]}"}
  else
  local -a ulto=(-flto); [[ "$NOLTO" == 1 ]] && ulto=("${NOLTO_CG[@]}")
  run clang -target x86_64-unknown-none-elf "${ulto[@]}" -fPIC -Wno-override-module \
    -c "build/user/$prog.ll" -o "build/user/$prog.o"
  fi
  fi
  if [[ "$LINKER" == wld ]]; then
    run build/tools/wld -T user/user.ld --gc-sections -z max-page-size=0x1000 ${stack[@]+"${stack[@]}"} \
      "build/user/$prog.o" build/user/start.o build/user/font.o "$UNICODE_TABLES" -o "build/user/$prog"
  else
  run ld.lld -T user/user.ld -nostdlib -static --gc-sections -z max-page-size=0x1000 --build-id=none \
    --lto-O2 -mllvm -relocation-model=pic "build/user/$prog.o" build/user/start.o build/user/font.o "$UNICODE_TABLES" \
    -o "build/user/$prog"
  fi
  if [[ "$COMPILER" == sil-route ]]; then
    run build/tools/silroute check "$check" "build/user/$prog"
    run rm "$mid" # browse's is 770 MB
  fi
  (( ours )) && run build/tools/swallowc/swallow check "build/user/$prog.outline" "build/user/$prog"
  if (( PRINT )); then
    print_cmd llvm-nm -u "build/user/$prog"
  elif [[ -n "$(llvm-nm -u "build/user/$prog")" ]]; then
    echo "error: undefined symbols in $prog:" >&2; llvm-nm -u "build/user/$prog" >&2; exit 1
  fi
  stamp "build/cache/user-$prog" "$key"
  if (( ours )); then say "OK: user/$prog (swallow)"; else say "OK: user/$prog"; fi
}
DIRS=(user/*/)
[[ "$STAGE1" == 1 ]] && DIRS+=(tools/swallow/compile/swallow/)
STAGE1_STACK=0x4000000
for dir in "${DIRS[@]}"; do
  prog="$(basename "$dir")"
  [[ "$dir" == user/* ]] && [[ "$prog" == libwiffer || ! -f "$dir/main.swift" ]] && continue
  USER_LIB_ORDER=()
  if [[ -f "$dir/LIBS" ]]; then for l in $(cat "$dir/LIBS"); do user_lib_visit "$l"; done; fi
  SRCS=("$dir"*.swift user/libwiffer/*.swift abi/*.swift heap.swift)
  for l in "${USER_LIB_ORDER[@]+"${USER_LIB_ORDER[@]}"}"; do
    for f in lib/"$l"/*.swift; do [[ -e "$f" ]] && SRCS+=("$f"); done
  done
  # lib/<n>/SRCS: extra repo files it needs (shared kernel sources, e.g. surface.swift);
  # lib/<n>/USERSRCS: user-only files (libwiffer's GUI layer). Skip any already listed.
  for l in "${USER_LIB_ORDER[@]+"${USER_LIB_ORDER[@]}"}"; do
    for list in SRCS USERSRCS; do
      [[ -f "lib/$l/$list" ]] || continue
      for f in $(cat "lib/$l/$list"); do
        dup=0; for e in "${SRCS[@]}"; do [[ "$e" == "$f" ]] && dup=1; done
        (( dup )) || SRCS+=("$f")
      done
    done
  done
  # lib/<n>/FLAGS: extra swiftc flags (lib/swallow's vendored parser needs some).
  # The files join the key only for programs that use such a lib.
  LIB_FLAGS=() FLAG_FILES=()
  for l in "${USER_LIB_ORDER[@]+"${USER_LIB_ORDER[@]}"}"; do
    [[ -f "lib/$l/FLAGS" ]] || continue
    FLAG_FILES+=("lib/$l/FLAGS")
    for f in $(cat "lib/$l/FLAGS"); do LIB_FLAGS+=("$f"); done
  done
  # user/<prog>/SRCS: extra repo files of the program itself (T13: /bin/js
  # compiles lib/js/tests' test262 runner core for `js test262`).
  if [[ -f "$dir/SRCS" ]]; then
    for f in $(cat "$dir/SRCS"); do
      dup=0; for e in "${SRCS[@]}"; do [[ "$e" == "$f" ]] && dup=1; done
      (( dup )) || SRCS+=("$f")
    done
  fi
  mark=""
  [[ "$OURS" == *" $prog "* ]] && mark=" (swallow)"
  key="$([[ -n "$mark" ]] && TOOLCHAIN+=$'\n'"compiler=swallow $OURS_KEY"
    cache_key "${SRCS[@]}" "${MANIFESTS[@]}" "$dir/LIBS" "$dir/SRCS" \
    user/libwiffer/start.S user/libwiffer/font.S \
    fonts user/user.ld "$UNICODE_TABLES" ${FLAG_FILES[@]+"${FLAG_FILES[@]}"})"
  if cache_hit "build/cache/user-$prog" "$key" "build/user/$prog"; then
    echo "CACHED: user/$prog$mark"
  elif (( PRINT )); then
    build_user "$prog" "" "${SRCS[@]}" # not in the background: in order
  elif [[ "$prog" == swallow ]]; then
    # It takes as much memory as all others together: after them.
    for pid in ${PIDS[@]+"${PIDS[@]}"}; do wait "$pid"; done
    PIDS=()
    build_user "$prog" "$key" "${SRCS[@]}"
  else
    build_user "$prog" "$key" "${SRCS[@]}" &
    PIDS+=("$!")
    if (( ${#PIDS[@]} >= JOBS )); then
      wait "${PIDS[0]}"
      PIDS=("${PIDS[@]:1}")
    fi
  fi
  [[ "$prog" == swallow ]] || USER_PROGS+=("$prog")
done
for pid in ${PIDS[@]+"${PIDS[@]}"}; do wait "$pid"; done
say "OK: user programs: ${USER_PROGS[*]}"

# 6. Root filesystem (Phase M): rootfs/ as a ustar archive, loaded by Limine as
#    a module (limine.conf module_path) and unpacked into the RAM fs by
#    ustar.swift. No macOS metadata (._ files, xattrs); owner root.
#    Phase 6C: staged in build/rootfs with the user programs in /bin.
if [[ -z "${LIMINE_SHARE:-}" ]]; then
  if command -v brew >/dev/null; then
    LIMINE_SHARE="$(brew --prefix limine)/share/limine"
  else
    LIMINE_SHARE="$(dirname "$(dirname "$(readlink -f "$(command -v limine)")")")/share/limine"
  fi
fi
PACKAGED=()
if [[ "$STAGE1" == 1 ]]; then
  wbuild_key="$(cache_key lib/build/*.swift lib/crypto/*.swift lib/bytes/*.swift tools/wbuild hosttest/runtime.swift)"
  if ! cache_hit build/cache/wbuild "$wbuild_key" build/tools/wbuild; then
    unstamp build/cache/wbuild
    run tools/wbuild/build-wbuild.sh build/tools/wbuild
    stamp build/cache/wbuild "$wbuild_key"
  fi
  PACKAGED=(build/user/swallow "$UNICODE_TABLES" build/tools/wbuild)
fi
package_key="$(cache_key rootfs lib/js/fixtures/bench build/kernel.elf \
  "${USER_PROGS[@]/#/build/user/}" ${PACKAGED[@]+"${PACKAGED[@]}"} tests/fixtures/fat32-lfn.sparse limine.conf "$LIMINE_SHARE" \
  "$(command -v bsdtar)" "$(command -v xorriso)" "$(command -v limine)")"
if cache_hit build/cache/package "$package_key" build/rootfs.tar ${PACKAGED[@]+build/reference.sha256} build/wiffer.iso build/wiffer-nodesktop.iso; then
  echo "CACHED: bootable ISOs"
  exit 0
fi
unstamp build/cache/package
run rm -rf build/rootfs
run cp -R rootfs build/rootfs
run mkdir -p build/rootfs/bin
run cp -R lib/js/fixtures/bench build/rootfs/js/bench  # Phase 9J: `js /js/bench/richards.js` under TCG
for prog in "${USER_PROGS[@]+"${USER_PROGS[@]}"}"; do run cp "build/user/$prog" build/rootfs/bin/; done
if [[ "$STAGE1" == 1 ]]; then
  # The bytes that Wiffer's own build has, with what a system needs to build itself.
  run build/tools/wbuild tar build/rootfs.tar .=build/rootfs bin/swallow=build/user/swallow \
    lib/libswiftUnicodeDataTables.a="$UNICODE_TABLES"
  run build/tools/wbuild --stage1 manifest build/reference.sha256
else
run env COPYFILE_DISABLE=1 bsdtar --format ustar --no-mac-metadata --no-xattrs --no-fflags \
  --uid 0 --gid 0 --uname root --gname root -cf build/rootfs.tar -C build/rootfs .
fi

# 7. Bootable hybrid BIOS/UEFI ISOs. wiffer.iso boots limine.conf's first
#    entry (the desktop); wiffer-nodesktop.iso is the same plus
#    `default_entry: 2`: the `nodesktop` cmdline, the Part 2 full-screen shell.
#    Limine's boot files: Homebrew on macOS; elsewhere, share/limine next to
#    the `limine` binary's prefix (or set LIMINE_SHARE).
make_iso() { # <iso path> <default entry>
  local root=build/iso_root
  run rm -rf "$root"
  run mkdir -p "$root/boot/limine" "$root/EFI/BOOT"
  # Phase Y: the host-written FAT32 fixture (tests/fat32.py), for fsMountTests.
  run cp build/kernel.elf build/rootfs.tar tests/fixtures/fat32-lfn.sparse "$root/boot/"
  if (( PRINT )); then
    printf '%s\n' "{ echo 'default_entry: $2'; cat limine.conf; } > $root/boot/limine/limine.conf"
  else
    { echo "default_entry: $2"; cat limine.conf; } > "$root/boot/limine/limine.conf"
  fi
  run cp "$LIMINE_SHARE"/limine-bios.sys "$LIMINE_SHARE"/limine-bios-cd.bin \
     "$LIMINE_SHARE"/limine-uefi-cd.bin "$root/boot/limine/"
  run cp "$LIMINE_SHARE"/BOOTX64.EFI "$LIMINE_SHARE"/BOOTIA32.EFI "$root/EFI/BOOT/"
  run_quiet xorriso -as mkisofs -R -r -J -b boot/limine/limine-bios-cd.bin \
    -no-emul-boot -boot-load-size 4 -boot-info-table -hfsplus \
    -apm-block-size 2048 --efi-boot boot/limine/limine-uefi-cd.bin \
    -efi-boot-part --efi-boot-image --protective-msdos-label \
    "$root" -o "$1"
  run_quiet limine bios-install "$1"
  say "OK: $1"
}
make_iso build/wiffer.iso 1
make_iso build/wiffer-nodesktop.iso 2
stamp build/cache/package "$package_key"
