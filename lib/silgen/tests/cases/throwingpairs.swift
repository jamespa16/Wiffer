protocol P { func q() -> String; var p: Int { get } }
func g() throws -> Int { 1 }
func pick<T>(_ x: T) -> T { x }
func a(_ p: any P) throws -> [String: Int] { [pick(p).q(): try g()] }
func b(_ p: any P) throws -> [String: Int] { [p.q(): try g(), pick(p).q(): try g()] }
func c(_ p: any P) throws -> [(String, Int)] { [(pick(p).q(), try g())] }
func d(_ p: any P) throws -> (String, Int) { (pick(p).q(), try g()) }
func e<T: P>(_ p: T) throws -> [Int: String] { [pick(p).p: pick(p).q(), try g(): pick(p).q()] }
