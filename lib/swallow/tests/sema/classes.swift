// Random classes that override, conform and inherit initialisers (tools/swallow/oracle/declare.py).
func make<X>() -> X { fatalError() }
class K3_13a { lazy var l1: String = make() }
class K3_13b: K3_13a { override var l1: String { didSet { } }; class func f2(_ x0: String?) -> Int { fatalError() }; subscript(s3 x0: Bool) -> Bool { get { fatalError() } set { } }; private var s4: (Bool, Int) = make() }
class K3_13c<T>: K3_13b { override subscript(s3 x0: Bool) -> Bool { get { fatalError() } set { } }; var s5: Bool { get { fatalError() } set { } }; lazy private var l6: Bool? = make(); var a7: Bool { get { fatalError() } } }
class K3_80a { var s1: Bool { get { fatalError() } set { } } }
class K3_80b<T>: K3_80a { override var s1: Bool { get { fatalError() } set { } } }
extension K3_80b { static var v2: () -> Int { fatalError() } }
class K3_80c: K3_80b<String> { override var s1: Bool { get { fatalError() } set { } }; class var a3: (Bool, Int) { get { fatalError() } } }
class K3_80d: K3_80b<Int> { final class func f5(_ x0: (Int, Int)) -> String { fatalError() } }
extension K3_80d { static func f4(_ x0: K3_80b<Int>?, _ x1: String) throws -> (K3_80b<Int>) -> Int { fatalError() } }
public class K3_118a { static func f1() -> [String] { fatalError() }; var s2: Int = make(); subscript(s3 x0: Bool, s3 x1: (Int) throws -> Int) -> String { get { fatalError() } set { } } }
class K3_118b: K3_118a { override var s2: Int { didSet { } }; final func f4(_ x0: String) -> (String) throws -> String { fatalError() } }
public class K4_34a { var s1: () -> Int { get { fatalError() } set { } }; fileprivate var o2: Int = make() { didSet { } }; init(i30: @escaping () -> Int) { fatalError() } }
class K4_34b: K4_34a { override init(i30: @escaping () -> Int) { super.init(i30: make()) }; fileprivate let l4: String = make() }
public class K4_37a { public class var v1: [Bool] { fatalError() } }
class K4_37b: K4_37a { override public class var v1: [Bool] { get { fatalError() } }; public class var s2: Int { get { fatalError() } set { } }; func f3() -> Int { fatalError() } }
class K4_111a { init(i10: (Bool, Int)) throws { fatalError() } }
class K4_111b: K4_111a { var a2: () -> Bool { get { fatalError() } } }
class K4_111c: K4_111b { override init(i10: (Bool, Int)) throws { try super.init(i10: make()) }; override var a2: () -> Bool { fatalError() }; func f3(_ x0: Int?) -> K4_111b { fatalError() }; class var v4: (K4_111b, Int) { fatalError() } }
class K5_19a { fileprivate class func f1(_ x0: @escaping (Bool) throws -> Bool) -> (Int) -> Int { fatalError() }; class var a2: String { get { fatalError() } } }
final class K5_19b: K5_19a { override fileprivate class func f1(_ x0: @escaping (Bool) throws -> Bool) -> (Int) -> Int { fatalError() }; var s3: String = make(); fileprivate func f4(_ x0: @escaping (String) throws -> String) -> Bool? { fatalError() } }
open class K5_19c { var v5: K5_19b { fatalError() } }
public class K5_19d: K5_19c { override var v5: K5_19b { fatalError() }; init(i60: Int) { super.init() }; fileprivate subscript(s7 x0: K5_19b?, s7 x1: (K5_19a) -> Int) -> K5_19c { get { fatalError() } }; required init(i80: @escaping (Int) throws -> Int) { fatalError() } }
public class K5_45a { public func f1(_ x0: @escaping () -> String, _ x1: Int) -> String { fatalError() }; fileprivate static subscript(s2 x0: Bool?) -> String { get { fatalError() } }; var s3: Int? = make() }
class K5_45b: K5_45a { override public func f1(_ x0: @escaping () -> String, _ x1: Int) -> String { fatalError() }; public var a4: (K5_45a) -> Int { get throws { fatalError() } } }
class K5_65a { func f1(_ x0: Int, _ x1: @escaping () -> Bool) throws -> Self { fatalError() }; final var v2: [String] { fatalError() }; lazy var l3: (String) -> Int = make() }
class K5_65b: K5_65a { override func f1(_ x0: Int, _ x1: @escaping () -> Bool) throws -> Self { fatalError() }; class subscript(s4 x0: (K5_65a) throws -> K5_65a) -> Bool { get { fatalError() } set { } } }
class K5_99a { var v1: () -> String { fatalError() }; class func f2(_ x0: @escaping (Int) -> Int) -> Self { fatalError() }; func f3(_ x0: Bool, _ x1: @escaping (Bool) -> Int) -> String { fatalError() } }
class K5_99b: K5_99a { override var v1: () -> String { get { fatalError() } }; override class func f2(_ x0: @escaping (Int) -> Int) -> Self { fatalError() }; var a4: Int? { get { fatalError() } } }
class K5_110a { var o1: (String, Int) = make() { didSet { } } }
class K5_110b<T>: K5_110a { static var a2: Int { get throws { fatalError() } } }
class K5_110c: K5_110a { override var o1: (String, Int) { didSet { } }; var s3: K5_110b<Int> = make() }
open class K6_1a { func f1(_ x0: @escaping () -> String) throws -> [Int] { fatalError() } }
public class K6_1b: K6_1a { override func f1(_ x0: @escaping () -> String) throws -> [Int] { fatalError() }; lazy fileprivate var l2: (Int, Int) = make(); subscript(s3 x0: Int?, s3 x1: Bool?) -> () -> String { get { fatalError() } set { } }; init(i40: Bool?) { fatalError() } }
class K6_31a { fileprivate var s1: () -> Int = make() }
class K6_31b: K6_31a { override fileprivate var s1: () -> Int { get { fatalError() } set { } }; var o2: K6_31a = make() { didSet { } }; func f3(_ x0: String?, _ x1: Int) -> (K6_31a) throws -> K6_31a { fatalError() } }
open class K6_105a<T> { subscript(s1 x0: Int) -> Int { get { fatalError() } } }
open class K6_105b<T>: K6_105a<String> { override subscript(s1 x0: Int) -> Int { get { fatalError() } }; private var s2: Int { get { fatalError() } set { } }; public subscript(s3 x0: Int) -> K6_105a<Int> { get { fatalError() } }; static subscript(s4 x0: (T) throws -> T, s4 x1: Bool?) -> () -> Int { get { fatalError() } set { } } }
class K6_105c<T>: K6_105a<T> { var s5: T = make(); class func f6(_ x0: String?) throws -> T? { fatalError() } }
open class K7_47a { fileprivate var v1: Bool { fatalError() }; public class func f2(_ x0: @escaping (Int) throws -> Int, _ x1: Int) -> (Int) throws -> Int { fatalError() }; var o3: Int? = make() { willSet { } } }
public class K7_47b<T>: K7_47a { override fileprivate var v1: Bool { fatalError() }; static func f4() -> Int { fatalError() } }
open class K7_91a { static func f1() throws -> () -> String { fatalError() }; class func f2(_ x0: @escaping (Bool) -> Int, _ x1: Int?) throws -> Self { fatalError() } }
open class K7_91b: K7_91a { override class func f2(_ x0: @escaping (Bool) -> Int, _ x1: Int?) throws -> Self { fatalError() }; var s4: Int = make(); init(i50: @escaping (K7_91a) throws -> K7_91a) { fatalError() } }
extension K7_91b { var s3: K7_91a { get { fatalError() } set { } } }
open class K7_91c: K7_91a { private func f6(_ x0: (Int, Int)) -> Bool? { fatalError() } }
open class K7_96a<T> { var s1: Int = make(); private func f2() -> Bool { fatalError() }; convenience init(i30: (T, Int)) throws { fatalError() } }
final class K7_96b<T>: K7_96a<[T]> { override var s1: Int { get { fatalError() } set { } }; class var s4: Bool { get { fatalError() } set { } }; subscript(s5 x0: [Bool]) -> T? { get { fatalError() } set { } } }
open class K8_6a { func f1(_ x0: @escaping () -> String, _ x1: Int) -> [Int] { fatalError() }; lazy var l2: (Bool) throws -> Bool = make() }
class K8_6b<T>: K8_6a { override var l2: (Bool) throws -> Bool { didSet { } }; lazy final var l3: [Int] = make(); convenience init(i40: @escaping (T) throws -> T) throws { fatalError() } }
open class K8_21a { private var v1: Int { fatalError() }; public func f2(_ x0: Bool?) throws -> Int { fatalError() } }
class K8_21b<T>: K8_21a { override public func f2(_ x0: Bool?) throws -> Int { fatalError() }; fileprivate subscript(s3 x0: Bool?) -> () -> T { get { fatalError() } set { } }; func f4(_ x0: @escaping (T) -> Int) -> String { fatalError() }; lazy var l5: (Int) -> Int = make() }
class K8_21c: K8_21a { override public func f2(_ x0: Bool?) throws -> Int { fatalError() }; let l6: K8_21a = make() }
open class K8_22a<T> { func f1(_ x0: Int) throws -> (String) -> Int { fatalError() } }
class K8_22b: K8_22a<String> { override func f1(_ x0: Int) throws -> (String) -> Int { fatalError() }; public subscript(s2 x0: Int?) -> Int { get { fatalError() } set { } } }
final class K8_22c<T>: K8_22b { fileprivate class func f3(_ x0: @escaping () -> T) throws -> [String] { fatalError() }; private func f4(_ x0: String, _ x1: T) throws -> (T, Int) { fatalError() }; private static var s5: (String) throws -> String { get { fatalError() } set { } } }
class K8_22d<T>: K8_22a<Int> { override func f1(_ x0: Int) throws -> (String) -> Int { fatalError() }; private static var a6: [K8_22c<Int>] { get { fatalError() } } }
open class K8_85a { var s1: Bool = make(); var o2: Bool? = make() { didSet { } }; func f3(_ x0: @escaping (Bool) throws -> Bool) -> Int? { fatalError() } }
final class K8_85b: K8_85a { override var s1: Bool { get { fatalError() } set { } }; override var o2: Bool? { get { fatalError() } set { } }; static var a4: (Bool, Int) { get { fatalError() } }; final class var a5: Int { get { fatalError() } } }
public class K8_103a { class var a1: Int { get { fatalError() } } }
public class K8_103b: K8_103a { override class var a1: Int { fatalError() }; var s2: (Int, Int) = make() }
public class K8_103c: K8_103a { override class var a1: Int { fatalError() }; lazy fileprivate var l3: (Int) -> Int = make() }
public class K9_12a { subscript(s1 x0: Int) -> (Int, Int) { get { fatalError() } } }
public class K9_12b<T>: K9_12a { override subscript(s1 x0: Int) -> (Int, Int) { get { fatalError() } }; final var v2: (String) throws -> String { fatalError() }; var s3: (T) -> Int { get { fatalError() } set { } }; final func f4(_ x0: @escaping (Int) -> Int) -> () -> T { fatalError() } }
class K9_12c: K9_12a { lazy var l5: (Int) throws -> Int = make() }
public class K9_23a { public func f1() -> Int? { fatalError() }; let l2: Bool = make() }
class K9_23b: K9_23a { override public func f1() -> Int? { fatalError() }; init!(i30: Bool) throws { super.init() } }
open class K9_23c { lazy var l4: [Int] = make() }
class K9_26a { final var s1: () -> Bool = make(); func f2() throws -> String? { fatalError() }; var a3: Int { get throws { fatalError() } } }
public class K9_26b { class var s4: Int { get { fatalError() } set { } } }
class K9_26c: K9_26b { override class var s4: Int { didSet { } }; let l5: String = make() }
open class K9_36a { subscript(s1 x0: (String) throws -> String) -> (Int, Int) { get { fatalError() } set { } } }
open class K9_36b: K9_36a { convenience init(i20: @escaping (String) throws -> String, i21: Bool) { fatalError() }; subscript(s3 x0: Bool?) -> Int { get { fatalError() } set { } } }
final class K9_36c: K9_36b { override subscript(s3 x0: Bool?) -> Int { get { fatalError() } set { } }; fileprivate var v4: Int? { fatalError() }; func f5() -> (Int) -> Int { fatalError() } }
class K9_79a { fileprivate func f1(_ x0: Int, _ x1: Bool) -> Int? { fatalError() } }
class K9_79b: K9_79a { override fileprivate func f1(_ x0: Int, _ x1: Bool) -> Int? { fatalError() }; var v2: Int { fatalError() }; lazy var l3: (Int, Int) = make() }
class K9_96a { var o1: (Int, Int) = make() { didSet { } } }
class K9_96b<T>: K9_96a { override final var o1: (Int, Int) { get { fatalError() } set { } }; init!(i20: String, i21: Int) { super.init() }; required init(i30: (Bool, Int)) { fatalError() } }
open class K11_9a { class subscript(s1 x0: Int) -> Int? { get { fatalError() } }; lazy public var l2: Bool = make() }
class K11_9b: K11_9a { override class subscript(s1 x0: Int) -> Int? { get { fatalError() } }; required init!(i30: Bool?) { fatalError() }; public var s4: Bool = make() }
class K11_17a { class func f1(_ x0: Bool?) throws -> Int { fatalError() } }
class K11_17b: K11_17a { override class func f1(_ x0: Bool?) throws -> Int { fatalError() }; private func f2(_ x0: @escaping (K11_17a) -> Int, _ x1: @escaping () -> Int) -> (String, Int) { fatalError() } }
open class K11_78a { lazy public var l1: (Bool) throws -> Bool = make() }
open class K11_78b<T>: K11_78a { override public var l1: (Bool) throws -> Bool { get { fatalError() } set { } }; func f2(_ x0: Bool) throws -> (K11_78a) -> Int { fatalError() }; public var s3: () -> T { get { fatalError() } set { } } }
final class K11_78c: K11_78a { override public var l1: (Bool) throws -> Bool { didSet { } }; private let l4: (Int) -> Int = make() }
public class K11_85a<T> { var s1: (Int, Int) = make() }
class K11_85b<T>: K11_85a<String> { override var s1: (Int, Int) { get { fatalError() } set { } }; static var a2: (T) throws -> T { get throws { fatalError() } }; init(i30: @escaping (T) -> Int, i31: K11_85a<Int>?) { fatalError() }; var s4: Bool? = make() }
class K11_116a { var v1: () -> Bool { fatalError() }; func f2() -> () -> Int { fatalError() } }
class K11_116b: K11_116a { static var v3: Int { fatalError() } }
class K11_116c: K11_116a { override var v1: () -> Bool { fatalError() }; static func f4() -> String? { fatalError() } }
class K13_3a { public func f1() -> () -> Int { fatalError() } }
extension K13_3a { var a2: (String) throws -> String { get throws { fatalError() } } }
class K13_3b: K13_3a { override public final func f1() -> () -> Int { fatalError() }; public var s3: String = make(); let l4: Bool = make() }
class K13_3c<T>: K13_3a { override public func f1() -> () -> Int { fatalError() }; final subscript(s5 x0: Bool?) -> (Int, Int) { get { fatalError() } }; var o6: (K13_3b) throws -> K13_3b = make() { didSet { } }; lazy var l7: K13_3a = make() }
class K13_28a<T> { var v1: (T, Int) { fatalError() } }
class K13_28b: K13_28a<Int> { override var v1: (Int, Int) { fatalError() }; var v2: Int { fatalError() }; lazy var l3: () -> K13_28a<Int> = make() }
extension K13_28b { private var a4: String { get throws { fatalError() } } }
open class K14_60a { fileprivate var v1: Int { fatalError() } }
final class K14_60b: K14_60a { override fileprivate var v1: Int { get { fatalError() } set { } }; class func f2(_ x0: K14_60a?) -> Bool? { fatalError() }; var o3: Bool = make() { willSet { } } }
public class K14_62a<T> { var s1: T? { get { fatalError() } set { } }; private static func f2(_ x0: T?) -> () -> T { fatalError() } }
class K14_62b: K14_62a<Int> { override var s1: Int? { get { fatalError() } set { } }; private init(i30: Bool, i31: @escaping (String) throws -> String) { fatalError() } }
open class K14_89a { var s1: Int = make(); var s2: (Int) -> Int = make(); func f3(_ x0: Bool) throws -> Self? { fatalError() } }
public class K14_89b: K14_89a { override var s1: Int { get { fatalError() } set { } }; public static func f4(_ x0: K14_89a, _ x1: String?) -> Bool { fatalError() } }
open class K14_115a { public var a1: Bool { get throws { fatalError() } }; lazy var l2: Int = make() }
class K14_115b: K14_115a { override public var a1: Bool { get { fatalError() } set { } }; func f3(_ x0: @escaping (K14_115a) throws -> K14_115a, _ x1: K14_115a) throws -> Int { fatalError() } }
public class K15_8a<T> { func f1(_ x0: [T], _ x1: Int) -> (Bool, Int) { fatalError() }; var s2: [Bool] = make() }
class K15_8b: K15_8a<Int> { override func f1(_ x0: [Int], _ x1: Int) -> (Bool, Int) { fatalError() } }
extension K15_8b { private subscript(s3 x0: (Int) throws -> Int, s3 x1: (K15_8a<Int>, Int)) -> Int { get { fatalError() } } }
public class K15_8c: K15_8a<String> { required init(i40: K15_8a<Int>?) { fatalError() }; fileprivate func f5(_ x0: String?) -> Int? { fatalError() } }
class K15_41a { subscript(s1 x0: (String) throws -> String) -> Int { get { fatalError() } } }
class K15_41b<T>: K15_41a { override subscript(s1 x0: (String) throws -> String) -> Int { get { fatalError() } }; func f2(_ x0: [T]) throws -> Int { fatalError() }; private func f3() -> Self? { fatalError() } }
class K15_68a { func f1(_ x0: Int) -> (Bool) throws -> Bool { fatalError() }; final var s2: Int = make() }
class K15_68b<T>: K15_68a { lazy private var l3: () -> K15_68a = make(); static func f4(_ x0: T) -> Self? { fatalError() } }
public class K15_68c { init!(i50: String) { fatalError() }; var s6: [K15_68b<Int>] { get { fatalError() } set { } } }
class K15_68d: K15_68c { override init!(i50: String) { super.init(i50: make()) }; override var s6: [K15_68b<Int>] { get { fatalError() } set { } }; private static func f7(_ x0: Bool, _ x1: [K15_68a]) -> (Int, Int) { fatalError() }; lazy var l8: () -> String = make(); final var s9: K15_68b<Int> = make() }
open class K17_10a { final class func f1(_ x0: @escaping () -> String) throws -> Self? { fatalError() }; public func f2() -> String { fatalError() } }
public class K17_10b: K17_10a { override public func f2() -> String { fatalError() }; let l3: Int = make(); private var s4: [String] = make() }
final class K17_10c: K17_10a { final let l5: (String) -> Int = make() }
class K17_10d<T>: K17_10b { override public func f2() -> String { fatalError() }; final subscript(s6 x0: Int) -> K17_10a { get { fatalError() } } }
extension K17_10d { var a7: (T, Int) { get throws { fatalError() } } }
open class K17_42a<T> { class func f1(_ x0: Int?) -> T? { fatalError() } }
class K17_42b: K17_42a<Int> { func f2(_ x0: @escaping (Int) throws -> Int) -> Int { fatalError() } }
final class K17_42c: K17_42a<Int> { override class func f1(_ x0: Int?) -> Int? { fatalError() }; var v3: K17_42a<Int> { fatalError() } }
public class K17_47a { public class func f1(_ x0: Bool) -> Bool { fatalError() } }
class K17_47b: K17_47a { override public class func f1(_ x0: Bool) -> Bool { fatalError() }; public var v2: Bool? { fatalError() }; fileprivate static func f3(_ x0: Int) -> () -> Bool { fatalError() } }
class K17_65a { var a1: (Bool) -> Int { get throws { fatalError() } } }
class K17_65b: K17_65a { override var a1: (Bool) -> Int { get { fatalError() } set { } }; private var s2: () -> Bool = make(); var s3: (Bool) -> Int = make(); func f4(_ x0: @escaping (Bool) -> Int) -> Int { fatalError() } }
class K17_79a<T> { var o1: (Bool) throws -> Bool = make() { didSet { } } }
final class K17_79b: K17_79a<String> { override var o1: (Bool) throws -> Bool { get { fatalError() } set { } } }
extension K17_79b { func f2(_ x0: Int) throws -> Self? { fatalError() } }
open class K17_96a { init?(i10: (Int, Int)) throws { fatalError() } }
final class K17_96b: K17_96a { override fileprivate init(i10: (Int, Int)) throws { try super.init(i10: make())! }; final var s2: String = make() }
class K17_96c: K17_96a { lazy final var l3: Bool? = make(); public var o4: K17_96a = make() { didSet { } }; private var s5: () -> K17_96b = make() }
open class K18_12a { public var o1: String? = make() { willSet { } }; static var s2: (String, Int) { get { fatalError() } set { } } }
class K18_12b: K18_12a { override public var o1: String? { didSet { } }; func f3(_ x0: Int, _ x1: K18_12a) -> () -> Int { fatalError() }; private var o4: Bool = make() { didSet { } } }
class K18_60a<T> { func f1() -> [Bool] { fatalError() } }
class K18_60b<T>: K18_60a<T> { override func f1() -> [Bool] { fatalError() }; var v2: Bool { fatalError() }; func f3() throws -> [Int] { fatalError() }; fileprivate subscript(s4 x0: (String) -> Int) -> T { get { fatalError() } } }
open class K18_63a { var s1: Int = make() }
open class K18_63b: K18_63a { override public var s1: Int { get { fatalError() } set { } }; lazy private var l2: String = make() }
open class K18_63c<T>: K18_63b { override public var s1: Int { didSet { } }; var s3: (Int, Int) = make() }
class K18_92a { func f1(_ x0: Int) throws -> (Bool, Int) { fatalError() } }
final class K18_92b: K18_92a { override func f1(_ x0: Int) throws -> (Bool, Int) { fatalError() } }
extension K18_92b { final var a2: String { get throws { fatalError() } } }
class K18_105a { fileprivate func f1(_ x0: Bool, _ x1: String?) -> Bool? { fatalError() } }
class K18_105b: K18_105a {  }
extension K18_105b { func f2(_ x0: @escaping (Bool) -> Int) -> Bool { fatalError() } }
class K18_105c: K18_105a { override fileprivate final func f1(_ x0: Bool, _ x1: String?) -> Bool? { fatalError() }; class func f3(_ x0: @escaping (Bool) -> Int) -> Bool { fatalError() } }
class K20_12a { var s1: [Int] = make(); subscript(s2 x0: [Bool]) -> () -> Int { get { fatalError() } }; subscript(s3 x0: (String, Int)) -> [Int] { get { fatalError() } } }
class K20_12b<T>: K20_12a { override subscript(s3 x0: (String, Int)) -> [Int] { get { fatalError() } }; var s4: String { get { fatalError() } set { } } }
open class K20_13a { var o1: (Int) -> Int = make() { didSet { } } }
class K20_13b<T>: K20_13a { convenience init(i20: @escaping (T) -> Int) throws { fatalError() } }
class K20_13c<T>: K20_13a { override var o1: (Int) -> Int { didSet { } }; static func f3() throws -> K20_13a { fatalError() }; fileprivate subscript(s4 x0: Int) -> T { get { fatalError() } }; init(i50: T?, i51: (T, Int)) { fatalError() } }
class K20_25a { var s1: String = make(); var s2: (Int) -> Int = make() }
class K20_25b: K20_25a { override var s1: String { get { fatalError() } set { } }; var v3: Int? { fatalError() }; lazy final var l4: Int? = make() }
final class K20_25c<T>: K20_25a { public var s5: String = make() }
open class K20_38a<T> { var s1: (Int) throws -> Int = make() }
class K20_38b: K20_38a<Int> { override var s1: (Int) throws -> Int { get { fatalError() } set { } }; required init(i20: String) { super.init() } }
extension K20_38b { static func f3(_ x0: Int, _ x1: K20_38a<Int>) -> String { fatalError() } }
public class K20_103a { class func f1(_ x0: Int?, _ x1: @escaping () -> Int) -> Bool { fatalError() }; private var o2: String? = make() { didSet { } }; subscript(s3 x0: String?, s3 x1: Int?) -> String? { get { fatalError() } } }
final class K20_103b<T>: K20_103a { override subscript(s3 x0: String?, s3 x1: Int?) -> String? { get { fatalError() } }; func f4(_ x0: T?) -> () -> Int { fatalError() } }
class K21_0a { subscript(s2 x0: Int) -> Int { get { fatalError() } set { } }; fileprivate class subscript(s3 x0: () -> Int) -> [Int] { get { fatalError() } set { } } }
extension K21_0a { convenience init(i10: Bool) { self.init() } }
class K21_0b: K21_0a { override subscript(s2 x0: Int) -> Int { get { fatalError() } set { } }; override fileprivate class subscript(s3 x0: () -> Int) -> [Int] { get { fatalError() } set { } }; final func f4(_ x0: [K21_0a], _ x1: Int) throws -> Int? { fatalError() } }
class K21_15a { func f1() throws -> String { fatalError() } }
class K21_15b<T>: K21_15a { private let l2: [Int] = make() }
class K21_15c: K21_15b<String> { override func f1() throws -> String { fatalError() }; lazy var l3: String = make(); func f4(_ x0: @escaping (Int) -> Int) -> K21_15a { fatalError() } }
class K21_21a { public static func f1(_ x0: Int) throws -> Int { fatalError() }; init?(i20: String, i21: Int) { fatalError() } }
final class K21_21b: K21_21a { override init?(i20: String, i21: Int) { fatalError() }; private var s3: [String] = make(); var s4: (String) throws -> String { get { fatalError() } set { } }; fileprivate var o5: Int = make() { willSet { } } }
public class K21_31a<T> { init?(i10: @escaping () -> T) throws { fatalError() }; init!(i20: String, i21: T?) { fatalError() }; var s3: (String) throws -> String = make() }
class K21_31b: K21_31a<Int> { override init?(i10: @escaping () -> Int) throws { try super.init(i10: make()) }; private subscript(s5 x0: () -> K21_31a<Int>) -> (K21_31a<Int>, Int) { get { fatalError() } } }
extension K21_31b { private var v4: () -> K21_31a<Int> { fatalError() } }
class K21_31c<T> { func f6() -> (T, Int) { fatalError() } }
open class K21_53a { class var a1: (Int) -> Int { get { fatalError() } }; fileprivate let l2: Int = make(); fileprivate var s3: String = make() }
open class K21_53b: K21_53a { override fileprivate var s3: String { get { fatalError() } set { } }; private func f4(_ x0: Int) -> String { fatalError() } }
class K21_85a { class subscript(s1 x0: (Int, Int)) -> (Int) -> Int { get { fatalError() } } }
final class K21_85b: K21_85a { override class subscript(s1 x0: (Int, Int)) -> (Int) -> Int { get { fatalError() } }; static func f2(_ x0: (Bool, Int), _ x1: [String]) -> String { fatalError() } }
class K21_89a<T> { subscript(s1 x0: Int) -> (T, Int) { get { fatalError() } }; class var s2: () -> Int { get { fatalError() } set { } } }
final class K21_89b<T>: K21_89a<String> { override subscript(s1 x0: Int) -> (String, Int) { get { fatalError() } }; init?(i30: @escaping (Int) throws -> Int) { fatalError() } }
public class K21_95a { func f1(_ x0: String?) throws -> (String) -> Int { fatalError() }; private func f2() -> (Int) throws -> Int { fatalError() } }
final class K21_95b: K21_95a { override func f1(_ x0: String?) throws -> (String) -> Int { fatalError() }; var o4: () -> Bool = make() { didSet { } }; var s5: () -> K21_95a = make() }
extension K21_95b { var a3: () -> Bool { get { fatalError() } } }
class K21_95c<T>: K21_95a { override func f1(_ x0: String?) throws -> (String) -> Int { fatalError() }; class func f6() -> Self { fatalError() } }
public class K21_111a { var o1: Int? = make() { didSet { } }; var o2: String = make() { willSet { } } }
public class K21_111b: K21_111a { final let l3: String? = make() }
class K21_111c: K21_111a { override var o1: Int? { didSet { } }; var s4: Int = make(); fileprivate var v5: Int { fatalError() }; static var a6: K21_111b { get throws { fatalError() } } }
open class K24_12a { private var s1: (String) -> Int = make(); public var a2: Int { get { fatalError() } }; func f3(_ x0: [Bool]) throws -> () -> Int { fatalError() } }
class K24_12b: K24_12a { override func f3(_ x0: [Bool]) throws -> () -> Int { fatalError() }; func f4(_ x0: Int, _ x1: [String]) -> [Int] { fatalError() }; func f5(_ x0: K24_12a) throws -> Self { fatalError() } }
class K24_13a { fileprivate func f1() -> Int { fatalError() }; lazy var l3: (Int) throws -> Int = make() }
extension K24_13a { final var a2: [Int] { get throws { fatalError() } } }
class K24_13b: K24_13a { override var l3: (Int) throws -> Int { get { fatalError() } set { } }; fileprivate var v4: Int { fatalError() } }
public class K24_18a { var o1: Bool = make() { didSet { } } }
public class K24_18b<T>: K24_18a { override var o1: Bool { didSet { } }; final class var v2: Bool { fatalError() } }
public class K24_18c<T>: K24_18b<String> { override var o1: Bool { get { fatalError() } set { } }; final var s3: Int { get { fatalError() } set { } } }
