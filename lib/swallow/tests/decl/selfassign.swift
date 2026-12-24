// `x = x` of one stored thing is an error where it is a statement of its own; others are not.
struct V { var a = 1; var b: Int { get { 1 } set { } }; var c = [1]; var n: N = N(); static var s = 1
 mutating func m() { a = a; self.a = self.a; b = b; self = self; c[0] = c[0]; c = c; n.x = n.x; n = n; self.a = a; Self.s = Self.s; V.s = V.s } }  // ! assigning a property to itself | assigning a property to itself | assigning a property to itself | assigning a property to itself | assigning a property to itself | assigning a variable to itself
struct N { var x = 1 }
class K { var a = 1; let q = N(); var n = N(); weak var w: K?; lazy var z = 1; init() { self.a = a }  // ! assigning a property to itself
 func m() { a = a; self.a = self.a; n.x = n.x; n = n; w = w; z = z; self.n.x = n.x } }  // ! assigning a property to itself | assigning a property to itself | assigning a property to itself | assigning a property to itself
func f(_ k: K, _ v: inout V) { k.a = k.a; k.n.x = k.n.x; v = v; v.a = v.a; v.n.x = v.n.x; var t = 1; t = t; (t) = t; t = (t); t = t as Int; (t, t) = (t, t); let c = { t = t }; c() }  // ! assigning a property to itself | assigning a property to itself | assigning a variable to itself | assigning a variable to itself | assigning a variable to itself | assigning a variable to itself
var g = 1
func h() { g = g; var o: Int? = 1; o = o; o! = o!; var p = (1, 2); p.0 = p.0; p = p; p.0 = p.1; var x: Any = 1; x = x; var i: Int? = 1; let j = 1; i = j; i = i }  // ! assigning a variable to itself | assigning a variable to itself | assigning a variable to itself | assigning a variable to itself | assigning a variable to itself
func w(_ k: K?) { k?.a = k!.a; k?.a = 1; let u = K(); u.w = u.w; u.w!.a = u.w!.a }  // ! assigning a property to itself
struct SbN { var x = 1 }
@propertyWrapper struct SbNope { var wrappedValue: Int }
class SbK { var a = 1 { didSet { a = a } }; var d = 1 { didSet { } }; var n = SbN(); func me() -> SbK { self }; let l: Int = 1  // ! assigning a property to itself
 func m() { let c = { [self] in a = a; self.a = self.a }; c(); let e = { [weak self] in self?.a = self!.a }; e(); d = d; me().a = me().a; super_() }; func super_() { } }  // ! assigning a property to itself
class SbL: SbK { func q() { super.a = super.a; super.a = a; a = super.a; self.d = d; (self).a = self.a; self.self.a = a } ; override init() { super.init(); a = a } }
func sbf(_ k: SbK) { var t = 1; let c = { t = t }; c(); let d = { t = t; _ = 1 }; d(); let e = { () -> Void in t = t }; e(); if true { t = t }; for _ in 0..<1 { t = t }; defer { t = t } }  // ! assigning a variable to itself | assigning a variable to itself | assigning a variable to itself
func sbg(_ k: SbK) { var t = 1; let c = { k.a = k.a; k.a += 1 }; c(); t = { t = t; return 1 }(); (k).a = k.a; k.self.a = k.a; k.a = (k.a); k.a = k.self.a; k.a = k.a.self }  // ! assigning a property to itself | assigning a property to itself
var sbv: Int { get { 1 } set { } }
func sbh() { sbv = sbv; var u: Int { get { 1 } set { } }; u = u; var w = 1 { didSet { } }; w = w; lazy var z = 1; z = z }  // ! assigning a variable to itself
func sbi(_ p: UnsafeMutablePointer<SbN>) { p.pointee = p.pointee; p.pointee.x = p.pointee.x; switch 1 { case 1: var y = 1; y = y; default: break } }  // ! assigning a variable to itself
