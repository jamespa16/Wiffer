// `wbuild install`: a stub until SH11 (GPT, /boot) is in. The rest of SH12
// goes here: keep the old kernel.elf and rootfs.tar as .prev, write the new
// ones under temporary names, rename them into place, sync, and keep
// limine.conf's `wiffer` and `wiffer-previous` entries. BuildHost then needs
// rename and sync; nothing else in lib/build has to change.

let buildBootDirectory = "/boot"
/// What `install` copies to the boot partition.
let buildInstalled = ["build/kernel.elf", "build/rootfs.tar"]

/// False: nothing was installed (always, for now), and why.
func buildInstall<H: BuildHost>(_ host: H) -> Bool {
    host.complain("wbuild: install isn't implemented yet (SELF_HOST_ROADMAP.md SH12). Missing:")
    if !host.isDirectory(buildBootDirectory) {
        host.complain("  \(buildBootDirectory): no EFI system partition is mounted there (SH11)")
    }
    for f in buildInstalled where !host.isFile(f) { host.complain("  \(f): not built") }
    host.complain("  the installer: .prev copies, rename into place, sync, limine.conf entries")
    return false
}
