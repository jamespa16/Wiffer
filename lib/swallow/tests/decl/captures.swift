func t(_ i: Int) throws -> Int { i }
func a() { _ = { [n = t(1)] in n } }  // ! call can throw but is not marked with 'try'
func b() { _ = { [n = try t(1)] in n } }  // ! errors thrown from here are not handled
func c() throws { _ = { [n = t(1)] in n } }  // ! call can throw but is not marked with 'try'
func d() throws { _ = { [n = try t(1)] in n } }
func e() throws { _ = try { [n = t(1)] in n } }
func f() throws { let g: () -> Int = { [n = try t(1)] in n }; _ = g }
func g() { do { _ = { [n = try t(1)] in n } } catch {} }
func h() throws { _ = { { [n = try t(1)] in n } } }
func j() { _ = { [n = try? t(1)] in n } }  // ? thrown expression type 'any Error' cannot be converted to error type 'Never'
func k() { let q: () -> () -> Int = { { [n = try t(1)] in n } }; _ = q }  // ! cannot convert value of type '() throws -> () -> Swift.Int' to specified type '() -> () -> Swift.Int'
