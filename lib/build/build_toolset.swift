// The command lines, for the two toolsets. Nothing here knows about files,
// caches or jobs: each function takes sources and returns the steps.

/// `upstream`: the build host, exactly build.sh's commands, whichever compiler, assembler and
/// linker its modes choose. `swallow`: Wiffer, where only our own tools exist, in /bin.
enum BuildToolset { case upstream, swallow }

/// What runs lib/silopt's passes in place of swiftc's performance pipeline.
enum BuildSilOpt { case none, programs, all }

/// Which of build.sh's modes (WIFFER_ASM, WIFFER_NOLTO, WIFFER_LINKER, WIFFER_COMPILER, WIFFER_SILOPT).
/// As it is: build.sh's default, all by our compiler.
struct BuildModes {
    /// WIFFER_COMPILER=upstream: all by swiftc.
    static var upstream: BuildModes {
        var modes = BuildModes()
        modes.ownKernel = false
        modes.ownPrograms = false
        return modes
    }

    /// Inside Wiffer, and the host's reference for it (WIFFER_STAGE1=1): our compiler, assembler
    /// and linker for everything.
    static func ownTools(stage1: Bool) -> BuildModes {
        var modes = BuildModes()
        modes.swallowAsm = true
        modes.wld = true
        modes.stage1 = stage1
        return modes
    }

    var swallowAsm = false
    var noLTO = false
    var wld = false
    /// Kernel and programs go from swiftc's SIL through lib/sillower; the linker is wld then.
    var silRoute = false {
        didSet { if silRoute { wld = true } }
    }
    /// ... and every function's SIL is verified before.
    var silVerify = false
    /// WIFFER_COMPILER=swallow-programs: the programs are made by our compiler alone.
    var ownPrograms = true
    /// WIFFER_COMPILER=swallow: and so is the kernel.
    var ownKernel = true {
        didSet { if ownKernel { ownPrograms = true } }
    }
    /// WIFFER_STAGE1=1, with `ownKernel`: our compiler, too, made by itself for Wiffer (`buildStage1`),
    /// and everything else as Wiffer makes it: with our assembler, linker and archive writer.
    var stage1 = false {
        didSet { if stage1 { wld = true; swallowAsm = true } }
    }
    /// WIFFER_SILOPT; without `silRoute` it says nothing.
    var silOpt = BuildSilOpt.none
    var optimizesPrograms: Bool { silRoute && silOpt != .none }
    var optimizesKernel: Bool { silRoute && silOpt == .all }

    /// wld can't link bitcode, so it implies plain objects.
    var plainObjects: Bool { noLTO || wld }
}

/// Where the upstream toolchain's own files are on this machine.
struct BuildUpstream {
    /// swiftc -print-target-info's runtimeResourcePath for x86_64-unknown-none-elf.
    var resources = ""
    /// The directory of the host's own Embedded libraries (for host tools).
    var hostEmbedded = ""
    var limineShare = ""
    /// `command -v` of these: their contents are part of the package's key.
    var bsdtar = "bsdtar", xorriso = "xorriso", limine = "limine"
    /// What build.sh calls TOOLCHAIN: the tools' paths and --version texts.
    var versions = ""

    var unicodeTables: String { resources + "/embedded/x86_64-unknown-none-elf/libswiftUnicodeDataTables.a" }
}

/// Where our own tools and what they read are.
struct BuildToolPaths {
    var compiler: String, assembler: String, linker: String
    /// The standard library's sources, one path in a line: the compiler's --stdlib.
    var stdlib: String
    /// libswiftUnicodeDataTables.a, linked into everything (grapheme breaks, normalization). It is
    /// the one thing that comes from the Swift toolchain as a binary, also in Wiffer.
    var unicodeTables: String

    static func host(_ unicodeTables: String) -> BuildToolPaths {
        BuildToolPaths(compiler: "build/tools/swallowc/swallow", assembler: "build/tools/wiffer-as", linker: "build/tools/wld",
                       stdlib: "build/tools/swallowc/stdlib.list", unicodeTables: unicodeTables)
    }
    /// The programs are /bin's (BuildHost.spawn).
    static let wiffer = BuildToolPaths(compiler: "swallow", assembler: "wiffer-as", linker: "wld",
                                       stdlib: "build/stdlib.list", unicodeTables: "/" + buildUnicodeName)
}

