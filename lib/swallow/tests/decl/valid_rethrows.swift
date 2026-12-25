// Closures and local functions of a `rethrows` function count as not throwing by themselves.
enum X: Error { case a }
func t(_ i: Int) throws {}
func a(_ h: (Int) throws -> Void) rethrows { try { try t(1) }() }
func b(_ h: (Int) throws -> Void) rethrows { try { throw X.a }() }
func c(_ h: (Int) throws -> Void) rethrows { try { () throws -> Void in try t(1) }() }
func d(_ h: (Int) throws -> Void) rethrows { try { (i: Int) in try t(1) }(1) }
func e(_ h: (Int) throws -> Void) rethrows { try withoutActuallyEscaping(h) { g in throw X.a } }
func f(_ h: (Int) throws -> Void) rethrows { try withoutActuallyEscaping(h, do: { g in try g(1); try t(1) }) }
func l(_ h: (Int) throws -> Void) rethrows { func m() throws { try t(1) }; try m() }
func m(_ h: () throws -> Void) rethrows { func m() throws { throw X.a }; try m() }
func n(_ h: () throws -> Void) rethrows { try [1].forEach { _ in throw X.a } }
func o(_ h: () throws -> Void) rethrows { try m { throw X.a } }
func p(_ h: () throws -> Void) rethrows { do { try h() } catch { try m { throw X.a } } }
class Q { func f<T: Sequence>(_ t: T) where T.Element == [Self] {}; func g<T: Sequence>(_ t: T) where T: Collection, T.Element == Self? {} }
