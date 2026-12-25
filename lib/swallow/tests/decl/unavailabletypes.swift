// Types that Embedded Swift doesn't have, or nobody, where a body writes them.
struct UtS: Hashable { }
func ut1(_ s: UtS) { let r: AnyHashable? = s; _ = r }  // ! 'AnyHashable' is unavailable
func ut2(_ s: UtS) { _ = [AnyHashable]() ; _ = s as AnyHashable; _ = s is AnyHashable }  // ! 'AnyHashable' is unavailable | 'AnyHashable' is unavailable | 'AnyHashable' is unavailable
func ut3(_ s: AnyHashable) { }  // ! 'AnyHashable' is unavailable
func ut4() { let f = { (x: AnyHashable) in }; _ = f; _ = AnyHashable.self }  // ! 'AnyHashable' is unavailable | 'AnyHashable' is unavailable
@available(*, unavailable) struct UtOld { init() { } }
func ut5() { let o: UtOld? = nil; _ = o; _ = UtOld() }  // ! 'UtOld' is unavailable | 'UtOld' is unavailable
