func b4(_ f: () -> Void) { f() }
func c1() { b4({ (x: ()) in }) }  // ! no way to call this with arguments of type ((()) -> ())
func c2() { b4({ (x) in }) }  // ! no way to call this with arguments of type ((_) -> ())
func c3() { b4({ _ in }) }  // ! no way to call this with arguments of type ((_) -> ())
func b5<T>(_ f: (T) -> Void, _ g: (T) -> Void) {}
func c4() { b5({ }, { }) }
func c5() { b5({ () in }, { x in _ = x }) }
func c6(_ f: () -> Void, _ g: (()) -> Void) { b5(f, g); b5(g, f); b5(f, f) }
