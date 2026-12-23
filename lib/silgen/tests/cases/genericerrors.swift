// Errors of a generic type in do/catch.
enum Re<S, F: Error> { case ok(S), no(F)
  init(catching body: () throws(F) -> S) { do { self = .ok(try body()) } catch { self = .no(error) } } }
func f<E: Error>(_ b: () throws(E) -> Int, _ r: inout E?) -> Int { do { return try b() } catch { r = error }; return 2 }
func g<E: Error>(_ b: () throws(E) -> Int) -> Int { l: do { if try b() == 2 { break l }; _ = try b() } catch { return 1 }; return 2 }
