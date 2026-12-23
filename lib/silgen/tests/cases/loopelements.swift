// Loops over tuples in memory.
func a<T>(_ y: ((Int, String), T)) { let x = y; _ = x }
func b<T>(_ y: (String, T)) { let x = y; _ = x }
func c<T>(_ a: [(String, T)]) { for x in a { _ = x } }
func d<T>(_ a: [((Int, String), T)]) { for x in a { _ = x } }
func e<T>(_ a: [(String, T)]) { for x in a { _ = x.0 } }
func f<T>(_ a: [(String, T)]) { for x in a { for y in a { _ = y; _ = x } } }
func g<T>(_ a: [(String, T)]) { for (i, _) in a { _ = i }; for x in a { _ = x } }
