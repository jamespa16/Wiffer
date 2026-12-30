// /bin/wiffer-as: the assembler, lib/asm, inside Wiffer (SELF_HOST_ROADMAP.md SH13).
// The command line is tools/asm/asm_command.swift's, which the host tool has too.
Process.exit(asmCommand(Array(Process.args.dropFirst()), read: { try? FS.read($0) }, write: { (try? FS.write($0, $1)) != nil }))
