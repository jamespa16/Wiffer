// Associated types that needn't be copyable.
protocol RR: ~Copyable { associatedtype T: ~Copyable; var nc: T { get } }
func f<T: RR & ~Copyable>(_ t: borrowing T, _ f: (borrowing T.T) -> Int) -> Int { f(t.nc) }
func g<T: RR>(_ t: T, _ f: (borrowing T.T) -> Int) -> Int { f(t.nc) }
func h<T: RR & ~Copyable>(_ t: borrowing T, _ x: borrowing T.T, _ f: (borrowing T.T) -> Int) -> Int { f(x) }
