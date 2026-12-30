class CS { func im() {}; static func sm() {}; var v = 1 }; protocol PS { func ip(); mutating func mu() }
func a1(_ m: (CS & PS).Type) { _ = m.ip }  // ! value of type 'instances.CS & instances.PS.Type' has no member 'ip'
func a2() { _ = PS.ip }
func a3() { _ = (CS & PS).ip }
func a4() { _ = (CS & PS).im }
func a5(_ m: any PS.Type) { _ = m.ip }  // ! value of type 'instances.PS.Type' has no member 'ip'
func a6(_ m: (any PS).Type) { _ = m.ip }
func a7() { _ = (any PS).self.ip }
func a8<T: PS>(_ m: T.Type) { _ = m.ip }
func a9(_ m: CS.Type) { _ = m.im }
func b1() { let m = PS.self; _ = m.ip }
func b2(_ x: any PS) { PS.ip(x)() }
func b3(_ x: any PS) { let m = (any PS).self; m.ip(x)() }
func b4() { _ = (any PS).ip }
func b5(_ m: any (CS & PS).Type) { _ = m.im }  // ! value of type 'instances.CS & instances.PS.Type' has no member 'im'
func b6(_ m: (CS & PS).Type) { _ = m.im }  // ! value of type 'instances.CS & instances.PS.Type' has no member 'im'
