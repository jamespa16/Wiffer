// libwiffer's assembly entry points (start.S, font.S), declared for Swift.
// (SH1: replaces libwiffer.h, the bridging header.)

/// The raw system call: number, then up to six arguments (abi/syscalls.swift).
@_extern(c, "wiffer_syscall")
func wiffer_syscall(_ n: UInt64, _ a1: UInt64, _ a2: UInt64, _ a3: UInt64, _ a4: UInt64,
                    _ a5: UInt64, _ a6: UInt64) -> Int64

@_extern(c, "wiffer_rdtsc") func wiffer_rdtsc() -> UInt64
/// A `pause` the optimiser can't remove (busy loops).
@_extern(c, "wiffer_pause") func wiffer_pause()

// Deliberate faults for `crash`.
@_extern(c, "wiffer_fault_ud2") func wiffer_fault_ud2()
@_extern(c, "wiffer_fault_div0") func wiffer_fault_div0()
@_extern(c, "wiffer_fault_int3") func wiffer_fault_int3()
@_extern(c, "wiffer_fault_hlt") func wiffer_fault_hlt()
@_extern(c, "wiffer_fault_cli") func wiffer_fault_cli()
@_extern(c, "wiffer_fault_in") func wiffer_fault_in()

/// font.S: the Spleen 8x16 PSF font every program carries (dropped by the
/// linker when unused) and its size in bytes.
@_extern(c, "wiffer_font_data") func wiffer_font_data() -> UnsafePointer<UInt8>?
@_extern(c, "wiffer_font_size") func wiffer_font_size() -> UInt64
