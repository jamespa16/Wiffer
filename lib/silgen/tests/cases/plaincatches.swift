// `catch` without a type: `error` is `any Error` once the `do` throws itself, and the type of the calls otherwise.
enum E: Error { case a, b(Int) }
struct G: Error { var c = 1 }
class C { var n = 1 }
func sink<T>(_ t: T) {}
func use(_ e: any Error) {}
func tf(_ i: Int) throws(E) -> Int { if i > 1 { throw E.b(i) }; return i }
func a1() { do { throw E.a } catch { sink(error) } }
func a2(_ i: Int) { do { if i > 1 { throw E.b(i) }; sink(i) } catch { use(error) } }
func a3(_ i: Int) { do { sink(try tf(i)) } catch { sink(error) } }
func a4(_ i: Int) { do { _ = try tf(i); throw E.a } catch { sink(error) } }
func a5(_ i: Int) { do throws(E) { throw .a } catch { sink(error) } }
func a6(_ i: Int) { do { sink(i) } catch { sink(error) } }
func a7(_ i: Int) throws { do { throw E.a } catch let x { throw x } }
func a8(_ i: Int) { do { throw E.b(i) } catch E.a { sink(1) } catch { sink(error) } }
func a9(_ i: Int) throws(E) { do { _ = try tf(i) } catch { throw error } }
func b1(_ i: Int) { do { throw G() } catch let g as G { sink(g.c) } catch { sink(error) } }
func b2(_ i: Int, _ c: C) { do { let d = c; if i > 0 { throw G(c: d.n) } } catch { sink(error) } }
func b3(_ i: Int) -> Int { let f = { () -> Int in do { throw E.a } catch { use(error); return 1 } }; return f() }
func b4(_ i: Int) { do { do { throw E.a } catch { throw G() } } catch { sink(error) } }
func b5(_ i: Int) { do { throw E.a } catch { } }
func b6(_ i: Int) { do { let x = try? tf(i); sink(x); throw G() } catch { do { throw error } catch { sink(error) } } }
