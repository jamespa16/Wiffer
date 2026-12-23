// Cases without a payload of an enum in memory.
enum Tok<T> { case one(T), many([T]), none, other }
enum Opt<T> { case some(T), none }
func a<T>(_ a: Tok<T>) -> Int { if case .none = a { 1 } else { 0 } }
func b<T>(_ a: Tok<T>) -> Int { switch a { case .none: 1; case .other: 2; default: 3 } }
func c<T>(_ a: Tok<T>) -> Int { switch a { case .none: 1; case .other: 2; case .one: 3; case .many: 4 } }
func d<T>(_ a: T?) -> Int { if case .none = a { 1 } else { 0 } }
func e<T>(_ a: Opt<T>) -> Int { if case .none = a { 1 } else { 0 } }
func f<T>(_ a: Opt<T>) -> Int { switch a { case .none: 1; case .some: 2 } }
func g<T>(_ a: T?) -> Int { switch a { case .none: 1; case .some: 2 } }
func h<T>(_ a: Tok<T>) -> Int { guard case .other = a else { return 1 }; return 2 }
func i<T>(_ a: Tok<T>) -> Int { if case .many(_) = a { 1 } else { 0 } }
func j<T>(_ a: Tok<T>) -> Int { if case .one(_) = a { 1 } else { 0 } }
