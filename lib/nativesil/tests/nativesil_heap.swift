// Bytes that malloc has given out, for the leak and size checks. 0 where the platform
// can't tell; the checks then pass.

#if os(macOS)
@_silgen_name("malloc_zone_statistics")
private func ntZoneStatistics(_ zone: UnsafeMutableRawPointer?, _ statistics: UnsafeMutableRawPointer)
func ntHeapBytes() -> Int {
    var s = (0, 0, 0, 0)        // malloc_statistics_t; the first field is a 32-bit count
    withUnsafeMutableBytes(of: &s) { ntZoneStatistics(nil, $0.baseAddress!) }
    return s.1
}
#else
func ntHeapBytes() -> Int { 0 }
#endif