/// What a system that builds itself has besides /bin's programs, by its name in rootfs.tar:
/// WIFFER_STAGE1=1 puts it there, and so does every build inside such a system.
let buildCompilerName = "bin/swallow", buildUnicodeName = "lib/libswiftUnicodeDataTables.a"
/// The products' hashes of WIFFER_STAGE1=1's build, for `wbuild verify` in Wiffer.
let buildReference = "build/reference.sha256"

/// One line of a build.
enum BuildStep {
    /// Run a command; it must succeed. `stdout`: its output goes to this file.
    case run([String], stdout: String? = nil)
    /// Run a command without its error output.
    case runQuiet([String])
    /// Run a command that must print nothing, else fail with this message.
    case refuseOutput([String], String)
    /// Run a grep that must find nothing (exit status 1), else fail.
    case refuseMatch([String], String)
    /// Run llvm-nm on the kernel, and keep the list for the next step.
    case listSymbols([String])
    /// Disassemble the entry-point symbols (`$ENTRY_SYMS` in the arguments
    /// becomes their names) and refuse SSE there.
    case refuseSIMD([String])
    /// Write a line, then a file's contents, to a file.
    case prepend(line: String, input: String, output: String)
    /// Write the paths of all .swift files below a directory, in byte order, one in a line.
    case listSources(directory: String, output: String)
    /// Write a ustar archive (build_ustar.swift).
    case tar(output: String, parts: [BuildTarPart])

    /// The line --dry-run prints: the same text as WIFFER_PRINT_COMMANDS=1
    /// ./build.sh, and valid shell.
    var text: String {
        switch self {
        case .run(let argv, let stdout): return buildQuote(argv) + (stdout.map { " > " + $0 } ?? "")
        case .runQuiet(let argv): return buildQuote(argv) + " 2>/dev/null"
        case .refuseOutput(let argv, _), .listSymbols(let argv), .refuseSIMD(let argv): return buildQuote(argv)
        case .refuseMatch(let argv, _): return "! " + buildQuote(argv)
        case .prepend(let line, let input, let output): return "{ echo '\(line)'; cat \(input); } > \(output)"
        case .listSources(let directory, let output):
            return "find \(buildQuote(directory)) -name '*.swift' | LC_ALL=C sort > \(output)"
        case .tar(let output, let parts):
            return buildQuote(["wbuild", "tar", output] + parts.map { "\($0.name)=\($0.path)" })
        }
    }
}

// MARK: The commands. Those of the upstream toolset are exactly build.sh's
// (--hosttest build compares them), and Wiffer's are the same with other paths.

let buildEntrySymbols = "$ENTRY_SYMS"

/// Files outside *.swift and abi/ that the kernel compiles (build.sh's
/// lib/bytes/reader.swift and KERNEL_CRYPTO). KERNEL_USB, a glob, follows them
/// in build_graph.swift.
let buildKernelLibSources = [
    "lib/bytes/reader.swift", "lib/crypto/common.swift", "lib/crypto/tables.swift", "lib/crypto/sha2.swift",
    "lib/crypto/chacha.swift", "lib/crypto/drbg.swift",
]

/// What `silroute` is made from, and the declarations of the standard library.
let buildSilRouteLibraries = ["asm", "codegen", "nativesil", "siltext", "silload", "sillower"]
let buildSilRouteInputs = [
    "tools/swallow/silroute/hostfiles", "tools/swallow/silroute/build-silroute.sh",
    "tools/swallow/silcorpus/local", "tools/swallow/silcorpus/stdlib.sh",
    "vendor/swift-compiler-sources", "vendor/swift-stdlib/core", "hosttest/host.h", "hosttest/runtime.swift",
]
let buildSilOptInputs = [
    "lib/silopt/SRCS", "lib/silopt/tests/silopt_library.swift", "lib/silopt/tests/silopt_filecheck.swift", "tools/swallow/silroute/silopt",
]
/// swiftc stops before its performance pipeline.
let buildSilEarly = ["-Xfrontend", "-disable-sil-perf-optzns"]
let buildStdlibDecls = "build/silcorpus/Stdlib/Swift.decls"

