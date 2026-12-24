// Classes, overrides and initialisers, most of them wrong (declare.py's c-seeds and matrices).

// MARK: ce1
open class Ce1K1a<T> { required init!(i10: Bool) { fatalError() } }  // ! 'required' initializer must be accessible wherever class 'Ce1K1a' can be subclassed
open class Ce1K1b { required init(i10: Bool) { fatalError() } }  // ! 'required' initializer must be accessible wherever class 'Ce1K1b' can be subclassed
public class Ce1K1c { required init(i10: Bool) { fatalError() } }
open class Ce1K1d<T> { required init(i10: Bool) { fatalError() } }  // ! 'required' initializer must be accessible wherever class 'Ce1K1d' can be subclassed
class Ce1K2a { static var v2: () -> Int { fatalError() } }
extension Ce1K2a { final static var v3: () -> Int { fatalError() } }  // ! static declarations are already final
extension Ce1K2a { final static func v4() { } }
class Ce1K3a { final static var v3: () -> Int { fatalError() } }  // ! static declarations are already final
class Ce1K3b: Ce1K3a { }
extension Ce1K3b { final static var v5: () -> Int { fatalError() } }  // ! static declarations are already final
class Ce1K4a { func x() { } }
class Ce1K4b: Ce1K4a { final static var v5: () -> Int { fatalError() } }  // ! static declarations are already final

// MARK: ce2
private class Ce2A1 { required init(a: Int) { } }
private class Ce2A2 { private required init(a: Int) { } }  // ! 'required' initializer must be accessible wherever class 'Ce2A2' can be subclassed
private class Ce2A3 { fileprivate required init(a: Int) { } }
class Ce2A4 { fileprivate required init(a: Int) { } }  // ! 'required' initializer must be accessible wherever class 'Ce2A4' can be subclassed
public class Ce2A5 { required init(a: Int) { } }
open class Ce2A6 { public required init(a: Int) { } }
public class Ce2A7 { private required init(a: Int) { } }  // ! 'required' initializer must be accessible wherever class 'Ce2A7' can be subclassed

// MARK: ce3
class Ce3K1 { required init(i10: Int?) { } }
class Ce3K2: Ce3K1 { init(i30: Int?, i31: Ce3K1) { super.init(i10: i30) }; final let l4: Int = 1 }  // ! 'required' initializer 'init(i10:)' must be provided by a subclass
class Ce3K3<T> { static subscript(s1 x0: Int) -> Int { get { fatalError() } } }  // ? 'required' initializer 'init(i10:)' must be provided by subclass of 'Ce3K1'
class Ce3L1 { convenience init(a: Int) { self.init() } }
class Ce3L2 { convenience init() { fatalError() } }  // ! invalid redeclaration of synthesized 'init()'
class Ce3L3 { let x = 1; var y: Int?; convenience init(b: Int) { self.init() } }
class Ce3L4 { let x: Int; convenience init(b: Int) { self.init() } }  // ! class 'Ce3L4' has no initializers | no way to call this with arguments of type ()
class Ce3L5: Ce3L1 { convenience init(b: Int) { self.init() } }
class Ce3L6: Ce3L1 { convenience init(b: Int) { self.init(a: 1) } }
struct Ce3M1 { init(a: Int) { self.init() } }  // ! no way to call this with arguments of type ()
class Ce3M2 { class var s4: Int { 1 }; class var s5: Int { get { 1 } set { } } }
class Ce3M3: Ce3M2 { override class var s5: Int { didSet { } } }
class Ce3M4: Ce3M2 { override static var s5: Int { didSet { } } }
class Ce3M5<T>: Ce3M2 { override class var s5: Int { willSet { } } }
class Ce3M6: Ce3M2 { class var s6: Int = 1 }  // ! class stored properties not supported in classes; did you mean 'static'?
class Ce3M7: Ce3M2 { class var s6: Int = 1 { didSet { } } }  // ! class stored properties not supported in classes; did you mean 'static'?

// MARK: ce4
class Ce4K1<T> { static subscript(s1 x0: Int) -> Int { get { fatalError() } } }
class Ce4K2 { static subscript(s2 x0: Int) -> Int { get { fatalError() } set { } } }
class Ce4K3: Ce4K2 { class subscript(s3 x0: Int) -> Int { get { fatalError() } set { } } }
class Ce4K4 { class subscript(s2 x0: Int) -> Int { get { fatalError() } set { } } }
class Ce4K5: Ce4K4 { override class subscript(s2 x0: Int) -> Int { get { fatalError() } set { } } }
class Ce4K6 { subscript(s2 x0: Int, s2 x1: Int) -> Int { get { fatalError() } set { } } }
class Ce4K7<T> { subscript(s2 x0: Int, s2 x1: T) -> Int { get { fatalError() } set { } } }

