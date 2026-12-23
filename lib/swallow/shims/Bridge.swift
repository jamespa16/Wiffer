// bridge.h as the Swift that swiftc imports it as: Swallow reads no C headers, so the
// kernel is checked with this file as a module of its own before it. The host test holds
// the names against the header; `compare.sh x:kernel` the types, where they are used.

import Swift

@_extern(c) public func wm_outb(_ port: UInt16, _ value: UInt8)
@_extern(c) public func wm_inb(_ port: UInt16) -> UInt8
@_extern(c) public func wm_outw(_ port: UInt16, _ value: UInt16)
@_extern(c) public func wm_inw(_ port: UInt16) -> UInt16
@_extern(c) public func wm_outl(_ port: UInt16, _ value: UInt32)
@_extern(c) public func wm_inl(_ port: UInt16) -> UInt32
@_extern(c) public func wm_sti()
@_extern(c) public func wm_cli()
@_extern(c) public func wm_hlt()
@_extern(c) public func wm_sti_hlt()
@_extern(c) public func wm_compiler_barrier()
@_extern(c) public func wm_pause()
@_extern(c) public func wm_wbinvd()
@_extern(c) public func wm_fninit()
@_extern(c) public func wm_invlpg(_ address: UInt64)
@_extern(c) public func wm_stac()
@_extern(c) public func wm_clac()
@_extern(c) public func wm_lidt(_ p: UnsafeRawPointer!)
@_extern(c) public func wm_sgdt(_ p: UnsafeMutableRawPointer!)
@_extern(c) public func wm_sidt(_ p: UnsafeMutableRawPointer!)
@_extern(c) public func wm_read_tr() -> UInt16
@_extern(c) public func wm_read_cs() -> UInt16
@_extern(c) public func wm_read_ss() -> UInt16
@_extern(c) public func wm_load_ss(_ sel: UInt16)
@_extern(c) public func wm_read_cr0() -> UInt64
@_extern(c) public func wm_read_cr2() -> UInt64
@_extern(c) public func wm_read_cr3() -> UInt64
@_extern(c) public func wm_read_cr4() -> UInt64
@_extern(c) public func wm_write_cr0(_ v: UInt64)
@_extern(c) public func wm_write_cr3(_ v: UInt64)
@_extern(c) public func wm_write_cr4(_ v: UInt64)
@_extern(c) public func wm_read_rflags() -> UInt64
@_extern(c) public func wm_read_mxcsr() -> UInt32
@_extern(c) public func wm_switch_stack(_ top: UInt64, _ arg: UInt64, _ fn: (@convention(c) (UInt64) -> Void)!) -> Never
@_extern(c) public func wm_rdtsc() -> UInt64
@_extern(c) public func wm_rdmsr(_ msr: UInt32) -> UInt64
@_extern(c) public func wm_wrmsr(_ msr: UInt32, _ value: UInt64)
@_extern(c) public func wm_gs_word0() -> UInt64
@_extern(c) public func wm_gs_word1() -> UInt64
@_extern(c) public func wm_cpuid(_ leaf: UInt32, _ subleaf: UInt32, _ out: UnsafeMutablePointer<UInt32>!)
@_extern(c) public func wm_rdrand(_ out: UnsafeMutablePointer<UInt64>!) -> Int32
@_extern(c) public func wm_rdseed(_ out: UnsafeMutablePointer<UInt64>!) -> Int32
@_extern(c) public func wm_atomic_load64(_ p: UnsafePointer<UInt64>!) -> UInt64
@_extern(c) public func wm_atomic_store64(_ p: UnsafeMutablePointer<UInt64>!, _ v: UInt64)
@_extern(c) public func wm_atomic_cas64(_ p: UnsafeMutablePointer<UInt64>!, _ expected: UInt64, _ desired: UInt64) -> Int32
@_extern(c) public func wm_atomic_fetch_add64(_ p: UnsafeMutablePointer<UInt64>!, _ v: UInt64) -> UInt64
@_extern(c) public func wm_atomic_fetch_or64(_ p: UnsafeMutablePointer<UInt64>!, _ v: UInt64) -> UInt64
@_extern(c) public func wm_atomic_fetch_and64(_ p: UnsafeMutablePointer<UInt64>!, _ v: UInt64) -> UInt64
@_extern(c) public func wm_dma_load16(_ p: UnsafeRawPointer!) -> UInt16
@_extern(c) public func wm_dma_store16(_ p: UnsafeMutableRawPointer!, _ v: UInt16)
@_extern(c) public func wm_dma_load8(_ p: UnsafeRawPointer!) -> UInt8
@_extern(c) public func wm_dma_fence()
@_extern(c) public func wm_mmio_read8(_ p: UnsafeRawPointer!) -> UInt8
@_extern(c) public func wm_mmio_read16(_ p: UnsafeRawPointer!) -> UInt16
@_extern(c) public func wm_mmio_read32(_ p: UnsafeRawPointer!) -> UInt32
@_extern(c) public func wm_mmio_read64(_ p: UnsafeRawPointer!) -> UInt64
@_extern(c) public func wm_mmio_write8(_ p: UnsafeMutableRawPointer!, _ v: UInt8)
@_extern(c) public func wm_mmio_write16(_ p: UnsafeMutableRawPointer!, _ v: UInt16)
@_extern(c) public func wm_mmio_write32(_ p: UnsafeMutableRawPointer!, _ v: UInt32)
@_extern(c) public func wm_mmio_write64(_ p: UnsafeMutableRawPointer!, _ v: UInt64)