/// The names of all programs. With `BuildModes.ownPrograms` one that is missing here is an error.
let buildOwnPrograms = "tools/swallow/compile/PROGRAMS"
let buildOwnLibraries = ["asm", "codegen", "nativesil", "silgen", "silload", "sillower", "silopt", "siltext", "swallow"]
let buildOwnInputs = [
    "tools/swallow/compile/build.sh", "tools/swallow/silgen/build.sh",
    "tools/swallow/silroute/check.swift", "tools/swallow/silroute/silopt/outline.swift", "tools/swallow/silroute/hostfiles",
    "vendor/swift-syntax/Sources", "vendor/swift-compiler-sources", "vendor/swift-stdlib", "hosttest/host.h",
]
/// Peak memory of our compiler for one of them, measured (305 to 350 MB, 520 to 650, 1130, 1860, 2540)
/// and about a quarter more: it follows what a program uses more than the size of its sources. One
/// that wasn't measured counts like the largest, browse.
func buildOwnMemoryMB(_ program: String) -> Int {
    switch program {
    case "alloc", "args", "cat", "clock", "crash", "echo", "gputest", "hello", "hexdump", "host", "iotest", "ls", "nc", "nettest",
         "ping", "sleep", "spin", "sysmon", "wc", "wintest": return 450
    case "fetch", "vkcompute", "vkinfo", "vkspin", "vktest", "wbuild", "wiffer-as", "wld": return 800
    case "js": return 1500
    case "bigtest": return 2300
    default: return 3200
    }
}
/// The same for the kernel (1990).
let buildOwnKernelMemoryMB = 2500
/// Our compiler as a program for Wiffer: the folder with its LIBS and SRCS, like user/<name>. With
/// optimization: at -Onone it was made in a third of the time and ran 32 times slower. Its stack is what cmpStackBytes in tools/swallow/compile/main.swift says. Only the
/// self-host image has it.
let buildStage1 = (name: "swallow", directory: "tools/swallow/compile/swallow", stack: "0x4000000",
                   options: ["--package-name", "swallow", "--parse-as-library"])
/// 5970 measured.
let buildStage1MemoryMB = 6500

/// A program's name as a module's: an identifier ("wiffer-as" -> "wiffer_as").
func buildModuleName(_ program: String) -> String {
    String(decoding: program.utf8.map { $0 == 0x2D ? 0x5F : $0 }, as: UTF8.self)
}

struct BuildCommands {
    var modes: BuildModes
    var paths: BuildUpstream
    var tools: BuildToolPaths
    /// llvm-nm and llvm-objdump look at what was linked. Wiffer has neither, and needs neither: wld
    /// refuses undefined symbols, and SIMD in the entry points (--no-simd).
    var hasLLVM: Bool

    private var target: [String] { ["-target", "x86_64-unknown-none-elf"] }
    private var plainCodegen: [String] { ["-O2", "-ffunction-sections", "-fdata-sections"] }
    private var kernelFlags: [String] { ["-mno-red-zone", "-mcmodel=kernel"] }

    private func assemble(_ args: [String]) -> BuildStep {
        .run(modes.swallowAsm ? [tools.assembler] + args : ["clang"] + target + args)
    }

    func wldTool() -> [BuildStep] { [.run(["tools/wld/build-wld.sh", "build/tools/wld"])] }

    func silRouteTool() -> [BuildStep] {
        [.run(["tools/swallow/silroute/build-silroute.sh"] + (modes.optimizesPrograms ? ["--silopt"] : []) + ["build/tools/silroute"]), .run(["tools/swallow/silcorpus/stdlib.sh"])]
    }

    func ownTool() -> [BuildStep] {
        [.run(["env", "LC_ALL=C", "OUT=build/tools/swallowc", "MIDDLE=-O", "BACK=-O", "LAST=-O", "tools/swallow/compile/build.sh"])]
    }

    func wbuildTool() -> [BuildStep] { [.run(["tools/wbuild/build-wbuild.sh", "build/tools/wbuild"])] }

