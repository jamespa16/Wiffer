enum J { case a, b([J]), d; static func == (x: J, y: J) -> Bool { true } }
extension J: ExpressibleByNilLiteral { init(nilLiteral: ()) { self = .a } }
extension J: Equatable {}
func a(_ j: J) -> Bool { j == nil }
func b(_ j: J) -> Bool { j != nil }
func c(_ j: J?) -> Bool { j == nil }
extension J: ExpressibleByArrayLiteral { init(arrayLiteral e: J...) { self = .b(e) } }
func d(_ j: J) -> Bool { j == [] }
func e(_ j: J) -> Bool { j == .a && .d == j }
func f(_ j: J) -> Bool { [.a, nil] == j }
