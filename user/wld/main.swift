// /bin/wld: the linker, lib/wld, inside Wiffer (SELF_HOST_ROADMAP.md SH13).
// The command line is tools/wld/wld_command.swift's, which the host tool has too.
Process.exit(wldCommand(Array(Process.args.dropFirst()), read: { try? FS.read($0) }, write: { (try? FS.write($0, $1)) != nil }))