    func asmTool(sources: [String]) -> [BuildStep] {
        [.run(["swiftc", "-enable-experimental-feature", "Embedded", "-wmo", "-parse-as-library", "-Osize",
               "-Xfrontend", "-disable-swift-specific-llvm-optzns", "-import-objc-header", "hosttest/host.h"]
              + sources + ["hosttest/runtime.swift", paths.hostEmbedded + "/libswiftUnicodeDataTables.a",
                           paths.hostEmbedded + "/libswiftEmbeddedPlatformPOSIX.a"]
              + (paths.hostEmbedded.hasSuffix("-apple-macos") ? [] : ["-lm"]) + ["-o", "build/tools/wiffer-as"])]
    }

    func kernel(sources: [String]) -> [BuildStep] {
        var compile = ["swiftc"] + target
        compile += ["-enable-experimental-feature", "Embedded", "-enable-experimental-feature", "SymbolLinkageMarkers",
                    "-enable-experimental-feature", "Extern", "-wmo", "-parse-as-library", "-Osize",
                    "-Xfrontend", "-disable-stack-protector", "-Xfrontend", "-disable-swift-specific-llvm-optzns",
                    "-import-objc-header", "bridge.h"]
        for f in kernelFlags { compile += ["-Xcc", f] }
        if modes.optimizesKernel { compile += buildSilEarly }
        compile += [modes.silRoute ? "-emit-sil" : "-emit-ir"] + sources + ["-o", modes.silRoute ? "build/kernel.sil" : "build/kernel.raw.ll"]

        // See build.sh step 2: String literals and static objects are reached
        // through the kernel image's lower-half alias.
        let literal = #"\(ptr (@\.str[^ ]*|@"\.str[^"]*") to i64\)"#
        let alias = "inttoptr (i64 add (i64 ptrtoint (ptr \\1 to i64), i64 140737488355328) to ptr)"
        let object = #"@"(\$es[0-9]+_swiftEmpty[^"]*|\$es[0-9]+_empty[A-Za-z]*Storage[^"]*|[^"]*Tv_r?)""#
        let rewrite = ["sed", "-E", "-e", "/^@llvm\\.used = /d",
                       "-e", "s/sub \\(i64 ptrtoint \(literal), i64 32\\)/sub (i64 ptrtoint (ptr \\1 to i64), i64 -140737488355296)/g",
                       "-e", "s/add \\(i64 ptrtoint \(literal), i64 9223372036854775776\\)/add (i64 ptrtoint (ptr \\1 to i64), i64 -9223231299366420512)/g",
                       "-e", "s/ (\(object))/ \(alias)/g", "build/kernel.raw.ll"]

        var link: [String]
        if modes.wld {
            link = [tools.linker, "-T", "linker.ld", "--gc-sections", "-z", "max-page-size=0x1000",
                    "--no-simd=kernel_main,ap_entry,*kernelEntry*,*apEnterStack*"]
        } else {
            link = ["ld.lld", "-T", "linker.ld", "-nostdlib", "-static", "--gc-sections", "-z", "norelro",
                    "-z", "max-page-size=0x1000", "--build-id=none", "--lto-O2"]
        }
        link += ["build/kernel.o", "build/cpu.o", "build/font.o", tools.unicodeTables, "-o", "build/kernel.elf"]
        let own = [tools.compiler, "--kernel", "--parse-as-library", "-o", "build/kernel.o", "--outline", "build/kernel.outline",
                   "--stdlib", "@" + tools.stdlib, "--module", "Bridge", "lib/swallow/shims/Bridge.swift", "--module", "main"]
        return (modes.ownKernel ? [.run(own + sources)] : [.run(compile)] + (modes.silRoute ? [
            silObject("build/kernel", ["kernel"], optimize: modes.optimizesKernel),
        ] : [
            .run(rewrite, stdout: "build/kernel.ll"),
            .refuseMatch(["grep", "-qE", "ptrtoint \(literal), i64 (32|9223372036854775776)\\)", "build/kernel.ll"],
                         "String literal reference not rewritten to the lower-half alias"),
            .run(["clang"] + target + (modes.plainObjects ? plainCodegen + kernelFlags : ["-flto"])
                 + ["-Wno-override-module", "-c", "build/kernel.ll", "-o", "build/kernel.o"]),
        ])) + [
            assemble(kernelFlags + ["-c", "cpu.S", "-o", "build/cpu.o"]),
            assemble(kernelFlags + ["-c", "font.S", "-o", "build/font.o"]),
            .run(link),
        ] + (modes.silRoute ? silCheck("build/kernel", "build/kernel.elf", ["kernel_main"], optimized: modes.optimizesKernel) : [])
          + (modes.ownKernel ? [.run([tools.compiler, "check", "build/kernel.outline", "build/kernel.elf", "kernel_main"])] : []) + (hasLLVM ? [
            .refuseOutput(["llvm-nm", "-u", "build/kernel.elf"], "undefined symbols"),
            .listSymbols(["llvm-nm", "build/kernel.elf"]),
            .refuseSIMD(["llvm-objdump", "-d", "--disassemble-symbols=" + buildEntrySymbols, "build/kernel.elf"]),
        ] : [])
    }

