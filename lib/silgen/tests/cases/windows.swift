// A tree of windows with unowned parents, blending pixels.
import Swift
final class Win { var f: (x: Int, y: Int, w: Int, h: Int); var kids: [Win] = []; unowned(unsafe) var up: Win?; var onTap: ((Win, Int, Int) -> Bool)?; init(_ x: Int, _ y: Int, _ w: Int, _ h: Int, up: Win? = nil) { f = (x, y, w, h); self.up = up; up?.kids.append(self) }
 func hit(_ x: Int, _ y: Int) -> Win? { guard (0..<f.w) ~= x, (0..<f.h) ~= y else { return nil }; for k in kids.reversed() { if let r = k.hit(x - k.f.x, y - k.f.y) { return r } }; return self }
 func tap(_ x: Int, _ y: Int) { var w = hit(x, y); while let c = w { if c.onTap?(c, x, y) == true { return }; w = c.up } }
 func move(by d: (Int, Int)) { f.x += d.0; f.y += d.1; kids.removeAll { $0 === up }; kids.indices.forEach { kids[$0].f.w -= 1 } } }
func a() -> Int { let r = Win(0, 0, 9, 9), k = Win(1, 1, 3, 3, up: r); var n = 0; k.onTap = { w, x, _ in n += x + w.f.w; return n > 3 }; r.onTap = { _, _, y in n -= y; return true }; r.tap(2, 2); r.move(by: (1, 2)); return n }
func b(_ p: UnsafeMutablePointer<UInt32>, _ w: Int, _ c: (r: UInt8, g: UInt8, b: UInt8), a: UInt8 = 255) { for i in 0..<w { let o = p[i]; func mix(_ s: UInt8, _ sh: UInt32) -> UInt32 { let d = UInt8(truncatingIfNeeded: o >> sh); return UInt32((Int(s) * Int(a) + Int(d) * (255 - Int(a))) / 255) << sh }; p[i] = mix(c.r, 16) | mix(c.g, 8) | mix(c.b, 0) } }
