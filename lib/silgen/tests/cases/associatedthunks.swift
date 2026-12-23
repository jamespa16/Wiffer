// Thunks whose types have associated types.
extension Collection where Element: Comparable { var a: Bool { zip(self, dropFirst()).allSatisfy { $0 <= $1 } }; func b() -> Bool { zip(self, dropFirst()).allSatisfy { $0 <= $1 } }; func c() -> Bool { zip(self, self).allSatisfy { $0 <= $1 } }; func d() -> [Element] { sorted { $0 < $1 } } }
extension Collection { func e() -> Bool { zip(self, self).allSatisfy { _, _ in true } } }
extension Sequence { func f() -> Bool { zip(self, self).allSatisfy { _, _ in true } } }
extension Sequence where Element: Comparable { func g() -> Bool { zip(self, self).allSatisfy { $0 < $1 } } }
func h<C: Collection>(_ c: C) -> Bool where C.Element: Comparable { zip(c, c).allSatisfy { $0 < $1 } }
func i<C: Sequence>(_ c: C) -> Bool where C.Element: Comparable { zip(c, c).allSatisfy { $0 < $1 } }
