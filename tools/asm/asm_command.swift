// wiffer-as's command line, for both drivers: wiffer_as.swift (the build host)
// and user/wiffer-as (Wiffer). They supply the files.
//
//   wiffer-as [-o out.o] [clang-style flags, ignored] input.S
//
// .incbin paths are relative to the current directory (the repository root
// in a build, as with clang).

/// `args` without the program's name. `read`: a whole file, or nil; `write`:
/// a file, whole, or false. The exit status.
func asmCommand(_ args: [String], read: (String) -> [UInt8]?, write: (String, [UInt8]) -> Bool) -> Int32 {
    var input: String? = nil
    var output = "a.out"
    var i = 0
    while i < args.count {
        let a = args[i]
        if a == "-o" && i + 1 < args.count { output = args[i + 1]; i += 2; continue }
        if a == "-target" && i + 1 < args.count { i += 2; continue }
        if a.hasPrefix("-") && a.utf8.count > 1 { i += 1; continue }   // -c, -mcmodel etc.: no effect on assembly
        input = a
        i += 1
    }
    guard let path = input else {
        print("usage: wiffer-as [-o out.o] input.S")
        return 2
    }
    guard let source = read(path) else {
        print("wiffer-as: can't read \(path)")
        return 1
    }
    do throws(AsmError) {
        let object = try asmAssemble(source, include: read)
        if write(output, object) { return 0 }
        print("wiffer-as: can't write \(output)")
    } catch {
        print("\(path):\(error.line): error: \(error.message)")
    }
    return 1
}
