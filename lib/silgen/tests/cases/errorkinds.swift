// Errors thrown, caught by kind and as a Result.
enum Err: Error { case a, b(Int) }
func y(_ x: Int) throws -> Int { if x > 1 { throw Err.b(x) }; return x }
func z(_ x: Int) -> Int { do { return try y(x) } catch Err.a { return 1 } catch let e as Err { if case .b(let n) = e { return n }; return 2 } catch { return 3 } }
func zz(_ x: Int) -> Result<Int, any Error> { Result { try y(x) } }