    /// <base>.sil to <base>.o. `optimize`: with our passes, and what they leave in <base>.outline.
    private func silObject(_ base: String, _ kind: [String], optimize: Bool) -> BuildStep {
        .run(["build/tools/silroute", "object", buildStdlibDecls, base + ".sil", base + ".o"] + kind
             + (optimize ? ["--optimize", "--outline", base + ".outline"] : []) + (modes.silVerify ? ["--verify"] : []))
    }

    /// Whether all is there that the SIL says, which goes then (browse's is 770 MB).
    private func silCheck(_ base: String, _ elf: String, _ entry: [String], optimized: Bool) -> [BuildStep] {
        [.run(["build/tools/silroute", "check", base + (optimized ? ".outline" : ".sil"), elf] + entry), .run(["rm", base + ".sil"])]
    }

    /// libwiffer's assembly, linked into every program.
    func userStart() -> [BuildStep] {
        [assemble(["-c", "user/libwiffer/start.S", "-o", "build/user/start.o"]),
         assemble(["-c", "user/libwiffer/font.S", "-o", "build/user/font.o"])]
    }

    /// `own`: by our compiler alone.
    func program(_ p: BuildProgram, own: Bool) -> [BuildStep] {
        let out = "build/user/" + p.name, module = buildModuleName(p.name), isStage1 = p.directory == buildStage1.directory
        var compile = ["swiftc"] + target
        compile += ["-enable-experimental-feature", "Embedded", "-enable-experimental-feature", "Extern", "-wmo", "-Osize",
                    "-Xfrontend", "-disable-stack-protector", "-Xfrontend", "-disable-swift-specific-llvm-optzns"]
        compile += p.flags + ["-module-name", module] + (modes.optimizesPrograms ? buildSilEarly : []) + [modes.silRoute ? "-emit-sil" : "-emit-ir"] + p.sources + ["-o", out + (modes.silRoute ? ".sil" : ".ll")]
        var link: [String]
        if modes.wld {
            link = [tools.linker, "-T", "user/user.ld", "--gc-sections", "-z", "max-page-size=0x1000"]
                + (isStage1 ? ["-z", "stack-size=" + buildStage1.stack] : [])
        } else {
            link = ["ld.lld", "-T", "user/user.ld", "-nostdlib", "-static", "--gc-sections", "-z", "max-page-size=0x1000",
                    "--build-id=none", "--lto-O2", "-mllvm", "-relocation-model=pic"]
        }
        link += [out + ".o", "build/user/start.o", "build/user/font.o", tools.unicodeTables, "-o", out]
        if own {
            return [
                .run([tools.compiler] + (isStage1 ? buildStage1.options : []) + ["-o", out + ".o", "--outline", out + ".outline", "--stdlib", "@" + tools.stdlib, "--module", module] + p.sources),
                .run(link),
                .run([tools.compiler, "check", out + ".outline", out]),
            ] + (hasLLVM ? [.refuseOutput(["llvm-nm", "-u", out], "undefined symbols in \(p.name)")] : [])
        }
        return [
            .run(compile),
        ] + (modes.silRoute ? [
            silObject(out, [], optimize: modes.optimizesPrograms),
        ] : [
            .run(["clang"] + target + (modes.plainObjects ? plainCodegen : ["-flto"])
                 + ["-fPIC", "-Wno-override-module", "-c", out + ".ll", "-o", out + ".o"]),
        ]) + [
            .run(link),
        ] + (modes.silRoute ? silCheck(out, out, [], optimized: modes.optimizesPrograms) : []) + [
            .refuseOutput(["llvm-nm", "-u", out], "undefined symbols in \(p.name)"),
        ]
    }

