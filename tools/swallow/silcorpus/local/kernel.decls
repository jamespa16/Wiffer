// Types that the program declares in a function: SIL text names them, but upstream's
// printer leaves their declarations out. As in gpu_user_selftest.swift.
struct Baseline {
  @_hasStorage var frames: Int { get set }
  @_hasStorage var heap: Int { get set }
  @_hasStorage var region: UInt64 { get set }
  @_hasStorage var contexts: Int { get set }
  @_hasStorage var blobs: Int { get set }
}
