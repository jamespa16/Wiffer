protocol R {}; protocol C1 { associatedtype E; associatedtype X: C2 }; protocol C2 { associatedtype E }
extension Int: C2, C1 { typealias E = Int; typealias X = Int }
func f1<T, U: R & C1>(_: T, _: U) where T == Int, U == T {}  // ! no type for 'B' can satisfy both 'B == Swift.Int' and 'B : R'
func f2<T, U: R & C2>(_: T, _: U) where T == Int, U == T {}  // ! no type for 'B' can satisfy both 'B == Swift.Int' and 'B : R'
protocol C3 { associatedtype X: C3 where X.X == X }; struct S3: C3 { typealias X = S3 }
func f3<T, U: R & C3>(_: T, _: U) where T == S3, U == T {}  // ! no type for 'B' can satisfy both 'B == concrete2.S3' and 'B : R'
protocol C4: Sequence { associatedtype S: C4 where S.S == S, S.Element == Element }; struct S4<Z>: C4 { typealias S = Array<Z>; func makeIterator() -> IndexingIterator<[Z]> { fatalError() } }; extension Array: C4 { typealias S = [Element] }
func f4<T, U: R & C4>(_: T, _: U) where T == S4<Int>, U == T {}  // ! no type for 'B' can satisfy both 'B == concrete2.S4<Swift.Int>' and 'B : R'
func f5<T, U: R & C4>(_: T, _: U) where T == [Int], U == T {}  // ! no type for 'B' can satisfy both 'B == [Swift.Int]' and 'B : R'
