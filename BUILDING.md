Run `./build.sh` to build the kernel, user programs, and both bootable ISOs.
Python 3 is required for hashing build inputs, alongside the existing Swift,
LLVM, Limine, bsdtar, and xorriso tools.

Our own compiler, Swallow, takes the kernel and every program in `/bin` from source to
object (SELF_HOST_ROADMAP.md SH9, SH10). `swiftc` makes that compiler, the host tool
`build/tools/swallowc/swallow`, first (`tools/swallow/compile/build.sh`): about 9 minutes and
6.3 GB of memory for the parser library, which is only made again when the parser changes. So
the first build of a checkout takes about 16 minutes on an M3, and one with the tool there 7.
The tool is made again after a change of its sources, `build.sh` or the toolchain, not of
Wiffer's. The kernel takes 2.0 GB, most programs 300 to 650 MB, `js` 1.1 GB, `bigtest` 1.9 GB,
and `browse` 2.5 GB and 3 minutes.

An error of our compiler fails the build: `swiftc` never steps in. What it made is marked
`(swallow)` and checked for functions that its SIL uses and that aren't in it.
`tools/swallow/compile/PROGRAMS` lists every program; one that is missing there is an error.
Before you list a new one, see that a check starts it: of `./run.sh --test`, or of
`--selfhost`, `--gpu` or `--venus`.

`WIFFER_COMPILER=upstream ./build.sh` (`wbuild --compiler upstream`) makes everything with
`swiftc`, in 6.5 minutes. When something fails, run that, too: it says whether our compiler is
to blame. `WIFFER_COMPILER=swallow-programs` leaves only the kernel to `swiftc`, which says in
which half it is. Test `upstream` with `./run.sh --test` from time to time, or it stops being
a way back. Each has its own cache keys, but they share the output paths, so switching
rebuilds.

**Stages.** Stage 0 is the host tool above, which `swiftc` makes. Stage 1 is the same source compiled by
stage 0: `/bin/swallow`, a program for Wiffer, since our back end only makes x86-64 code for it. Stage 2 is
what stage 1 makes of that source, inside Wiffer, and must be stage 1, byte for byte. No compiler is
checked in: a new checkout needs the swift.org toolchain to begin with. A Wiffer that was built with
stage 1 needs no host any more: it has the compiler, `/bin/wld`, `/bin/wiffer-as`, `/bin/wbuild` and, from
that toolchain, `/lib/libswiftUnicodeDataTables.a`.

`WIFFER_STAGE1=1 ./build.sh` (`wbuild --stage1`) also makes our compiler as a program for
Wiffer, `build/user/swallow`, for the `--selfhost` image: about 13 more minutes and 6 GB.
It makes everything as Wiffer itself does, with our assembler, our linker and wbuild's archive
writer (`WIFFER_ASM` and `WIFFER_LINKER` don't count then), and writes the hashes to
`build/reference.sha256`. SELF_HOST_ROADMAP.md SH10, SH13.

**Building inside Wiffer.** `WIFFER_STAGE1=1 ./run.sh --selfhost`, then `cd /disk/src/wiffer`,
`wbuild hello` (or `kernel`, or nothing for all; `--times` says how far it is) and `wbuild verify
../wiffer.reference hello`. `tools/selfhost/rebuild.py hello` does that without a window, and
compares the bytes on the host, too: `--carry hello kernel rootfs` takes the other programs from the
host's build, `all` is the whole tree, `all swallow` the compiler as well (it has only run with `--mem 12G`), and
`--install` installs the result, reboots and builds again. `--edit hello` (or `kernel`) changes a source in
Wiffer's editor and undoes it, with a build after each, and `--harness` runs `./run.sh --test --selfhost` on what the last such
run made. Without KVM a compile takes 13 to 15 times as long as on the host.

`WIFFER_STAGE1=1 ./run.sh --test --selfhost` also has Wiffer build `hello`, and with KVM `fetch`, and
compares them with the host's (`selfhost-build`); after any other build it says `SKIP`.

Successful kernel and user builds are cached separately in `build/cache/`.
Keys include source contents and paths, dependency manifests, headers, fonts,
linker scripts, compiler versions, and build scripts. Changing a shared library
rebuilds its consumers; changing one program rebuilds that program. Rootfs and
ISO generation is also skipped when its inputs are unchanged. Missing final
outputs are rebuilt. Failed stages do not record a successful cache entry.

User programs compile with up to four concurrent jobs by default. Adjust for
available memory and CPUs with `WIFFER_JOBS=2 ./build.sh`. Each job performs a
whole-module optimized Swift compilation and link, so large values can use
substantial memory. Kernel compilation remains serial and optimization flags
are unchanged.

Use `WIFFER_REBUILD=1 ./build.sh` to force all stages to rebuild. Removing
`build/` also performs a clean build. Avoid running separate builds concurrently
in the same checkout because they share output paths.

`WIFFER_ASM=swallow ./build.sh` assembles `cpu.S`, `font.S` and libwiffer's
`.S` files with Wiffer's own assembler (`lib/asm`, through the host driver
`build/tools/wiffer-as`, built and cached on first use) instead of clang
(SELF_HOST_ROADMAP.md SH2). The mode is part of every cache key.
`WIFFER_NOLTO=1` compiles what `swiftc` and `clang` make to plain objects (`-O2 -ffunction-sections
-fdata-sections`) instead of LTO bitcode and links them with ld.lld; our compiler always makes plain ones.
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

`./run.sh --hosttest` skips libs with a `SLOW` marker. `./run.sh --hosttest
swallow` (Swallow's front end with the vendored swift-syntax) does two
whole-module compiles, about 10 minutes and 8 GB in all. So does `--hosttest silgen` (SILGen on
top of it): 15 minutes and 8.3 GB.
`tools/swallow/driver/build-driver.sh` builds the host driver
`build/tools/swallow`, about 4 minutes and 7 GB.
