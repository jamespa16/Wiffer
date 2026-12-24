// Types that Embedded Swift doesn't have, or nobody, where a body writes them.
struct UtS: Hashable { }
func ut1(_ s: UtS) { let r: AnyHashable? = s; _ = r }
func ut2(_ s: UtS) { _ = [AnyHashable]() ; _ = s as AnyHashable; _ = s is AnyHashable }
func ut3(_ s: AnyHashable) { }
func ut4() { let f = { (x: AnyHashable) in }; _ = f; _ = AnyHashable.self }
@available(*, unavailable) struct UtOld { init() { } }
func ut5() { let o: UtOld? = nil; _ = o; _ = UtOld() }
