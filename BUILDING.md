Run `./build.sh` to build the kernel, user programs, and both bootable ISOs.
Python 3 is required for hashing build inputs, alongside the existing Swift,
LLVM, Limine, bsdtar, and xorriso tools.

Successful kernel and user builds are cached separately in `build/cache/`.
Keys include source contents and paths, dependency manifests, headers, fonts,
linker scripts, compiler versions, and build scripts. Changing a shared library
rebuilds its consumers; changing one program rebuilds that program. Rootfs and
ISO generation is also skipped when its inputs are unchanged. Missing final
outputs are rebuilt. Failed stages do not record a successful cache entry.

User programs compile with up to four concurrent jobs by default. Adjust for
available memory and CPUs with `WIFFER_JOBS=2 ./build.sh`. Each job performs a
whole-module optimized Swift compilation and LTO link, so large values can use
substantial memory. Kernel compilation remains serial and optimization flags
are unchanged.

Use `WIFFER_REBUILD=1 ./build.sh` to force all stages to rebuild. Removing
`build/` also performs a clean build. Avoid running separate builds concurrently
in the same checkout because they share output paths.

`WIFFER_ASM=swallow ./build.sh` assembles `cpu.S`, `font.S` and libwiffer's
`.S` files with Wiffer's own assembler (`lib/asm`, through the host driver
`build/tools/wiffer-as`, built and cached on first use) instead of clang
(SELF_HOST_ROADMAP.md SH2). The mode is part of every cache key.
`WIFFER_NOLTO=1 ./build.sh` compiles plain objects (`-O2 -ffunction-sections
-fdata-sections`) instead of LTO bitcode and links them with ld.lld.
`WIFFER_LINKER=wld ./build.sh` (implies `WIFFER_NOLTO=1`) links them with
lib/wld instead (SELF_HOST_ROADMAP.md SH3); it builds the host driver
`build/tools/wld` first. Both are part of every cache key, so switching modes
rebuilds.

`WIFFER_COMPILER=sil-route ./build.sh` (implies `WIFFER_LINKER=wld`) takes only
optimized SIL from `swiftc` and makes the machine code with `lib/sillower` and
`lib/codegen`, through the host tool `build/tools/silroute`, which it builds first
(3 to 5 GB of memory; needs `zstd`). Each program is then checked for functions its SIL
uses that aren't in it. `WIFFER_COMPILER=sil-route-verified` also runs the SIL verifier
on every function. SELF_HOST_ROADMAP.md SH6.

With `WIFFER_SILOPT=1`, `swiftc` stops before its performance passes and `lib/silopt` runs
in their place, for the programs in `/bin`; `WIFFER_SILOPT=all` includes the kernel. A call
that one of them erases without a reason fails the build. The check for missing functions
then compares with what those passes leave (`build/user/<name>.outline`). `wbuild` has the switch as `--silopt 0|1|all`.

`WIFFER_COMPILER=swallow ./build.sh` makes the kernel and some programs in `/bin` without
`swiftc`: our own compiler takes them from source to object, and an error of it fails the
build. The programs are listed in `tools/swallow/compile/PROGRAMS`; the build prints what our
compiler made, and all of it is checked for missing functions as above. The other programs
and the linker are the default build's, with the same cache keys.
`WIFFER_COMPILER=swallow-programs` (`wbuild --compiler swallow-programs`) leaves the kernel to
`swiftc`: when something fails, run the two and see which half it comes from. The plain
`./build.sh` still makes everything with `swiftc`. The host tool, `build/tools/swallowc/swallow`, is built
first (`tools/swallow/compile/build.sh`): 6.3 GB of memory for the parser library, which is
only made again when the parser changes, then 8 minutes and 3.7 GB. The kernel takes about
1.5 minutes and 2.0 GB, before the programs. Most listed programs take 300 to 650 MB,
`js` 1.1 GB, `bigtest` 1.9 GB, and `browse` 2.5 GB and 3.5 minutes. A program is listed only if a check starts it: of `./run.sh --test`, or for `bigtest` of `--selfhost` and for the `vk` programs of `--gpu` or `--venus`. SELF_HOST_ROADMAP.md SH9.

`WIFFER_STAGE1=1 WIFFER_COMPILER=swallow ./build.sh` (`wbuild --compiler swallow --stage1`) also
makes our compiler as a program for Wiffer, `build/user/swallow`, for the `--selfhost` image: about 13
more minutes and 6 GB. SELF_HOST_ROADMAP.md SH10.

`./run.sh --hosttest` skips libs with a `SLOW` marker. `./run.sh --hosttest
swallow` (Swallow's front end with the vendored swift-syntax) does two
whole-module compiles, about 10 minutes and 8 GB in all. So does `--hosttest silgen` (SILGen on
top of it): 15 minutes and 8.3 GB.
`tools/swallow/driver/build-driver.sh` builds the host driver
`build/tools/swallow`, about 4 minutes and 7 GB.
