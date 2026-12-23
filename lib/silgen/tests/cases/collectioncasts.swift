// Arrays and dictionaries whose elements convert.
func l(_ a: [Any]) -> [Int] { a.compactMap { $0 as? Int } }
func m(_ a: [Int]) -> [Any] { a }
func n(_ d: [String: Int]) -> [String: Any] { d }