// MARK: cls_wrong
func cls_wrong_make<X>() -> X { fatalError() }
final class Cls_wrongK3_0a { var s1: String? = cls_wrong_make() }
public class Cls_wrongK3_0b: Cls_wrongK3_0a { private init() { fatalError() }; fileprivate var a3: () -> Bool { get throws { fatalError() } }; private func f4(_ x0: Int) -> Int? { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type | inheritance from a final class 'subclasses.Cls_wrongK3_0a' | overriding declaration requires an 'override' keyword
public class Cls_wrongK3_1a { static var a1: String? { get { fatalError() } } }
final class Cls_wrongK3_1b: Cls_wrongK3_1a { override static var a1: String { fatalError() }; public var o2: Int = cls_wrong_make() { didSet { } }; static func f3(_ x0: Bool) -> Cls_wrongK3_1a { fatalError() } }  // ! 'a1' overrides a 'static' declaration
class Cls_wrongK3_4a<T> { final let l1: T = cls_wrong_make() }
open class Cls_wrongK3_4b: Cls_wrongK3_4a<String> { override var l1: String { get throws { fatalError() } }; private class func f2(_ x0: (Bool, Int)) -> Self? { fatalError() } }  // ! 'l1' overrides a 'final' declaration | class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK3_4a<Swift.String>' of open class must be open
final class Cls_wrongK3_7a<T> { func f1(_ x0: (Int, Int), _ x1: @escaping (String) -> Int) throws -> Self { fatalError() } }
class Cls_wrongK3_7b: Cls_wrongK3_7a<String> { func f2() -> () -> Int { fatalError() } }  // ! inheritance from a final class 'subclasses.Cls_wrongK3_7a<Swift.String>'
class Cls_wrongK3_7c: Cls_wrongK3_7a<String> { override func f1(_ x0: (Int, Int), _ x1: @escaping (String) -> Int) throws -> Self { fatalError() }; func f3(_ x0: @escaping (Bool) throws -> Bool, _ x1: [Cls_wrongK3_7b]) throws -> Bool { fatalError() }; var s4: Int = cls_wrong_make() }  // ! 'f1(_:_:)' overrides a 'static' declaration | inheritance from a final class 'subclasses.Cls_wrongK3_7a<Swift.String>'
class Cls_wrongK3_7d<T>: Cls_wrongK3_7b { override func f1(_ x0: (Int, Int), _ x1: @escaping (String) -> Int) throws -> Self { fatalError() }; override func f2() -> () -> Int { fatalError() }; static func f5(_ x0: Int) -> (Int, Int) { fatalError() } }  // ! 'f1(_:_:)' overrides a 'static' declaration
class Cls_wrongK3_11a { var s1: Int = cls_wrong_make() }
open class Cls_wrongK3_11b: Cls_wrongK3_11a { final var v2: String? { fatalError() }; private let l3: String? = cls_wrong_make(); let l4: Cls_wrongK3_11a? = cls_wrong_make() }  // ! class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK3_11a' of open class must be open
final class Cls_wrongK3_12a { func f1() -> [Int] { fatalError() } }
class Cls_wrongK3_12b: Cls_wrongK3_12a { override func f1() -> [Int] { fatalError() }; lazy var l2: () -> String = cls_wrong_make(); final static var s3: Cls_wrongK3_12a? { get { fatalError() } set { } } }  // ! 'f1()' overrides a 'static' declaration | inheritance from a final class 'subclasses.Cls_wrongK3_12a' | static declarations are already final
public class Cls_wrongK3_12c: Cls_wrongK3_12a { lazy public var l4: [Int] = cls_wrong_make(); final var a5: [Bool] { get { fatalError() } }; private var o6: Bool = cls_wrong_make() { didSet { } } }  // ! class cannot be declared public because its superclass uses an internal type | inheritance from a final class 'subclasses.Cls_wrongK3_12a'
class Cls_wrongK3_14a { var v1: String { fatalError() } }
public class Cls_wrongK3_14b<T>: Cls_wrongK3_14a { let l2: T = cls_wrong_make() }  // ! class cannot be declared public because its superclass uses an internal type
public class Cls_wrongK3_14c: Cls_wrongK3_14a { fileprivate var s3: (Int) throws -> Int = cls_wrong_make(); private func f4(_ x0: String?) throws -> (Bool) -> Int { fatalError() }; let l5: (Bool) throws -> Bool = cls_wrong_make() }  // ! class cannot be declared public because its superclass uses an internal type
class Cls_wrongK3_14d: Cls_wrongK3_14b<String> { override var l2: String { get { fatalError() } set { } }; fileprivate var a6: Cls_wrongK3_14b<Int>? { get { fatalError() } }; var s7: Cls_wrongK3_14b<Int> = cls_wrong_make(); fileprivate var s8: Bool = cls_wrong_make() }  // ! cannot override immutable 'let' property 'l2' with the getter of a 'var'
class Cls_wrongK3_15a<T> { final var s1: Int? = cls_wrong_make() }
final class Cls_wrongK3_15b<T>: Cls_wrongK3_15a<T> { override final var s1: Int? { didSet { } } }  // ! 's1' overrides a 'final' declaration
extension Cls_wrongK3_15b { final func f2(_ x0: Cls_wrongK3_15a<Int>) -> Int? { fatalError() } }
class Cls_wrongK3_20a { var s1: String { get { fatalError() } set { } } }
class Cls_wrongK3_20b: Cls_wrongK3_20a { public var v2: String? { fatalError() }; class var v3: (Int) throws -> Int { fatalError() } }
class Cls_wrongK3_20c: Cls_wrongK3_20a { override var s1: String { didSet { } }; final static var s4: [Int] { get { fatalError() } set { } } }  // ! static declarations are already final
class Cls_wrongK3_21a<T> { public var s1: Int = cls_wrong_make(); fileprivate func f2(_ x0: String?, _ x1: String) throws -> Self { fatalError() } }
final class Cls_wrongK3_21b: Cls_wrongK3_21a<String> { override public var s1: Int = cls_wrong_make(); override fileprivate func f2(_ x0: String?, _ x1: String) throws -> Self { fatalError() }; public var a3: [Int] { get { fatalError() } } }  // ! cannot override with a stored property 's1'
class Cls_wrongK3_22a {  }
extension Cls_wrongK3_22a { convenience init() { fatalError() } }  // ! invalid redeclaration of synthesized 'init()'
public class Cls_wrongK3_22b: Cls_wrongK3_22a { override init() { super.init() }; final class var s3: (Int) throws -> Int { get { fatalError() } set { } }; let l4: String = cls_wrong_make() }  // ! class cannot be declared public because its superclass uses an internal type
extension Cls_wrongK3_22b { func f2(_ x0: Bool?) throws -> [Cls_wrongK3_22a] { fatalError() } }
open class Cls_wrongK3_27a { public func f1(_ x0: @escaping () -> Int) throws -> Int { fatalError() }; subscript(s2 x0: (Bool) throws -> Bool, s2 x1: Int) -> [Int] { get { fatalError() } set { } } }
public class Cls_wrongK3_27b<T>: Cls_wrongK3_27a { required init() { fatalError() }; subscript(s4 x0: Int) -> [Int] { get { fatalError() } } }  // ! overriding declaration requires an 'override' keyword
class Cls_wrongK3_27c<T>: Cls_wrongK3_27a { override public func f1(_ x0: @escaping () -> Int) throws -> Int { fatalError() } }
extension Cls_wrongK3_27c { final func f5() -> Int { fatalError() } }
class Cls_wrongK3_29a { final var s1: (Bool, Int) = cls_wrong_make() }
class Cls_wrongK3_29b: Cls_wrongK3_29a { override var s1: (Bool, Int) { get { fatalError() } set { } }; fileprivate func f2(_ x0: Int) -> String { fatalError() }; static func f3(_ x0: Cls_wrongK3_29a) -> Cls_wrongK3_29a? { fatalError() } }  // ! 's1' overrides a 'final' declaration
final class Cls_wrongK3_29c { var a4: Bool? { get { fatalError() } } }
public class Cls_wrongK3_30a<T> { func f1(_ x0: (T, Int)) throws -> Int? { fatalError() }; private var s2: Bool = cls_wrong_make(); var a3: String { get { fatalError() } } }
class Cls_wrongK3_30b<T>: Cls_wrongK3_30a<String> { override func f1(_ x0: (String, Int)) throws -> Int? { fatalError() }; override var s2: Bool { get { fatalError() } }; fileprivate subscript(s5 x0: Int) -> String? { get { fatalError() } } }  // ! 's2' does not override any member of its superclass
extension Cls_wrongK3_30b { var s4: (Int, Int) = cls_wrong_make() }  // ! extensions must not contain stored properties
class Cls_wrongK3_31a { private class func f1() throws -> Int? { fatalError() }; lazy public var l2: Int? = cls_wrong_make() }
class Cls_wrongK3_31b: Cls_wrongK3_31a { override class func f1() -> Int? { fatalError() }; var a3: Int { get { fatalError() } }; lazy var l4: (Bool) -> Int = cls_wrong_make() }  // ! 'f1()' does not override any member of its superclass
open class Cls_wrongK3_35a { public var s1: Int { get { fatalError() } set { } }; lazy var l2: Bool? = cls_wrong_make(); final let l3: (String) -> Int = cls_wrong_make() }
class Cls_wrongK3_35b<T>: Cls_wrongK3_35a { override var l2: Bool? { get { fatalError() } set { } }; override var l3: (String) -> Int { didSet { } }; var o4: Int? = cls_wrong_make() { willSet { } }; final let l5: [Bool] = cls_wrong_make(); let l6: Int = cls_wrong_make() }  // ! 'l3' overrides a 'final' declaration
class Cls_wrongK3_40a { lazy var l1: (Bool) throws -> Bool = cls_wrong_make() }
class Cls_wrongK3_40b: Cls_wrongK3_40a { let l2: () -> Int = cls_wrong_make() }
class Cls_wrongK3_40c: Cls_wrongK3_40b {  }
extension Cls_wrongK3_40c { var s3: (Cls_wrongK3_40a, Int) = cls_wrong_make() }  // ! extensions must not contain stored properties
class Cls_wrongK3_41a<T> { required init(i10: T) { self.init() }; func f2() throws -> Int { fatalError() }; class func f3(_ x0: @escaping (T) throws -> T) -> Int { fatalError() } }  // ! designated initializer for 'Cls_wrongK3_41a' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
final class Cls_wrongK3_41b<T>: Cls_wrongK3_41a<T> { required init(i10: [Int]) { super.init(i10: cls_wrong_make()) }; var s4: Cls_wrongK3_41a<Int> = cls_wrong_make(); func f5(_ x0: @escaping (Int) -> Int, _ x1: Int?) throws -> Int? { fatalError() } }  // ! 'required' initializer 'init(i10:)' must be provided by a subclass
class Cls_wrongK3_41c: Cls_wrongK3_41a<Int> { required init(i10: Int) { super.init(i10: cls_wrong_make()) }; override func f2() throws -> Int { fatalError() }; let l6: Int = cls_wrong_make() }  // ? 'required' initializer 'init(i10:)' must be provided by subclass of 'Cls_wrongK3_41a<T>'
class Cls_wrongK3_41d: Cls_wrongK3_41a<String> { override func f2() -> Int { fatalError() }; var s7: (String) -> Int = cls_wrong_make() }
final class Cls_wrongK3_46a { init(i10: Int) { self.init() } }  // ! designated initializer for 'Cls_wrongK3_46a' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
class Cls_wrongK3_46b { var s2: Int = cls_wrong_make() }
open class Cls_wrongK3_47a { var s1: (String) -> Int = cls_wrong_make() }
class Cls_wrongK3_47b: Cls_wrongK3_47a { func f2() -> Int { fatalError() } }
extension Cls_wrongK3_47b { override var s1: (String) -> Int { get { fatalError() } set { } } }  // ! 's1' declared in an extension cannot override a member of the superclass
open class Cls_wrongK3_49a<T> { fileprivate var s1: (Int, Int) = cls_wrong_make() }
open class Cls_wrongK3_49b: Cls_wrongK3_49a<Int> { var v2: Int { fatalError() }; func f3() -> String { fatalError() } }
class Cls_wrongK3_49c: Cls_wrongK3_49b { override fileprivate var s1: (Int, Int) { didSet { } }; override var v2: Int { fatalError() }; override private func f3() -> String { fatalError() }; lazy var l4: Int? = cls_wrong_make() }  // ! overriding 'f3()' must be as accessible as the declaration it overrides
class Cls_wrongK3_49d: Cls_wrongK3_49b { override var v2: Int { fatalError() }; override func f3() throws -> String { fatalError() }; lazy final var l5: (Int) throws -> Int = cls_wrong_make() }  // ! cannot override non-throwing 'f3()' with a throwing one
class Cls_wrongK3_54a { final var s1: (String) throws -> String = cls_wrong_make() }
final class Cls_wrongK3_54b: Cls_wrongK3_54a { override public var s1: (String) throws -> String { get { fatalError() } }; fileprivate var s2: String = cls_wrong_make(); lazy public var l3: Int = cls_wrong_make() }  // ! 's1' overrides a 'final' declaration
public class Cls_wrongK3_54c: Cls_wrongK3_54b { override fileprivate var s2: String { didSet { } }; override public var l3: Int { didSet { } }; static var a4: [Bool] { get throws { fatalError() } } }  // ! 'l3' overrides a 'static' declaration | 's2' overrides a 'static' declaration | class cannot be declared public because its superclass uses an internal type | inheritance from a final class 'subclasses.Cls_wrongK3_54b'
class Cls_wrongK3_54d: Cls_wrongK3_54b { override public var l3: Int { get { fatalError() } set { } }; convenience init(i50: (String, Int)) { fatalError() }; lazy final var l6: String = cls_wrong_make() }  // ! 'l3' overrides a 'static' declaration | inheritance from a final class 'subclasses.Cls_wrongK3_54b'
open class Cls_wrongK3_55a<T> { final var s1: (T) -> Int { get { fatalError() } set { } } }
public class Cls_wrongK3_55b: Cls_wrongK3_55a<String> { override var s1: (Cls_wrongK3_55a<Int>) -> Int = cls_wrong_make(); private class var a2: String { get { fatalError() } } }  // ! 's1' overrides a 'final' declaration
class Cls_wrongK3_55c: Cls_wrongK3_55b { static var s3: [String] { get { fatalError() } set { } }; final var a4: (Cls_wrongK3_55a<Int>, Int) { get { fatalError() } }; let l5: Int = cls_wrong_make() }
public class Cls_wrongK3_60a<T> { let l1: Int = cls_wrong_make(); var s3: () -> String { get { fatalError() } set { } } }
extension Cls_wrongK3_60a { class func f2(_ x0: T?, _ x1: T?) -> String { fatalError() } }
class Cls_wrongK3_60b: Cls_wrongK3_60a<String> { override var s3: () -> String { fatalError() }; init(i40: String, i41: Int?) throws { super.init() }; init() { fatalError() } }  // ! cannot override mutable property with read-only property 's3' | overriding declaration requires an 'override' keyword
class Cls_wrongK3_64a { public func f1(_ x0: @escaping () -> String, _ x1: @escaping (Int) throws -> Int) -> () -> String { fatalError() }; private var v2: Int { fatalError() }; var s3: Int = cls_wrong_make() }
open class Cls_wrongK3_64b<T>: Cls_wrongK3_64a { override private var v2: Int { get { fatalError() } }; private var s4: Bool { get { fatalError() } set { } } }  // ! 'v2' does not override any member of its superclass | class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK3_64a' of open class must be open
class Cls_wrongK3_68a { var s1: [Bool] = cls_wrong_make(); func f2(_ x0: Int?, _ x1: Int) -> String? { fatalError() } }
open class Cls_wrongK3_68b: Cls_wrongK3_68a { var v3: (Bool) throws -> Bool { fatalError() } }  // ! class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK3_68a' of open class must be open
extension Cls_wrongK3_68b { override func f2(_ x0: Int?, _ x1: Int) -> String? { fatalError() } }  // ! 'f2(_:_:)' declared in an extension cannot override a member of the superclass
class Cls_wrongK3_71a { public let l1: Bool = cls_wrong_make() }
open class Cls_wrongK3_71b<T>: Cls_wrongK3_71a { override public var l1: Bool { didSet { } }; public var s2: (Int, Int) = cls_wrong_make(); lazy var l3: (T, Int) = cls_wrong_make() }  // ! cannot observe read-only property 'l1'; it can't change | class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK3_71a' of open class must be open
class Cls_wrongK3_73a { lazy var l2: String = cls_wrong_make(); class func f3(_ x0: Int?) -> String { fatalError() } }
extension Cls_wrongK3_73a { class var a1: String? { get throws { fatalError() } } }
class Cls_wrongK3_73b<T>: Cls_wrongK3_73a { override class var a1: String? { didSet { } }; var s4: [String] = cls_wrong_make() }  // ! 'a1' cannot override a declaration from an extension | 'a1' does not override any member of its superclass
extension Cls_wrongK3_73b { override class func f3(_ x0: Int?) throws -> String { fatalError() } }  // ! 'f3(_:)' declared in an extension cannot override a member of the superclass
class Cls_wrongK3_82a { lazy var l1: Int = cls_wrong_make(); var s2: [Bool] = cls_wrong_make(); class var a3: String { get { fatalError() } } }
public class Cls_wrongK3_82b: Cls_wrongK3_82a { override var l1: Int { get { fatalError() } set { } }; override class var a3: (Bool) throws -> Bool { fatalError() }; var v4: Bool { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type | property 'a3' with type '(Swift.Bool) throws -> Swift.Bool' cannot override a property with type 'Swift.String'
final class Cls_wrongK3_82c: Cls_wrongK3_82a { override var l1: Int { get throws { fatalError() } }; fileprivate var s5: Cls_wrongK3_82a { get { fatalError() } set { } } }  // ! cannot override mutable property with read-only property 'l1'
class Cls_wrongK3_83a { convenience init!(i10: Bool) throws { fatalError() }; lazy var l2: String = cls_wrong_make() }
extension Cls_wrongK3_83a { final let l3: [Int] = cls_wrong_make() }  // ! extensions must not contain stored properties
class Cls_wrongK3_83b<T>: Cls_wrongK3_83a { override fileprivate var l2: String = cls_wrong_make(); private class var a4: (T) throws -> T { get { fatalError() } }; var s5: [Int] = cls_wrong_make() }  // ! cannot override with a stored property 'l2' | overriding 'l2' must be as accessible as the declaration it overrides
class Cls_wrongK3_87a { var a2: Int { get { fatalError() } } }
extension Cls_wrongK3_87a { convenience init!(i10: @escaping () -> Bool, i11: String) { self.init() } }
class Cls_wrongK3_87b: Cls_wrongK3_87a { override private var a2: Int { didSet { } }; required init(i30: Bool) throws { super.init(i10: cls_wrong_make(), i11: cls_wrong_make()) } }  // ! cannot observe read-only property 'a2'; it can't change | must call a designated initializer of the superclass 'subclasses.Cls_wrongK3_87a' | overriding 'a2' must be as accessible as the declaration it overrides
class Cls_wrongK3_96a { var s1: String = cls_wrong_make(); var s2: Int = cls_wrong_make() }
class Cls_wrongK3_96b: Cls_wrongK3_96a { func f3(_ x0: Bool?, _ x1: (String, Int)) throws -> Int { fatalError() }; public static var a4: (String) throws -> String { get { fatalError() } }; public func f5() -> Int { fatalError() } }
extension Cls_wrongK3_96b { override var s1: String { didSet { } } }  // ! 's1' declared in an extension cannot override a member of the superclass | extensions must not contain stored properties
open class Cls_wrongK3_97a { final subscript(s1 x0: Int) -> () -> Int { get { fatalError() } }; let l3: Int = cls_wrong_make() }
extension Cls_wrongK3_97a { func f2() -> Self? { fatalError() } }
class Cls_wrongK3_97b: Cls_wrongK3_97a { final subscript(s1 x0: Int) -> () -> Int { get { fatalError() } }; override var l3: Int { fatalError() }; public subscript(s4 x0: Int) -> String { get { fatalError() } }; class func f5(_ x0: Int) -> Int? { fatalError() } }  // ! 'subscript(s1:)' overrides a 'final' declaration | cannot override immutable 'let' property 'l3' with the getter of a 'var'
open class Cls_wrongK3_106a<T> { final class var v1: Int { fatalError() } }
open class Cls_wrongK3_106b<T>: Cls_wrongK3_106a<T> { override final class var v1: Int { get { fatalError() } set { } }; fileprivate func f2() -> Cls_wrongK3_106a<Int>? { fatalError() } }  // ! 'v1' overrides a 'final' declaration
class Cls_wrongK3_114a<T> { public static var a1: T { get { fatalError() } } }
class Cls_wrongK3_114b: Cls_wrongK3_114a<Int> { override public static var a1: Int { fatalError() }; private var s2: Bool? = cls_wrong_make() }  // ! 'a1' overrides a 'static' declaration
class Cls_wrongK3_114c: Cls_wrongK3_114b { override public static var a1: Int { fatalError() }; lazy var l3: Int? = cls_wrong_make(); lazy fileprivate var l4: (Int) throws -> Int = cls_wrong_make() }  // ! 'a1' overrides a 'static' declaration
class Cls_wrongK4_1a { var s1: String = cls_wrong_make() }
class Cls_wrongK4_1b: Cls_wrongK4_1a { override public var s1: String { get { fatalError() } set { } }; lazy private var l2: Int? = cls_wrong_make(); init(i30: Bool) throws { fatalError() }; var s4: Bool = cls_wrong_make() }
class Cls_wrongK4_1c { public func f6(_ x0: @escaping (String) -> Int) -> (Bool) throws -> Bool { fatalError() }; static subscript(s7 x0: [String]) -> Bool { get { fatalError() } } }
extension Cls_wrongK4_1c { init?() { self.init() } }  // ! ambiguous use of 'init()' | designated initializer cannot be declared in an extension of 'Cls_wrongK4_1c'; did you mean this to be a convenience initializer? | invalid redeclaration of synthesized 'init()'
class Cls_wrongK4_3a { var o1: [Bool] = cls_wrong_make() { didSet { } }; static subscript(s2 x0: String) -> Bool { get { fatalError() } } }
public class Cls_wrongK4_3b: Cls_wrongK4_3a { override var o1: [Bool] { get { fatalError() } set { } }; override static subscript(s2 x0: String?) -> Bool { get { fatalError() } }; lazy var l3: Int? = cls_wrong_make() }  // ! 'subscript(s2:)' overrides a 'static' declaration | class cannot be declared public because its superclass uses an internal type
class Cls_wrongK4_5a { convenience init(i10: Int?) { fatalError() } }
class Cls_wrongK4_5b: Cls_wrongK4_5a { override init(i10: Int?) { super.init(i10: cls_wrong_make()) }; func f3(_ x0: Bool, _ x1: @escaping (String) throws -> String) throws -> (Bool) -> Int { fatalError() } }  // ! initializer does not override a designated initializer from its superclass | must call a designated initializer of the superclass 'subclasses.Cls_wrongK4_5a'
extension Cls_wrongK4_5b { var o2: Bool = cls_wrong_make() { didSet { } } }  // ! extensions must not contain stored properties
class Cls_wrongK4_14a { fileprivate var s1: Bool = cls_wrong_make() }
class Cls_wrongK4_14b: Cls_wrongK4_14a { private func f2(_ x0: Cls_wrongK4_14a, _ x1: (String, Int)) -> (Int) throws -> Int { fatalError() } }
class Cls_wrongK4_14c<T>: Cls_wrongK4_14b { init(i30: T?) { fatalError() } }
public class Cls_wrongK4_14d: Cls_wrongK4_14b { override private func f2(_ x0: Cls_wrongK4_14a, _ x1: (String, Int)) -> (Int) throws -> Int { fatalError() }; final var o4: Cls_wrongK4_14a = cls_wrong_make() { didSet { } }; public var s5: (Bool) -> Int { get { fatalError() } set { } }; fileprivate subscript(s6 x0: String?, s6 x1: (Bool) throws -> Bool) -> Cls_wrongK4_14a { get { fatalError() } } }  // ! 'f2(_:_:)' does not override any member of its superclass | class cannot be declared public because its superclass uses an internal type
class Cls_wrongK4_16a<T> {  }
extension Cls_wrongK4_16a { lazy var l1: (Int, Int) = cls_wrong_make() }  // ! extensions must not contain stored properties
final class Cls_wrongK4_16b: Cls_wrongK4_16a<Int> { override var l1: (Int, Int) { didSet { } }; public static var a2: (String) -> Int { get { fatalError() } } }  // ! 'l1' cannot override a declaration from an extension | 'l1' does not override any member of its superclass
public class Cls_wrongK4_25a { lazy var l1: Int = cls_wrong_make() }
class Cls_wrongK4_25b: Cls_wrongK4_25a { init() throws { super.init() }; final class var v3: Bool { fatalError() }; var s4: Cls_wrongK4_25a = cls_wrong_make() }  // ! cannot override non-throwing 'init()' with a throwing one | overriding declaration requires an 'override' keyword
class Cls_wrongK4_28a<T> { var s1: Int = cls_wrong_make(); static func f2() throws -> Int? { fatalError() } }
final class Cls_wrongK4_28b: Cls_wrongK4_28a<String> { override static func f2() throws -> Int? { fatalError() }; private static var a3: [Int] { get { fatalError() } } }  // ! 'f2()' overrides a 'static' declaration
class Cls_wrongK4_31a<T> { fileprivate static var s1: T? { get { fatalError() } set { } }; static var v2: [Int] { fatalError() } }
class Cls_wrongK4_31b<T>: Cls_wrongK4_31a<T> { override fileprivate static var s1: T? { get { fatalError() } set { } }; public var s3: (T) -> Int = cls_wrong_make() }  // ! 's1' overrides a 'static' declaration
extension Cls_wrongK4_31b { override static var v2: [Int] { get { fatalError() } set { } } }  // ! 'v2' declared in an extension cannot override a member of the superclass
class Cls_wrongK4_35a { public class var v1: (Bool) throws -> Bool { fatalError() } }
class Cls_wrongK4_35b: Cls_wrongK4_35a { override public class var v1: (Bool) throws -> Bool? { didSet { } }; init(i20: @escaping () -> String) { super.init() }; static func f3(_ x0: Cls_wrongK4_35a?) throws -> Self? { fatalError() }; convenience init!() { self.init(i20: cls_wrong_make()) } }  // ! cannot observe read-only property 'v1'; it can't change | failable initializer 'init()' cannot override a non-failable initializer | overriding declaration requires an 'override' keyword
class Cls_wrongK4_39a { let l1: (Int) throws -> Int = cls_wrong_make(); func f2(_ x0: String) -> (Int) -> Int { fatalError() } }
public class Cls_wrongK4_39b: Cls_wrongK4_39a { override func f2(_ x0: String) throws -> (Int) -> Int { fatalError() }; class func f3() -> Bool? { fatalError() }; let l4: () -> Bool = cls_wrong_make() }  // ! cannot override non-throwing 'f2(_:)' with a throwing one | class cannot be declared public because its superclass uses an internal type
open class Cls_wrongK4_45a { private subscript(s1 x0: Int) -> (Bool, Int) { get { fatalError() } } }
class Cls_wrongK4_45b: Cls_wrongK4_45a { final static func f2(_ x0: Bool?) -> Self { fatalError() }; var o3: String = cls_wrong_make() { willSet { } }; var o4: Bool = cls_wrong_make() { willSet { } } }  // ! static declarations are already final
extension Cls_wrongK4_45b { override private subscript(s1 x0: Int) -> (Bool, Int) { get { fatalError() } } }  // ! 'subscript(s1:)' does not override any member of its superclass
class Cls_wrongK4_45c<T>: Cls_wrongK4_45a { override private subscript(s1 x0: Int) -> (Bool, Int) { get { fatalError() } }; lazy var l5: T = cls_wrong_make() }  // ! 'subscript(s1:)' does not override any member of its superclass
public class Cls_wrongK4_54a { func f1(_ x0: Bool?, _ x1: @escaping (Int) -> Int) -> Int { fatalError() } }
public class Cls_wrongK4_54b: Cls_wrongK4_54a { subscript(s2 x0: [Bool]) -> Bool { get { fatalError() } }; lazy fileprivate var l3: Int? = cls_wrong_make() }
extension Cls_wrongK4_54b { override func f1(_ x0: Bool?, _ x1: @escaping (Int) -> Int) -> Int { fatalError() }; init(i40: Int) throws { fatalError() } }  // ! 'f1(_:_:)' declared in an extension cannot override a member of the superclass | designated initializer cannot be declared in an extension of 'Cls_wrongK4_54b'; did you mean this to be a convenience initializer?
public class Cls_wrongK4_59a { fileprivate var s2: Int { get { fatalError() } set { } }; var s3: Bool = cls_wrong_make() }
extension Cls_wrongK4_59a { class func f1(_ x0: @escaping (Int) throws -> Int, _ x1: Int) throws -> (Int) throws -> Int { fatalError() } }
class Cls_wrongK4_59b: Cls_wrongK4_59a { override class func f1(_ x0: @escaping (Int) throws -> Int, _ x1: Int) throws -> (Int) throws -> Int { fatalError() }; convenience init?(i40: Int, i41: @escaping (Bool) -> Int) { fatalError() }; var o5: [String] = cls_wrong_make() { willSet { } } }  // ! 'f1(_:_:)' cannot override a declaration from an extension | 'f1(_:_:)' does not override any member of its superclass
extension Cls_wrongK4_59b { override fileprivate var s2: Int { fatalError() } }  // ! 's2' declared in an extension cannot override a member of the superclass
class Cls_wrongK4_61a { public static func f1(_ x0: @escaping (Int) throws -> Int) -> String? { fatalError() }; var o2: (Int, Int) = cls_wrong_make() { willSet { } } }
class Cls_wrongK4_61b: Cls_wrongK4_61a { override public static func f1(_ x0: @escaping (Int) throws -> Int) -> String? { fatalError() }; override var o2: (Int, Int) { get { fatalError() } set { } } }  // ! 'f1(_:)' overrides a 'static' declaration
extension Cls_wrongK4_61b { convenience init(i30: @escaping (Int) -> Int) { fatalError() } }
class Cls_wrongK4_61c: Cls_wrongK4_61a { override var o2: (Int, Int) { get { fatalError() } set { } }; static func f4(_ x0: String) -> Bool { fatalError() }; public func f5(_ x0: @escaping (String) -> Int, _ x1: String) -> () -> Cls_wrongK4_61a { fatalError() } }
class Cls_wrongK4_68a { init(i10: [Int], i11: @escaping () -> Bool) { fatalError() } }
public class Cls_wrongK4_68b: Cls_wrongK4_68a { public func f2(_ x0: (String, Int), _ x1: Cls_wrongK4_68a?) -> Self? { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type | method cannot be declared public because its parameter uses an internal type
public class Cls_wrongK4_68c<T>: Cls_wrongK4_68b { override init(i10: [Int], i11: @escaping () -> Bool) { super.init(i10: cls_wrong_make(), i11: cls_wrong_make()) }; override public func f2(_ x0: (String, Int), _ x1: Cls_wrongK4_68a?) -> Self? { fatalError() }; subscript(s3 x0: String, s3 x1: T) -> T? { get { fatalError() } }; var s4: (Cls_wrongK4_68a) throws -> Cls_wrongK4_68a = cls_wrong_make(); var o5: T = cls_wrong_make() { didSet { } } }  // ! method cannot be declared public because its parameter uses an internal type
open class Cls_wrongK4_69a { convenience init(i10: Int) { fatalError() } }
open class Cls_wrongK4_69b: Cls_wrongK4_69a { override init(i10: Int) { super.init() }; convenience init() { self.init(i10: cls_wrong_make()) } }  // ! initializer does not override a designated initializer from its superclass | overriding declaration requires an 'override' keyword
open class Cls_wrongK4_75a { class subscript(s1 x0: [Int]) -> Int { get { fatalError() } }; var s2: Bool? = cls_wrong_make() }
open class Cls_wrongK4_75b { fileprivate var s3: Bool = cls_wrong_make(); fileprivate var s4: Bool? = cls_wrong_make() }
class Cls_wrongK4_75c: Cls_wrongK4_75b { convenience init(i50: Int, i51: @escaping (Cls_wrongK4_75a) -> Int) throws { super.init() } }  // ! convenience initializer for 'Cls_wrongK4_75c' must delegate (with 'self.init') rather than chaining to a superclass initializer (with 'super.init')
class Cls_wrongK4_84a<T> { public subscript(s1 x0: Int) -> (Bool) throws -> Bool { get { fatalError() } } }
open class Cls_wrongK4_84b<T>: Cls_wrongK4_84a<String> { override public fileprivate subscript(s1 x0: Int) -> (Bool) throws -> Bool { get { fatalError() } }; var s2: Cls_wrongK4_84a<Int> { get { fatalError() } set { } } }  // ! class cannot be declared open because its superclass uses an internal type | duplicate modifier | overriding 'subscript(s1:)' must be as accessible as the declaration it overrides | superclass 'subclasses.Cls_wrongK4_84a<Swift.String>' of open class must be open
public class Cls_wrongK4_93a { var s1: Int? = cls_wrong_make(); static var s2: Int { get { fatalError() } set { } } }
final class Cls_wrongK4_93b: Cls_wrongK4_93a { override var s1: Int? { get { fatalError() } }; fileprivate let l3: (Int) -> Int = cls_wrong_make(); class func f4() throws -> String { fatalError() } }  // ! cannot override mutable property with read-only property 's1'
extension Cls_wrongK4_93b { override static var s2: Int { didSet { } } }  // ! 's2' declared in an extension cannot override a member of the superclass
final class Cls_wrongK4_93c { let l5: String = cls_wrong_make(); var s6: () -> Int { get { fatalError() } set { } } }
final class Cls_wrongK4_112a { init(i10: Int?, i11: Int) { fatalError() }; func f2(_ x0: String, _ x1: Int?) -> [Int] { fatalError() }; subscript(s3 x0: [Bool], s3 x1: [String]) -> Int { get { fatalError() } } }
final class Cls_wrongK4_112b<T>: Cls_wrongK4_112a { override init(i10: Int?, i11: Int) { super.init(i10: cls_wrong_make(), i11: cls_wrong_make()) }; override subscript(s3 x0: [Bool], s3 x1: [String]) -> Int { get { fatalError() } }; lazy public var l4: (Int, Int) = cls_wrong_make(); subscript(s5 x0: (Bool, Int), s5 x1: Cls_wrongK4_112a) -> T { get { fatalError() } } }  // ! 'subscript(s3:s3:)' overrides a 'static' declaration | inheritance from a final class 'subclasses.Cls_wrongK4_112a'
class Cls_wrongK4_117a { init(i10: @escaping (Int) -> Int) throws { self.init() } }  // ! designated initializer for 'Cls_wrongK4_117a' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
class Cls_wrongK4_117b<T>: Cls_wrongK4_117a { convenience init(i20: [T]) { super.init() } }  // ! no way to call this with arguments of type ()
public class Cls_wrongK5_18a { static subscript(s1 x0: Int) -> Bool { get { fatalError() } }; subscript(s2 x0: () -> Int) -> String { get { fatalError() } } }
public class Cls_wrongK5_18b: Cls_wrongK5_18a { override public static subscript(s1 x0: Int) -> Bool { get { fatalError() } }; subscript(s2 x0: () -> Int) -> Int { get { fatalError() } set { } }; final func f3() throws -> Cls_wrongK5_18a { fatalError() }; var v4: (Int, Int) { fatalError() }; lazy var l5: Int = cls_wrong_make() }  // ! 'subscript(s1:)' overrides a 'static' declaration
class Cls_wrongK5_20a { var v2: (Int) throws -> Int { fatalError() }; lazy private var l3: String = cls_wrong_make() }
extension Cls_wrongK5_20a { var a1: String { get throws { fatalError() } } }
class Cls_wrongK5_20b { init(i40: String, i41: Cls_wrongK5_20a?) { self.init() } }  // ! designated initializer for 'Cls_wrongK5_20b' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
class Cls_wrongK5_21a {  }
extension Cls_wrongK5_21a { static func f1(_ x0: [Bool], _ x1: Int) throws -> String? { fatalError() } }
class Cls_wrongK5_21b: Cls_wrongK5_21a { override static func f1(_ x0: [Bool], _ x1: Int) throws -> String? { fatalError() }; var o2: [Int] = cls_wrong_make() { willSet { } }; lazy fileprivate var l3: Bool? = cls_wrong_make() }  // ! 'f1(_:_:)' cannot override a declaration from an extension | 'f1(_:_:)' does not override any member of its superclass
public class Cls_wrongK5_36a<T> { final var s1: T? = cls_wrong_make() }
class Cls_wrongK5_36b: Cls_wrongK5_36a<String> { func f2(_ x0: Int, _ x1: @escaping (Cls_wrongK5_36a<Int>) throws -> Cls_wrongK5_36a<Int>) throws -> Bool? { fatalError() }; var o3: (Int, Int) = cls_wrong_make() { willSet { } } }
public class Cls_wrongK5_36c: Cls_wrongK5_36a<String> { override var s1: String? = cls_wrong_make(); final let l4: Cls_wrongK5_36a<Int> = cls_wrong_make(); public func f5(_ x0: Int) -> (Cls_wrongK5_36b) -> Int { fatalError() } }  // ! 's1' overrides a 'final' declaration | method cannot be declared public because its result uses an internal type
class Cls_wrongK5_36d: Cls_wrongK5_36b { override func f2(_ x0: Int, _ x1: Cls_wrongK5_36a<Int>) throws -> Bool?? { fatalError() }; override var o3: (Int, Int) { get { fatalError() } set { } }; fileprivate func f6(_ x0: Cls_wrongK5_36a<Int>?) -> (Bool) throws -> Bool { fatalError() }; var v7: (Cls_wrongK5_36c) throws -> Cls_wrongK5_36c { fatalError() }; let l8: Cls_wrongK5_36a<Int> = cls_wrong_make() }  // ! 'f2(_:_:)' does not override any member of its superclass
class Cls_wrongK5_56a<T> { func f1(_ x0: Bool?, _ x1: String) -> Int { fatalError() }; fileprivate var v2: T { fatalError() } }
extension Cls_wrongK5_56a { convenience init(i30: Int, i31: @escaping () -> Int) { self.init() } }
public class Cls_wrongK5_56b<T>: Cls_wrongK5_56a<T> { override fileprivate var v2: T { fatalError() }; override init?(i30: Int, i31: @escaping () -> Int) { super.init(i30: cls_wrong_make(), i31: cls_wrong_make()) }; private var s4: Int = cls_wrong_make(); func f5(_ x0: Int) throws -> Cls_wrongK5_56a<Int>? { fatalError() } }  // ! 'init(i30:i31:)' cannot override a declaration from an extension | 'init(i30:i31:)' does not override any member of its superclass | class cannot be declared public because its superclass uses an internal type | must call a designated initializer of the superclass 'subclasses.Cls_wrongK5_56a<A>'
final class Cls_wrongK5_59a<T> { public class var s1: (T) -> Int { get { fatalError() } set { } } }
class Cls_wrongK5_59b: Cls_wrongK5_59a<String> { final let l2: Bool = cls_wrong_make() }  // ! inheritance from a final class 'subclasses.Cls_wrongK5_59a<Swift.String>'
extension Cls_wrongK5_59b { override public class var s1: (String) -> Int { get { fatalError() } set { } } }  // ! 's1' declared in an extension cannot override a member of the superclass
public class Cls_wrongK5_61a<T> { convenience init?(i10: [T]) { fatalError() }; private func f3() -> Bool { fatalError() } }
extension Cls_wrongK5_61a { public func f2(_ x0: Int) throws -> String? { fatalError() } }
class Cls_wrongK5_61b<T>: Cls_wrongK5_61a<T> { override public func f2(_ x0: Int) throws -> String? { fatalError() }; func f3() -> Bool { fatalError() }; func f4(_ x0: T) -> Cls_wrongK5_61a<Int> { fatalError() } }  // ! 'f2(_:)' cannot override a declaration from an extension | 'f2(_:)' does not override any member of its superclass
class Cls_wrongK5_63a { private class func f1(_ x0: @escaping () -> String) -> (String) throws -> String { fatalError() }; class subscript(s2 x0: String, s2 x1: Bool) -> String { get { fatalError() } set { } } }
class Cls_wrongK5_63b: Cls_wrongK5_63a { override fileprivate subscript(s2 x0: String, s2 x1: Bool) -> String { get { fatalError() } set { } }; private var s3: Cls_wrongK5_63a { get { fatalError() } set { } } }  // ! 'subscript(s2:s2:)' does not override any member of its superclass
class Cls_wrongK5_80a { final static subscript(s1 x0: Int) -> Int { get { fatalError() } } }  // ! static declarations are already final
public class Cls_wrongK5_80b: Cls_wrongK5_80a { lazy fileprivate var l2: String = cls_wrong_make(); public func f3(_ x0: @escaping () -> Int) -> Cls_wrongK5_80a? { fatalError() }; static func f4(_ x0: Int) throws -> [Int] { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type | method cannot be declared public because its result uses an internal type
open class Cls_wrongK5_85a { subscript(s1 x0: Int) -> String { get { fatalError() } }; fileprivate var s2: Int = cls_wrong_make() }
open class Cls_wrongK5_85b<T>: Cls_wrongK5_85a { override subscript(s1 x0: Int) -> String { get { fatalError() } }; override fileprivate var s2: Int { get { fatalError() } set { } }; var s3: [T] = cls_wrong_make(); final class var a4: Bool { get throws { fatalError() } } }
open class Cls_wrongK5_85c: Cls_wrongK5_85a { fileprivate var s5: String = cls_wrong_make(); let l6: Cls_wrongK5_85b<Int> = cls_wrong_make(); func f7() -> Cls_wrongK5_85a? { fatalError() } }
class Cls_wrongK5_85d: Cls_wrongK5_85c { override subscript(s1 x0: Int) -> String { get { fatalError() } }; override var l6: Cls_wrongK5_85b<Int> { fatalError() }; override private func f7() -> Cls_wrongK5_85a? { fatalError() }; class var a8: (Bool, Int) { get { fatalError() } }; var o9: () -> Cls_wrongK5_85c = cls_wrong_make() { didSet { } } }  // ! cannot override immutable 'let' property 'l6' with the getter of a 'var' | overriding 'f7()' must be as accessible as the declaration it overrides
class Cls_wrongK5_87a { var a1: Int? { get { fatalError() } } }
class Cls_wrongK5_87b: Cls_wrongK5_87a { override var a1: Int? { get throws { fatalError() } }; fileprivate func f2() -> () -> Cls_wrongK5_87a { fatalError() } }  // ! cannot override non-throwing property 'a1' with a throwing one
final class Cls_wrongK5_93a<T> { static func f1() -> T? { fatalError() } }
open class Cls_wrongK5_93b: Cls_wrongK5_93a<String> { var o3: (String) throws -> String = cls_wrong_make() { didSet { } } }  // ! class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK5_93a<Swift.String>' of open class must be open
extension Cls_wrongK5_93b { public var s2: Cls_wrongK5_93a<Int>? { get { fatalError() } set { } } }  // ! property cannot be declared public because its type uses an internal type
open class Cls_wrongK5_96a<T> { required init(i10: [Int]) throws { fatalError() } }  // ! 'required' initializer must be accessible wherever class 'Cls_wrongK5_96a' can be subclassed
public class Cls_wrongK5_96b: Cls_wrongK5_96a<Int> { required init(i10: [Int]) throws { fatalError() }; class var v2: Cls_wrongK5_96a<Int> { fatalError() }; var o3: Int? = cls_wrong_make() { willSet { } }; func f4() throws -> Self { fatalError() } }
open class Cls_wrongK6_9a { public func f1() -> Int { fatalError() }; init(i20: Bool?) throws { fatalError() } }
class Cls_wrongK6_9b: Cls_wrongK6_9a { override init?(i20: Bool?) throws { fatalError() }; fileprivate class var a3: Cls_wrongK6_9a { get { fatalError() } }; public var o4: Int = cls_wrong_make() { didSet { } }; private var s5: String { get { fatalError() } set { } } }  // ! failable initializer 'init(i20:)' cannot override a non-failable initializer
open class Cls_wrongK6_16a { convenience init?() throws { self.init(i30: cls_wrong_make()) }; public subscript(s2 x0: Int?) -> () -> String { get { fatalError() } set { } }; private init(i30: Int) { fatalError() } }
public class Cls_wrongK6_16b: Cls_wrongK6_16a { override private init(i30: Int) { super.init(i30: cls_wrong_make()) }; class subscript(s4 x0: Int) -> (Cls_wrongK6_16a, Int) { get { fatalError() } }; fileprivate static var v5: String { fatalError() } }  // ! 'init(i30:)' does not override any member of its superclass | designated initializer for 'Cls_wrongK6_16b' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type (_)
open class Cls_wrongK6_18a {  }
extension Cls_wrongK6_18a { class var v1: [Bool] { fatalError() } }
class Cls_wrongK6_18b: Cls_wrongK6_18a { override class var v1: [Bool] { fatalError() }; var v2: () -> Int { fatalError() } }  // ! 'v1' cannot override a declaration from an extension | 'v1' does not override any member of its superclass
class Cls_wrongK6_53a { var a1: (Int, Int) { get throws { fatalError() } } }
public class Cls_wrongK6_53b: Cls_wrongK6_53a { override var a1: (Int, Int) { fatalError() }; func f2(_ x0: Int) -> Cls_wrongK6_53a { fatalError() }; public class func f3(_ x0: Cls_wrongK6_53a?) throws -> String { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type | method cannot be declared public because its parameter uses an internal type
class Cls_wrongK6_67a { init(i10: Int) { fatalError() } }
class Cls_wrongK6_67b: Cls_wrongK6_67a { override init?(i10: Int) { super.init(i10: cls_wrong_make()) }; fileprivate var s2: (String, Int) = cls_wrong_make(); convenience init(i30: Cls_wrongK6_67a) { self.init(i10: cls_wrong_make()) }; let l4: (Int) throws -> Int = cls_wrong_make() }  // ! a non-failable initializer cannot delegate to failable initializer 'init(i10:)' written with 'init?' | failable initializer 'init(i10:)' cannot override a non-failable initializer
public class Cls_wrongK6_67c: Cls_wrongK6_67a { var s5: Cls_wrongK6_67b = cls_wrong_make(); convenience init() { fatalError() }; func f7(_ x0: @escaping (Cls_wrongK6_67a) throws -> Cls_wrongK6_67a, _ x1: @escaping (Int) throws -> Int) -> [Cls_wrongK6_67a] { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type
class Cls_wrongK6_68a { convenience init(i10: @escaping () -> Int) throws { fatalError() }; var s2: (Int, Int) = cls_wrong_make(); fileprivate func f3(_ x0: Int) -> Bool { fatalError() } }
class Cls_wrongK6_68b { class func f4(_ x0: Int, _ x1: Cls_wrongK6_68a?) -> Self { fatalError() } }
final class Cls_wrongK6_68c: Cls_wrongK6_68a { override fileprivate func f3(_ x0: Int) -> Bool { fatalError() }; init(i50: Cls_wrongK6_68b?, i51: Cls_wrongK6_68a) { try super.init(i10: cls_wrong_make()) } }  // ! must call a designated initializer of the superclass 'subclasses.Cls_wrongK6_68a'
public class Cls_wrongK6_81a { private var s1: (Int, Int) = cls_wrong_make(); public var s2: (Bool) throws -> Bool = cls_wrong_make() }
public class Cls_wrongK6_81b: Cls_wrongK6_81a { private init(i30: Bool) throws { super.init() } }
public class Cls_wrongK6_81c: Cls_wrongK6_81b { init?(i30: Bool) throws { try super.init(i30: cls_wrong_make()) }; var s4: Int = cls_wrong_make(); init!(i50: Int, i51: Cls_wrongK6_81b?) { try super.init(i30: cls_wrong_make()) } }  // ! designated initializer for 'Cls_wrongK6_81c' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | designated initializer for 'Cls_wrongK6_81c' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | value of type '_' has no member 'init' | value of type '_' has no member 'init'
class Cls_wrongK7_2a { private var o1: Int? = cls_wrong_make() { willSet { } }; func f2(_ x0: Bool, _ x1: @escaping (Int) -> Int) -> [Int] { fatalError() }; subscript(s3 x0: String) -> String { get { fatalError() } set { } } }
open class Cls_wrongK7_2b { public var s4: String = cls_wrong_make(); let l5: Cls_wrongK7_2a = cls_wrong_make(); subscript(s6 x0: Int) -> String { get { fatalError() } } }
open class Cls_wrongK7_2c<T>: Cls_wrongK7_2b { override var l5: Cls_wrongK7_2a { fatalError() }; override public subscript(s6 x0: Int) -> String { get { fatalError() } }; init(i70: Bool) { super.init() }; fileprivate class var s8: Int { get { fatalError() } set { } } }  // ! cannot override immutable 'let' property 'l5' with the getter of a 'var'
class Cls_wrongK7_2d: Cls_wrongK7_2a { override func f2(_ x0: Bool, _ x1: @escaping (Int) -> Int) -> [Int]? { fatalError() }; var a9: Cls_wrongK7_2b { get { fatalError() } }; final class func f10(_ x0: Bool) -> String { fatalError() }; fileprivate var s11: Int { get { fatalError() } set { } } }  // ! 'f2(_:_:)' does not override any member of its superclass
public class Cls_wrongK7_6a<T> { func f1(_ x0: @escaping (Int) -> Int) -> Bool { fatalError() }; init(i20: @escaping (String) -> Int, i21: Bool) { fatalError() }; let l3: Int = cls_wrong_make() }
class Cls_wrongK7_6b: Cls_wrongK7_6a<Int> { override final init(i20: @escaping (String) -> Int, i21: Bool) { fatalError() }; var s4: () -> Cls_wrongK7_6a<Int> = cls_wrong_make() }  // ! 'final' modifier cannot be applied to this declaration
open class Cls_wrongK7_9a<T> { func f1(_ x0: Int) -> Self { fatalError() }; public static subscript(s2 x0: T?, s2 x1: [Int]) -> (Int) throws -> Int { get { fatalError() } set { } } }
open class Cls_wrongK7_9b<T>: Cls_wrongK7_9a<T> { func f3(_ x0: Int, _ x1: (Bool, Int)) -> Self { fatalError() }; init(i40: (Int, Int), i41: T) { fatalError() }; func f5(_ x0: Int) -> Bool? { fatalError() } }
extension Cls_wrongK7_9b { override public static subscript(s2 x0: T?, s2 x1: [Int]) -> (Int) throws -> Int { get { fatalError() } set { } } }  // ! 'subscript(s2:s2:)' declared in an extension cannot override a member of the superclass
public class Cls_wrongK7_13a { init(i10: @escaping (String) -> Int) { fatalError() }; var a2: String { get throws { fatalError() } }; var s3: () -> Bool = cls_wrong_make() }
class Cls_wrongK7_13b<T>: Cls_wrongK7_13a { override final init(i10: Int?) { super.init(i10: cls_wrong_make()) }; static func f4(_ x0: Int) -> Int { fatalError() }; init(i50: Bool) { super.init(i10: cls_wrong_make()) }; final var s6: String = cls_wrong_make() }  // ! 'final' modifier cannot be applied to this declaration | 'init(i10:)' does not override any member of its superclass
public class Cls_wrongK7_23a { init() { fatalError() }; var v2: String { fatalError() } }
class Cls_wrongK7_23b: Cls_wrongK7_23a { private init(i30: Int?, i31: String?) throws { super.init() } }
extension Cls_wrongK7_23b { override init() { fatalError() } }  // ! 'init()' declared in an extension cannot override a member of the superclass | designated initializer cannot be declared in an extension of 'Cls_wrongK7_23b'; did you mean this to be a convenience initializer?
final class Cls_wrongK7_23c<T>: Cls_wrongK7_23a { override init() { super.init() }; override var v2: String { get { fatalError() } }; public var s4: (Bool, Int) = cls_wrong_make() }
class Cls_wrongK7_37a { required init(i10: String?, i11: Int?) { fatalError() }; public var a2: (String, Int) { get { fatalError() } } }
open class Cls_wrongK7_37b: Cls_wrongK7_37a { subscript(s3 x0: Cls_wrongK7_37a) -> Cls_wrongK7_37a { get { fatalError() } } }  // ! class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK7_37a' of open class must be open
final class Cls_wrongK7_73a { init(i10: Bool, i11: [Int]) { self.init() }; lazy var l2: [String] = cls_wrong_make() }  // ! designated initializer for 'Cls_wrongK7_73a' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
extension Cls_wrongK7_73a { private var s3: [String] { get { fatalError() } set { } } }
final class Cls_wrongK7_73b: Cls_wrongK7_73a { override init(i10: Bool, i11: [Int]) { super.init(i10: cls_wrong_make(), i11: cls_wrong_make()) }; func f4(_ x0: String?, _ x1: [Bool]) -> [Int] { fatalError() } }  // ! inheritance from a final class 'subclasses.Cls_wrongK7_73a'
class Cls_wrongK7_93a { var s1: Int = cls_wrong_make() }
extension Cls_wrongK7_93a { var s2: (Bool, Int) = cls_wrong_make() }  // ! extensions must not contain stored properties
class Cls_wrongK7_93b: Cls_wrongK7_93a { override var s1: Int { get { fatalError() } }; var s3: Int = cls_wrong_make(); lazy var l4: String? = cls_wrong_make(); var s5: Cls_wrongK7_93a = cls_wrong_make() }  // ! cannot override mutable property with read-only property 's1'
extension Cls_wrongK7_93b { override var s2: (Bool, Int) { get { fatalError() } set { } } }  // ! 's2' declared in an extension cannot override a member of the superclass
class Cls_wrongK7_97a { public class var s1: String { get { fatalError() } set { } }; private func f2(_ x0: Int, _ x1: String) -> Int { fatalError() } }
open class Cls_wrongK7_97b<T>: Cls_wrongK7_97a { final var s3: (Cls_wrongK7_97a) throws -> Cls_wrongK7_97a = cls_wrong_make() }  // ! class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK7_97a' of open class must be open
extension Cls_wrongK7_97b { override public class var s1: String { get { fatalError() } set { } } }  // ! 's1' declared in an extension cannot override a member of the superclass
final class Cls_wrongK7_100a { fileprivate class func f1(_ x0: String?) throws -> (Int) -> Int { fatalError() } }
class Cls_wrongK7_100b: Cls_wrongK7_100a { override fileprivate class func f1(_ x0: String?) -> (Int) -> Int { fatalError() }; private class subscript(s2 x0: Int) -> Cls_wrongK7_100a { get { fatalError() } }; let l3: (Int) throws -> Int = cls_wrong_make(); final var o4: Int? = cls_wrong_make() { didSet { } } }  // ! 'f1(_:)' overrides a 'static' declaration | inheritance from a final class 'subclasses.Cls_wrongK7_100a'
final class Cls_wrongK7_100c { fileprivate let l5: [Bool] = cls_wrong_make() }
open class Cls_wrongK8_8a { lazy private var l2: Int? = cls_wrong_make() }
extension Cls_wrongK8_8a { func f1(_ x0: Bool?, _ x1: Bool) -> () -> Bool { fatalError() } }
class Cls_wrongK8_8b<T>: Cls_wrongK8_8a { override func f1(_ x0: Bool?, _ x1: Bool) -> () -> Bool { fatalError() }; override private var l2: Int? { get { fatalError() } }; public func f3(_ x0: Int, _ x1: Int) -> [Cls_wrongK8_8a] { fatalError() }; final class func f4(_ x0: String?) -> (Bool) throws -> Bool { fatalError() } }  // ! 'f1(_:_:)' cannot override a declaration from an extension | 'f1(_:_:)' does not override any member of its superclass | 'l2' does not override any member of its superclass
open class Cls_wrongK8_16a { static func f1(_ x0: @escaping (String) throws -> String) -> Bool { fatalError() }; fileprivate static func f2(_ x0: @escaping (Int) throws -> Int, _ x1: Int?) throws -> Self { fatalError() }; class var a3: Int { get { fatalError() } } }
class Cls_wrongK8_16b { private var s4: Bool { get { fatalError() } set { } }; var v5: Int { fatalError() } }
final class Cls_wrongK8_16c: Cls_wrongK8_16a { override static func f1(_ x0: @escaping (String) throws -> String) -> Bool { fatalError() }; override fileprivate public static func f2(_ x0: @escaping (Int) throws -> Int, _ x1: Int?) throws -> Self? { fatalError() }; fileprivate subscript(s6 x0: (Int) throws -> Int) -> (Int) -> Int { get { fatalError() } }; class subscript(s7 x0: Cls_wrongK8_16b) -> String { get { fatalError() } }; var o8: Cls_wrongK8_16b = cls_wrong_make() { didSet { } } }  // ! 'f1(_:)' overrides a 'static' declaration | 'f2(_:_:)' does not override any member of its superclass | duplicate modifier
class Cls_wrongK8_31a { init(i10: @escaping (Bool) -> Int, i11: Int?) throws { fatalError() }; init!(i20: Int) { fatalError() }; var a3: (Int) -> Int { get throws { fatalError() } } }
final class Cls_wrongK8_31b: Cls_wrongK8_31a { subscript(s4 x0: Int) -> Cls_wrongK8_31a { get { fatalError() } } }
public class Cls_wrongK8_31c<T>: Cls_wrongK8_31a { override init(i10: @escaping (Bool) -> Int, i11: Int?) throws { super.init(i20: cls_wrong_make()) }; override init!(i20: Int) { try super.init(i10: cls_wrong_make(), i11: cls_wrong_make()) }; override var a3: (Int) -> Int { didSet { } }; private var o5: Int = cls_wrong_make() { didSet { } } }  // ! cannot observe read-only property 'a3'; it can't change | class cannot be declared public because its superclass uses an internal type | errors thrown from here are not handled
public class Cls_wrongK8_35a { let l1: (Int, Int) = cls_wrong_make() }
extension Cls_wrongK8_35a { class func f2(_ x0: Int?) -> String? { fatalError() } }
final class Cls_wrongK8_35b: Cls_wrongK8_35a { override class func f2(_ x0: Int?) -> String? { fatalError() }; var a3: String { get { fatalError() } } }  // ! 'f2(_:)' cannot override a declaration from an extension | 'f2(_:)' does not override any member of its superclass
open class Cls_wrongK8_40a { class func f1(_ x0: (Int, Int), _ x1: Bool) -> String? { fatalError() } }
class Cls_wrongK8_40b<T>: Cls_wrongK8_40a { override fileprivate class func f1(_ x0: (Int, Int), _ x1: Bool) -> String? { fatalError() }; fileprivate var v2: T? { fatalError() }; var s3: Bool { get { fatalError() } set { } }; private var o4: Bool = cls_wrong_make() { willSet { } } }  // ! overriding 'f1(_:_:)' must be as accessible as the declaration it overrides
class Cls_wrongK8_54a { class func f1(_ x0: Int?, _ x1: Bool) -> (Int, Int) { fatalError() } }
class Cls_wrongK8_54b: Cls_wrongK8_54a { override class func f1(_ x0: Int?, _ x1: Bool) -> (Int, Int) { fatalError() } }
extension Cls_wrongK8_54b { subscript(s2 x0: Int) -> String { get { fatalError() } } }
class Cls_wrongK8_54c: Cls_wrongK8_54b { override subscript(s2 x0: Int) -> String { get { fatalError() } }; class func f3() -> Cls_wrongK8_54a { fatalError() } }  // ! 'subscript(s2:)' cannot override a declaration from an extension | 'subscript(s2:)' does not override any member of its superclass
open class Cls_wrongK8_79a { init?(i10: String) { fatalError() } }
class Cls_wrongK8_79b { fileprivate class subscript(s2 x0: (Cls_wrongK8_79a) throws -> Cls_wrongK8_79a) -> (Cls_wrongK8_79a) throws -> Cls_wrongK8_79a { get { fatalError() } set { } } }
final class Cls_wrongK8_79c: Cls_wrongK8_79a { override init(i10: String) { super.init(i10: cls_wrong_make()) }; lazy private var l3: Bool = cls_wrong_make(); init(i40: Int, i41: String) throws { super.init() } }  // ! a non-failable initializer cannot delegate to failable initializer 'init(i10:)' written with 'init?' | designated initializer for 'Cls_wrongK8_79c' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type ()
public class Cls_wrongK8_94a { func f1(_ x0: Int) -> Bool { fatalError() }; private static func f2(_ x0: Bool) throws -> Int { fatalError() }; final var o3: Int? = cls_wrong_make() { willSet { } } }
class Cls_wrongK8_94b: Cls_wrongK8_94a { override func f1(_ x0: Int) -> Bool { fatalError() }; lazy private var l4: (Int) -> Int = cls_wrong_make() }
extension Cls_wrongK8_94b { override private static func f2(_ x0: Bool?) throws -> Int { fatalError() } }  // ! 'f2(_:)' does not override any member of its superclass
class Cls_wrongK8_94c: Cls_wrongK8_94b { override func f1(_ x0: Int) -> Bool { fatalError() }; override final var o3: Int { fatalError() }; override private var l4: (Int) -> Int { fatalError() }; var o5: () -> Bool = cls_wrong_make() { willSet { } }; private func f6(_ x0: Cls_wrongK8_94b) -> (Cls_wrongK8_94b) throws -> Cls_wrongK8_94b { fatalError() }; required init(i70: Cls_wrongK8_94b) { fatalError() } }  // ! 'l4' does not override any member of its superclass | 'o3' overrides a 'final' declaration
open class Cls_wrongK8_111a<T> { subscript(s1 x0: Bool?, s1 x1: (T) -> Int) -> Bool { get { fatalError() } } }
class Cls_wrongK8_111b: Cls_wrongK8_111a<String> { func f2(_ x0: @escaping (Int) throws -> Int) -> Self { fatalError() } }
extension Cls_wrongK8_111b { override subscript(s1 x0: Bool?, s1 x1: (String) -> Int) -> Bool { get { fatalError() } } }  // ! 'subscript(s1:s1:)' declared in an extension cannot override a member of the superclass
open class Cls_wrongK9_18a { private static subscript(s1 x0: Bool?, s1 x1: [Bool]) -> String { get { fatalError() } } }
class Cls_wrongK9_18b: Cls_wrongK9_18a { override private class subscript(s1 x0: Bool?, s1 x1: [Bool]) -> String? { get { fatalError() } set { } }; private init?(i20: [Int]) { fatalError() } }  // ! 'subscript(s1:s1:)' does not override any member of its superclass
class Cls_wrongK9_18c: Cls_wrongK9_18b { override private init?(i20: [Int]) throws { super.init(i20: cls_wrong_make()) }; static func f3(_ x0: Int?) -> (Cls_wrongK9_18a) -> Int { fatalError() } }  // ! 'init(i20:)' does not override any member of its superclass | designated initializer for 'Cls_wrongK9_18c' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | value of type '_' has no member 'init'
open class Cls_wrongK9_33a {  }
extension Cls_wrongK9_33a { convenience init!(i10: (Int, Int), i11: Int) throws { self.init() } }
class Cls_wrongK9_33b: Cls_wrongK9_33a { lazy public var l2: String = cls_wrong_make() }
final class Cls_wrongK9_33c: Cls_wrongK9_33a { override convenience init?(i10: (Int, Int), i11: Int) throws { fatalError() }; var v3: (Bool) -> Int { fatalError() } }  // ! 'init(i10:i11:)' cannot override a declaration from an extension | 'init(i10:i11:)' does not override any member of its superclass
open class Cls_wrongK9_38a { var v1: Int { fatalError() }; final func f3(_ x0: Int) -> Int? { fatalError() } }
extension Cls_wrongK9_38a { final subscript(s2 x0: Int, s2 x1: Bool) -> String { get { fatalError() } } }
class Cls_wrongK9_38b: Cls_wrongK9_38a { override var v1: Int { get { fatalError() } set { } }; override subscript(s2 x0: Int, s2 x1: Bool) -> String { get { fatalError() } }; override func f3(_ x0: Int) -> Int? { fatalError() }; var s4: Cls_wrongK9_38a = cls_wrong_make() }  // ! 'f3(_:)' overrides a 'final' declaration | 'subscript(s2:s2:)' cannot override a declaration from an extension | 'subscript(s2:s2:)' does not override any member of its superclass
open class Cls_wrongK9_62a { static func f1(_ x0: Int) -> String { fatalError() } }
final class Cls_wrongK9_62b: Cls_wrongK9_62a { override fileprivate static func f1(_ x0: Int) -> String { fatalError() }; public func f2(_ x0: Int, _ x1: @escaping (Cls_wrongK9_62a) -> Int) -> Int { fatalError() } }  // ! 'f1(_:)' overrides a 'static' declaration
final class Cls_wrongK9_75a { subscript(s1 x0: () -> Int) -> () -> String { get { fatalError() } set { } } }
final class Cls_wrongK9_75b: Cls_wrongK9_75a { class var a2: (Cls_wrongK9_75a, Int) { get { fatalError() } } }  // ! inheritance from a final class 'subclasses.Cls_wrongK9_75a'
open class Cls_wrongK9_75c<T>: Cls_wrongK9_75b { static var a2: (Cls_wrongK9_75a, Int) { get { fatalError() } }; fileprivate class func f3(_ x0: T) throws -> [T] { fatalError() }; init(i40: @escaping (Int) throws -> Int, i41: T) throws { fatalError() } }  // ! 'a2' overrides a 'static' declaration | class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK9_75b' of open class must be open
extension Cls_wrongK9_75c { class var s5: Bool { get { fatalError() } set { } } }
class Cls_wrongK9_84a { class subscript(s1 x0: Int) -> String { get { fatalError() } }; var a2: (Int) throws -> Int { get { fatalError() } }; static func f3() -> Bool? { fatalError() } }
public class Cls_wrongK9_84b<T>: Cls_wrongK9_84a { override static func f3() -> Bool? { fatalError() }; private var a5: Bool? { get { fatalError() } } }  // ! 'f3()' overrides a 'static' declaration | class cannot be declared public because its superclass uses an internal type
extension Cls_wrongK9_84b { override public class subscript(s1 x0: Int) -> String { get { fatalError() } }; static func f4(_ x0: T?) -> String? { fatalError() } }  // ! 'subscript(s1:)' declared in an extension cannot override a member of the superclass
final class Cls_wrongK9_94a { var s1: Int = cls_wrong_make() }
final class Cls_wrongK9_94b: Cls_wrongK9_94a { lazy var l2: Cls_wrongK9_94a = cls_wrong_make() }  // ! inheritance from a final class 'subclasses.Cls_wrongK9_94a'
final class Cls_wrongK9_94c: Cls_wrongK9_94a { init() throws { fatalError() }; public var s4: (Cls_wrongK9_94b, Int) = cls_wrong_make() }  // ! cannot override non-throwing 'init()' with a throwing one | inheritance from a final class 'subclasses.Cls_wrongK9_94a' | overriding declaration requires an 'override' keyword
class Cls_wrongK11_5a { lazy var l1: (Int) -> Int = cls_wrong_make() }
public class Cls_wrongK11_5b: Cls_wrongK11_5a { override var l1: (Int) -> Int { didSet { } }; lazy private var l2: Int = cls_wrong_make() }  // ! class cannot be declared public because its superclass uses an internal type
public class Cls_wrongK11_5c: Cls_wrongK11_5a { private func f3(_ x0: @escaping () -> Cls_wrongK11_5a) throws -> (String) throws -> String { fatalError() }; func f4() throws -> String { fatalError() } }  // ! class cannot be declared public because its superclass uses an internal type
extension Cls_wrongK11_5c { init!() { fatalError() } }  // ! 'init()' declared in an extension cannot override a member of the superclass | designated initializer cannot be declared in an extension of 'Cls_wrongK11_5c'; did you mean this to be a convenience initializer?
open class Cls_wrongK11_8a { subscript(s1 x0: [Bool]) -> [String] { get { fatalError() } }; fileprivate static func f3() throws -> (Bool, Int) { fatalError() } }
extension Cls_wrongK11_8a { required init(i20: String?) { self.init() } }  // ! 'required' initializer must be accessible wherever class 'Cls_wrongK11_8a' can be subclassed | 'required' initializer must be declared directly in a class, not in an extension
class Cls_wrongK11_8b<T>: Cls_wrongK11_8a { override subscript(s1 x0: [Bool]) -> [String] { get { fatalError() } }; let l4: [Int] = cls_wrong_make(); var s5: [T] = cls_wrong_make() }
final class Cls_wrongK11_16a { public func f1(_ x0: Int?) throws -> String { fatalError() }; class var a2: Bool { get throws { fatalError() } } }
extension Cls_wrongK11_16a { subscript(s3 x0: String?) -> (Int, Int) { get { fatalError() } set { } } }
public class Cls_wrongK11_16b: Cls_wrongK11_16a { override class var a2: Bool { get throws { fatalError() } }; override subscript(s3 x0: String?) -> (Int, Int) { get { fatalError() } set { } }; func f4(_ x0: @escaping (Cls_wrongK11_16a) throws -> Cls_wrongK11_16a, _ x1: Bool) throws -> [String] { fatalError() } }  // ! 'a2' overrides a 'static' declaration | 'subscript(s3:)' cannot override a declaration from an extension | 'subscript(s3:)' does not override any member of its superclass | class cannot be declared public because its superclass uses an internal type | inheritance from a final class 'subclasses.Cls_wrongK11_16a'
final class Cls_wrongK11_29a { required init(i10: @escaping (Bool) throws -> Bool) throws { fatalError() }; required init() { fatalError() }; convenience init() throws { self.init() } }  // ! invalid redeclaration of 'init()'
class Cls_wrongK11_29b<T>: Cls_wrongK11_29a { required init(i10: @escaping (Bool) throws -> Bool) throws { try super.init() }; required init() { try super.init() }; func f4(_ x0: @escaping (Int) -> Int, _ x1: String) -> [T] { fatalError() }; public var s5: T { get { fatalError() } set { } } }  // ! inheritance from a final class 'subclasses.Cls_wrongK11_29a'
final class Cls_wrongK11_55a { public static subscript(s1 x0: (Int) throws -> Int) -> String { get { fatalError() } }; lazy fileprivate var l2: Bool = cls_wrong_make(); var a3: Bool? { get throws { fatalError() } } }
final class Cls_wrongK11_55b<T>: Cls_wrongK11_55a { class func f4(_ x0: [String]) -> () -> Int { fatalError() } }  // ! inheritance from a final class 'subclasses.Cls_wrongK11_55a'
extension Cls_wrongK11_55b { override public static subscript(s1 x0: (Int) throws -> Int) -> String { get { fatalError() } } }  // ! 'subscript(s1:)' declared in an extension cannot override a member of the superclass
public class Cls_wrongK11_58a { lazy fileprivate var l1: String = cls_wrong_make() }
extension Cls_wrongK11_58a { required init(i20: String) { fatalError() } }  // ! 'required' initializer must be declared directly in a class, not in an extension
public class Cls_wrongK11_58b: Cls_wrongK11_58a { static var a3: Bool? { get throws { fatalError() } } }
class Cls_wrongK11_100a { public var a1: (Bool) throws -> Bool { get { fatalError() } }; public func f2(_ x0: String?) -> (String, Int) { fatalError() } }
class Cls_wrongK11_100b: Cls_wrongK11_100a { override public private func f2(_ x0: String) -> (String, Int) { fatalError() }; init(i30: @escaping (Int) -> Int, i31: Int) throws { fatalError() }; func f4(_ x0: Cls_wrongK11_100a) -> Int { fatalError() } }  // ! 'f2(_:)' does not override any member of its superclass | duplicate modifier
extension Cls_wrongK11_100b { final var v5: Bool { fatalError() } }
final class Cls_wrongK13_27a<T> { var s2: Int = cls_wrong_make() }
extension Cls_wrongK13_27a { public class subscript(s1 x0: () -> Bool, s1 x1: Int) -> Int { get { fatalError() } set { } } }
class Cls_wrongK13_27b: Cls_wrongK13_27a<String> { override public class subscript(s1 x0: () -> Bool, s1 x1: Int) -> Int? { get { fatalError() } }; override final var s2: Int { fatalError() }; init(i30: Cls_wrongK13_27a<Int>) { fatalError() } }  // ! 's2' overrides a 'static' declaration | 'subscript(s1:s1:)' does not override any member of its superclass | inheritance from a final class 'subclasses.Cls_wrongK13_27a<Swift.String>'
open class Cls_wrongK13_38a { required init!(i10: (Int, Int)) throws { fatalError() } }  // ! 'required' initializer must be accessible wherever class 'Cls_wrongK13_38a' can be subclassed
class Cls_wrongK13_38b: Cls_wrongK13_38a { init?(i20: String) { try super.init(i10: cls_wrong_make()) }; public var a3: Int { get throws { fatalError() } }; convenience init(i40: (String, Int)) { self.init(i20: cls_wrong_make())! } }  // ! 'required' initializer 'init(i10:)' must be provided by a subclass | errors thrown from here are not handled
final class Cls_wrongK13_45a<T> { class var a1: T { get { fatalError() } } }  // ? 'required' initializer 'init(i10:)' must be provided by subclass of 'Cls_wrongK13_38a'
final class Cls_wrongK13_45b: Cls_wrongK13_45a<String> { override fileprivate static var a1: String { didSet { } }; func f2(_ x0: @escaping (String) throws -> String) -> (Int) -> Int { fatalError() }; class var a3: (Int, Int) { get throws { fatalError() } }; var v4: String { fatalError() } }  // ! 'a1' overrides a 'static' declaration | inheritance from a final class 'subclasses.Cls_wrongK13_45a<Swift.String>'
open class Cls_wrongK13_59a { var v1: Bool { fatalError() } }
open class Cls_wrongK13_59b: Cls_wrongK13_59a { var v1: Bool { didSet { } }; var s2: () -> Int = cls_wrong_make() }  // ! class 'Cls_wrongK13_59b' has no initializers | overriding declaration requires an 'override' keyword
public class Cls_wrongK13_114a { class func f1() -> Self? { fatalError() } }
extension Cls_wrongK13_114a { static var v2: Bool { fatalError() } }
final class Cls_wrongK13_114b: Cls_wrongK13_114a { override class func f1() -> Self? { fatalError() }; override class var v2: Bool { get { fatalError() } }; let l3: (Cls_wrongK13_114a) -> Int = cls_wrong_make() }  // ! 'v2' cannot override a declaration from an extension | 'v2' does not override any member of its superclass
final class Cls_wrongK14_15a { class func f1() -> Int { fatalError() } }
class Cls_wrongK14_15b<T>: Cls_wrongK14_15a { fileprivate func f2(_ x0: Cls_wrongK14_15a, _ x1: T?) throws -> (Int) throws -> Int { fatalError() }; final var s3: T = cls_wrong_make(); func f4(_ x0: Int?, _ x1: Bool) -> Self { fatalError() } }  // ! inheritance from a final class 'subclasses.Cls_wrongK14_15a'
class Cls_wrongK14_15c: Cls_wrongK14_15b<Int> { override class func f1() throws -> Int { fatalError() }; override fileprivate func f2(_ x0: Cls_wrongK14_15a, _ x1: Int?) throws -> (Int) throws -> Int { fatalError() }; public subscript(s5 x0: (String) -> Int) -> Int? { get { fatalError() } set { } }; class var s6: Bool { get { fatalError() } set { } }; lazy private var l7: Cls_wrongK14_15a = cls_wrong_make() }  // ! 'f1()' overrides a 'static' declaration
open class Cls_wrongK14_48a<T> { private init() { fatalError() } }
public class Cls_wrongK14_48b: Cls_wrongK14_48a<Int> { var a2: (Int, Int) { get throws { fatalError() } }; final let l3: () -> Bool = cls_wrong_make(); public var s4: Cls_wrongK14_48a<Int> = cls_wrong_make() }
public class Cls_wrongK14_48c: Cls_wrongK14_48b { override init() { super.init() }; override var a2: (Int, Int) { fatalError() }; func f5(_ x0: Int) -> [Bool] { fatalError() }; final let l6: Int = cls_wrong_make(); fileprivate var s7: Bool = cls_wrong_make() }  // ! 'init()' does not override any member of its superclass | designated initializer for 'Cls_wrongK14_48c' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | value of type '_' has no member 'init'
open class Cls_wrongK15_113a {  }
extension Cls_wrongK15_113a { private init?(i10: Bool) throws { self.init() } }  // ! designated initializer cannot be declared in an extension of 'Cls_wrongK15_113a'; did you mean this to be a convenience initializer?
final class Cls_wrongK15_113b: Cls_wrongK15_113a { private init?(i10: Bool) throws { try super.init(i10: cls_wrong_make()) }; private func f2(_ x0: @escaping (Int) throws -> Int, _ x1: (Int, Int)) -> Int { fatalError() }; class func f3() throws -> () -> String { fatalError() } }  // ! designated initializer for 'Cls_wrongK15_113b' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | no way to call this with arguments of type (_)
open class Cls_wrongK17_9a {  }
extension Cls_wrongK17_9a { static subscript(s1 x0: String) -> Int { get { fatalError() } set { } } }
final class Cls_wrongK17_9b: Cls_wrongK17_9a { override static subscript(s1 x0: String) -> Int { get { fatalError() } set { } }; fileprivate var s2: (Bool) throws -> Bool = cls_wrong_make(); static func f4() -> Cls_wrongK17_9a? { fatalError() } }  // ! 'subscript(s1:)' cannot override a declaration from an extension | 'subscript(s1:)' does not override any member of its superclass
extension Cls_wrongK17_9b { var s3: Int { get { fatalError() } set { } } }
class Cls_wrongK17_77a { var s1: Bool? = cls_wrong_make(); fileprivate var v2: () -> Int { fatalError() }; var a3: String { get { fatalError() } } }
public class Cls_wrongK17_77b<T>: Cls_wrongK17_77a { override var s1: Bool { get { fatalError() } set { } }; override public var a3: String { didSet { } }; class var v4: Bool { fatalError() } }  // ! cannot observe read-only property 'a3'; it can't change | cannot override mutable property 's1' of type 'Swift.Bool?' with covariant type 'Swift.Bool' | class cannot be declared public because its superclass uses an internal type
class Cls_wrongK17_81a { func f1(_ x0: Int, _ x1: @escaping (Int) -> Int) -> Int { fatalError() } }
class Cls_wrongK17_81b<T>: Cls_wrongK17_81a { override func f1(_ x0: Int, _ x1: @escaping (Int) -> Int) -> Int? { fatalError() }; convenience init(i20: Int) { super.init() } }  // ! 'f1(_:_:)' does not override any member of its superclass | convenience initializer for 'Cls_wrongK17_81b' must delegate (with 'self.init') rather than chaining to a superclass initializer (with 'super.init')
class Cls_wrongK17_81c: Cls_wrongK17_81a { class subscript(s3 x0: Int) -> String { get { fatalError() } set { } }; private func f4(_ x0: (Bool, Int)) -> () -> String { fatalError() } }
final class Cls_wrongK17_81d: Cls_wrongK17_81b<Int> { override func f1(_ x0: Int, _ x1: @escaping (Int) -> Int) -> Int? { fatalError() }; override private init(i20: Int) { fatalError() }; func f5(_ x0: [Cls_wrongK17_81b<Int>]) throws -> Cls_wrongK17_81b<Int>? { fatalError() } }  // ! initializer does not override a designated initializer from its superclass
open class Cls_wrongK18_97a { var v1: (Bool, Int) { fatalError() } }
class Cls_wrongK18_97b: Cls_wrongK18_97a { override var v1: (Bool, Int) { get { fatalError() } set { } }; func f2(_ x0: Int, _ x1: @escaping (Cls_wrongK18_97a) throws -> Cls_wrongK18_97a) -> Int { fatalError() }; lazy private var l3: Cls_wrongK18_97a = cls_wrong_make(); final var s4: Bool = cls_wrong_make() }
public class Cls_wrongK18_97c: Cls_wrongK18_97a { override var v1: (Bool, Int) { get throws { fatalError() } }; lazy var l5: Cls_wrongK18_97b = cls_wrong_make(); static func f6(_ x0: String) -> (Bool) -> Int { fatalError() } }  // ! cannot override non-throwing property 'v1' with a throwing one
class Cls_wrongK21_14a { public class var s1: Bool { get { fatalError() } set { } } }
public class Cls_wrongK21_14b { public static var s2: Cls_wrongK21_14a { get { fatalError() } set { } } }  // ! property cannot be declared public because its type uses an internal type
class Cls_wrongK21_14c: Cls_wrongK21_14b { final func f3(_ x0: String?) -> Self? { fatalError() }; fileprivate func f4(_ x0: String) -> Int { fatalError() } }
open class Cls_wrongK21_64a { subscript(s1 x0: Int) -> Int { get { fatalError() } } }
public class Cls_wrongK21_64b<T>: Cls_wrongK21_64a { override private subscript(s1 x0: Int) -> Int { get { fatalError() } }; final func f3() -> T { fatalError() } }  // ! overriding 'subscript(s1:)' must be as accessible as the declaration it overrides
extension Cls_wrongK21_64b { func f2(_ x0: T) -> Int { fatalError() } }
class Cls_wrongK21_83a { public var s1: Bool { get { fatalError() } set { } }; fileprivate subscript(s3 x0: String) -> (Int) throws -> Int { get { fatalError() } } }
extension Cls_wrongK21_83a { final static func f2(_ x0: Bool?) -> (String, Int) { fatalError() } }
public class Cls_wrongK21_83b: Cls_wrongK21_83a { override static func f2(_ x0: Bool?) -> (String, Int) { fatalError() }; var s5: [Cls_wrongK21_83a] = cls_wrong_make(); func f6() -> Bool { fatalError() } }  // ! 'f2(_:)' cannot override a declaration from an extension | 'f2(_:)' does not override any member of its superclass | class cannot be declared public because its superclass uses an internal type
extension Cls_wrongK21_83b { func f4() -> () -> Bool { fatalError() } }
open class Cls_wrongK26_3a { let l1: Bool? = cls_wrong_make(); static func f2(_ x0: Bool?) -> (String, Int) { fatalError() } }
public class Cls_wrongK26_3b: Cls_wrongK26_3a { var v3: Cls_wrongK26_3a { fatalError() } }
extension Cls_wrongK26_3b { override static func f2(_ x0: Bool?) -> (String, Int) { fatalError() } }  // ! 'f2(_:)' declared in an extension cannot override a member of the superclass
class Cls_wrongK26_22a { fileprivate func f1(_ x0: Bool) -> Bool { fatalError() }; static var s2: String { get { fatalError() } set { } }; func f3(_ x0: Int) -> String { fatalError() } }
class Cls_wrongK26_22b: Cls_wrongK26_22a { override static var s2: String { get { fatalError() } set { } }; private init(i40: Int) throws { fatalError() } }  // ! 's2' overrides a 'static' declaration
final class Cls_wrongK26_22c<T>: Cls_wrongK26_22b { override static var s2: String = cls_wrong_make(); private var s5: Bool { get { fatalError() } set { } }; lazy var l6: (T, Int) = cls_wrong_make(); fileprivate func f7() -> [T] { fatalError() } }  // ! 's2' overrides a 'static' declaration | static stored properties not supported in generic types
class Cls_wrongK26_23a { private init(i10: [String]) { fatalError() } }
class Cls_wrongK26_23b: Cls_wrongK26_23a { override private init?(i10: [String]) { super.init(i10: cls_wrong_make()) }; class var v2: (Int) throws -> Int { fatalError() } }  // ! 'init(i10:)' does not override any member of its superclass | designated initializer for 'Cls_wrongK26_23b' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer? | value of type '_' has no member 'init'
public class Cls_wrongK26_23c { subscript(s3 x0: Cls_wrongK26_23a, s3 x1: Bool?) -> Int { get { fatalError() } set { } } }
public class Cls_wrongK26_23d: Cls_wrongK26_23c { override subscript(s3 x0: Cls_wrongK26_23a, s3 x1: Bool?) -> Int? { get { fatalError() } }; required init!(i40: Cls_wrongK26_23c, i41: Int?) { fatalError() } }  // ! 'subscript(s3:s3:)' does not override any member of its superclass
open class Cls_wrongK26_24a { lazy var l1: () -> Bool = cls_wrong_make(); var s2: (Bool, Int) = cls_wrong_make() }
extension Cls_wrongK26_24a { public static subscript(s3 x0: Bool) -> Bool? { get { fatalError() } } }
class Cls_wrongK26_24b<T>: Cls_wrongK26_24a { override public static subscript(s3 x0: Bool) -> Bool { get { fatalError() } }; func f4() -> Int { fatalError() } }  // ! 'subscript(s3:)' cannot override a declaration from an extension | 'subscript(s3:)' does not override any member of its superclass
class Cls_wrongK26_43a { var s1: Bool = cls_wrong_make(); func f3(_ x0: Bool) throws -> String { fatalError() } }
extension Cls_wrongK26_43a { static var v2: Bool { fatalError() } }
class Cls_wrongK26_43b: Cls_wrongK26_43a { var s1: Bool? { didSet { } }; static func f4() -> Int { fatalError() }; var s5: (Cls_wrongK26_43a) throws -> Cls_wrongK26_43a = cls_wrong_make(); func f6(_ x0: Bool) -> Int { fatalError() } }  // ! overriding declaration requires an 'override' keyword | property 's1' with type 'Swift.Bool?' cannot override a property with type 'Swift.Bool'
class Cls_wrongK26_43c: Cls_wrongK26_43a { override private static var v2: Bool { get { fatalError() } set { } }; var s7: (Cls_wrongK26_43b, Int) = cls_wrong_make(); public subscript(s8 x0: Int) -> (Cls_wrongK26_43a) throws -> Cls_wrongK26_43a { get { fatalError() } set { } }; private var a9: Bool { get { fatalError() } } }  // ! 'v2' cannot override a declaration from an extension | 'v2' does not override any member of its superclass
open class Cls_wrongK26_46a<T> { public class subscript(s1 x0: Int) -> () -> Int { get { fatalError() } set { } } }
open class Cls_wrongK26_46b: Cls_wrongK26_46a<String> { public class subscript(s2 x0: Bool) -> Bool { get { fatalError() } } }
extension Cls_wrongK26_46b { public class subscript(s1 x0: Int) -> () -> Int { get { fatalError() } set { } } }  // ! 'subscript(s1:)' declared in an extension cannot override a member of the superclass
public class Cls_wrongK26_91a<T> {  }
extension Cls_wrongK26_91a { static var v1: () -> T { fatalError() } }
public class Cls_wrongK26_91b: Cls_wrongK26_91a<Int> { override static var v1: () -> Int { fatalError() }; private subscript(s2 x0: Int) -> Cls_wrongK26_91a<Int>? { get { fatalError() } } }  // ! 'v1' cannot override a declaration from an extension | 'v1' does not override any member of its superclass
class Cls_wrongK26_91c<T>: Cls_wrongK26_91b { override class var v1: () -> Int { fatalError() }; override private subscript(s2 x0: Int) -> Cls_wrongK26_91a<Int>? { get { fatalError() } }; private var v3: Cls_wrongK26_91a<Int> { fatalError() }; var s4: Cls_wrongK26_91b { get { fatalError() } set { } } }  // ! 'subscript(s2:)' does not override any member of its superclass | 'v1' overrides a 'static' declaration
public class Cls_wrongK27_65a { init!() throws { self.init() } }  // ! call can throw but is not marked with 'try' | designated initializer for 'Cls_wrongK27_65a' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer?
class Cls_wrongK27_65b: Cls_wrongK27_65a { override init() throws { super.init() }; lazy var l2: String = cls_wrong_make() }  // ! call can throw but is not marked with 'try'
open class Cls_wrongK27_75a { subscript(s1 x0: Int) -> Bool { get { fatalError() } }; public var s2: String = cls_wrong_make(); lazy final var l3: Int = cls_wrong_make() }
class Cls_wrongK27_75b: Cls_wrongK27_75a { override fileprivate subscript(s1 x0: Int) -> Bool { get { fatalError() } }; override public var s2: String { fatalError() }; private func f4(_ x0: Int, _ x1: String) -> Bool { fatalError() } }  // ! cannot override mutable property with read-only property 's2' | overriding 'subscript(s1:)' must be as accessible as the declaration it overrides
class Cls_wrongK27_107a { fileprivate var s1: (Int, Int) = cls_wrong_make(); var s2: Int = cls_wrong_make(); private let l3: (Bool) -> Int = cls_wrong_make() }
open class Cls_wrongK27_107b<T>: Cls_wrongK27_107a { private var l3: (Bool) -> Int? { didSet { } }; let l4: () -> T = cls_wrong_make(); lazy public var l5: () -> Bool = cls_wrong_make() }  // ! class 'Cls_wrongK27_107b' has no initializers | class cannot be declared open because its superclass uses an internal type | superclass 'subclasses.Cls_wrongK27_107a' of open class must be open
open class Cls_wrongK27_116a<T> { required init() throws { self.init() }; class var v2: [Bool] { fatalError() } }  // ! 'required' initializer must be accessible wherever class 'Cls_wrongK27_116a' can be subclassed | call can throw but is not marked with 'try' | designated initializer for 'Cls_wrongK27_116a' cannot delegate (with 'self.init'); did you mean this to be a convenience initializer?
public class Cls_wrongK27_116b { static var a3: Cls_wrongK27_116a<Int> { get throws { fatalError() } } }
open class Cls_wrongK27_116c: Cls_wrongK27_116a<Int> { required init() throws { try super.init() }; lazy var l4: Cls_wrongK27_116a<Int> = cls_wrong_make() }  // ! 'required' initializer must be accessible wherever class 'Cls_wrongK27_116c' can be subclassed
open class Cls_wrongK28_107a { class func f1() -> Int { fatalError() }; func f2(_ x0: @escaping (Int) -> Int, _ x1: @escaping (Bool) throws -> Bool) -> (Bool) -> Int { fatalError() } }
public class Cls_wrongK28_107b: Cls_wrongK28_107a { override class func f1() throws -> Int { fatalError() }; var s3: (Int) -> Int = cls_wrong_make() }  // ! cannot override non-throwing 'f1()' with a throwing one
public class Cls_wrongK28_107c: Cls_wrongK28_107a { var s4: Bool { get { fatalError() } set { } }; private func f5(_ x0: (Bool, Int), _ x1: Cls_wrongK28_107b) throws -> Bool { fatalError() } }
class Cls_wrongK29_39a { private var o1: Int = cls_wrong_make() { willSet { } }; static func f2(_ x0: String, _ x1: Bool?) -> Self? { fatalError() }; lazy var l3: (String, Int) = cls_wrong_make() }
final class Cls_wrongK29_39b<T>: Cls_wrongK29_39a { override var o1: Int { didSet { } }; override static func f2(_ x0: String, _ x1: Bool) throws -> Self? { fatalError() }; var s4: [Bool] { get { fatalError() } set { } }; convenience init(i50: @escaping () -> String) throws { fatalError() } }  // ! 'f2(_:_:)' does not override any member of its superclass | 'o1' does not override any member of its superclass