    /// rootfs.tar and the two ISOs.
    func package(programs: [String]) -> [BuildStep] {
        var steps: [BuildStep] = [
            .run(["rm", "-rf", "build/rootfs"]),
            .run(["cp", "-R", "rootfs", "build/rootfs"]),
            .run(["mkdir", "-p", "build/rootfs/bin"]),
            .run(["cp", "-R", "lib/js/fixtures/bench", "build/rootfs/js/bench"]),
        ]
        for p in programs { steps.append(.run(["cp", "build/user/" + p, "build/rootfs/bin/"])) }
        if modes.stage1 {
            // The bytes that Wiffer's own build has (`rootfs`), with what it needs to build itself.
            steps += [.run(["build/tools/wbuild", "tar", "build/rootfs.tar", ".=build/rootfs", buildCompilerName + "=build/user/" + buildStage1.name,
                            buildUnicodeName + "=" + tools.unicodeTables]),
                      .run(["build/tools/wbuild", "--stage1", "manifest", buildReference])]
        } else {
            steps.append(.run(["env", "COPYFILE_DISABLE=1", "bsdtar", "--format", "ustar", "--no-mac-metadata", "--no-xattrs",
                               "--no-fflags", "--uid", "0", "--gid", "0", "--uname", "root", "--gname", "root",
                               "-cf", "build/rootfs.tar", "-C", "build/rootfs", "."]))
        }
        steps += iso("build/wiffer.iso", entry: 1)
        steps += iso("build/wiffer-nodesktop.iso", entry: 2)
        return steps
    }

    private func iso(_ path: String, entry: Int) -> [BuildStep] {
        let root = "build/iso_root", limine = paths.limineShare
        return [
            .run(["rm", "-rf", root]),
            .run(["mkdir", "-p", root + "/boot/limine", root + "/EFI/BOOT"]),
            .run(["cp", "build/kernel.elf", "build/rootfs.tar", "tests/fixtures/fat32-lfn.sparse", root + "/boot/"]),
            .prepend(line: "default_entry: \(entry)", input: "limine.conf", output: root + "/boot/limine/limine.conf"),
            .run(["cp", limine + "/limine-bios.sys", limine + "/limine-bios-cd.bin", limine + "/limine-uefi-cd.bin",
                  root + "/boot/limine/"]),
            .run(["cp", limine + "/BOOTX64.EFI", limine + "/BOOTIA32.EFI", root + "/EFI/BOOT/"]),
            .runQuiet(["xorriso", "-as", "mkisofs", "-R", "-r", "-J", "-b", "boot/limine/limine-bios-cd.bin",
                       "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table", "-hfsplus",
                       "-apm-block-size", "2048", "--efi-boot", "boot/limine/limine-uefi-cd.bin",
                       "-efi-boot-part", "--efi-boot-image", "--protective-msdos-label", root, "-o", path]),
            .runQuiet(["limine", "bios-install", path]),
        ]
    }

    /// In Wiffer: rootfs.tar alone, without a copy of the files first, and no ISO: the disk image and
    /// `wbuild install` take its place. `carried`: files that this build doesn't make.
    func rootfs(programs: [String], carried: [BuildTarPart]) -> [BuildStep] {
        [.tar(output: "build/rootfs.tar",
              parts: [BuildTarPart(name: ".", path: "rootfs"), BuildTarPart(name: "js/bench", path: "lib/js/fixtures/bench")]
                + programs.map { BuildTarPart(name: "bin/" + $0, path: "build/user/" + $0) } + carried)]
    }
}
