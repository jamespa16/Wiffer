// Functions that throw a type parameter `E`: called, thrown on as `any Error`, as arguments
// and results of another type, and as the witness of a protocol.
final class Keep { var n = 0 }
enum Bad: Error { case plain, text(String) }
func plain(_ b: () throws -> Int) throws -> Int { try b() }
func plainEsc(_ b: @escaping () throws -> Int) -> () throws -> Int { b }
func gen<T, X: Error>(_ b: () throws(X) -> T) throws(X) -> T { try b() }
func thunk<E: Error>(_ e: E, _ b: () throws(E) -> Int) throws -> Int { try plain(b) }
func thunkEsc<E: Error>(_ e: E, _ b: @escaping () throws(E) -> Int) -> () throws -> Int { plainEsc(b) }
func thunkGen<E: Error, T>(_ e: E, _ b: @escaping (T) throws(E) -> T) -> (T) throws -> T { b }
func thunkBad(_ b: @escaping (Keep) throws(Bad) -> Keep) -> (Keep) throws -> Keep { b }
func opt<E: Error>(_ e: E, _ b: () throws(E) -> Int) -> Int? { try? b() }
func deferred<E: Error>(_ e: E, _ k: Keep, _ b: () throws(E) -> Int) throws -> Int { defer { k.n += 1 }; let l = k; return try b() + l.n }
func same<E: Error>(_ e: E, _ k: Keep, _ b: () throws(E) -> Int) throws(E) -> Int { defer { k.n += 1 }; if k.n > 3 { throw e }; return try b() }
func rethrown<E: Error>(_ e: E, _ b: () throws(E) -> Int) throws -> Int { do { return try b() } catch { throw error } }
func rethrownSame<E: Error>(_ e: E, _ b: () throws(E) -> Int) throws(E) -> Int { do { return try b() } catch { throw error } }
func stored<E: Error>(_ e: E, _ b: () throws(E) -> Int) -> (any Error)? { do { _ = try b(); return nil } catch { return error } }
func cast<E: Error>(_ e: E, _ b: () throws(E) -> Int) -> Int { do { return try b() } catch let x as Bad { if case .text(let s) = x { return s.utf8.count }; return 1 } catch { return 2 } }
func twice<E: Error, G: Error>(_ e: E, _ g: G, _ b: () throws(E) -> Int, _ c: () throws(G) -> Int) throws -> Int { try b() + c() }
func twiceSome<E: Error, G: Error>(_ e: E, _ g: G, _ b: () throws(E) -> Int, _ c: () throws(G) -> Int) -> Int { do { return try b() + c() } catch { return 0 } }
func nested<E: Error>(_ e: E, _ b: () throws(E) -> Int) throws -> Int { try gen { () throws(E) -> Int in try gen { () throws(E) -> Int in try b() } } }
func untyped<E: Error>(_ e: E, _ b: () throws(E) -> Int) throws -> Int { try gen { try b() } }
protocol Source { associatedtype Failure: Error; associatedtype Out; mutating func next() throws(Failure) -> Out? }
func all<S: Source>(_ s: S) throws -> [S.Out] { var s = s, r: [S.Out] = []; while let x = try s.next() { r.append(x) }; return r }
func allTyped<S: Source>(_ s: S) throws(S.Failure) -> [S.Out] { var s = s, r: [S.Out] = []; while let x = try s.next() { r.append(x) }; return r }
struct Never1: Source { mutating func next() -> Int? { nil } }
struct Bads: Source { var k: Keep; mutating func next() throws(Bad) -> Keep? { throw .text("a") } }
func use(_ k: Keep) throws -> Int { _ = try all(Never1()); _ = try allTyped(Bads(k: k)); return allTyped(Never1()).count }
func result<E: Error>(_ e: E, _ b: () throws(E) -> Keep) -> Result<Keep, E> { do { return .success(try b()) } catch { return .failure(error) } }
func get<E: Error>(_ r: Result<Keep, E>) throws -> Keep { try r.get() }
func getTyped<E: Error>(_ r: Result<Keep, E>) throws(E) -> Keep { switch r { case .success(let k): return k; case .failure(let e): throw e } }
