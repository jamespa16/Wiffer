/// 128 MiB of .bss (statically zero: nothing touches it before we do).
nonisolated(unsafe) var bigTable = InlineArray<0x100_0000, Int>(repeating: 0)
