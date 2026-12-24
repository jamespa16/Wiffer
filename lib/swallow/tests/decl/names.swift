var $a = 1  // ! cannot declare entity named '$a'; the '$' prefix is reserved for implicitly-synthesized declarations
let $ab: Int = 2  // ! cannot declare entity named '$ab'; the '$' prefix is reserved for implicitly-synthesized declarations
func $c() {}  // ! cannot declare entity named '$c'; the '$' prefix is reserved for implicitly-synthesized declarations
func d($e: Int) {}  // ! cannot declare entity named '$e'; the '$' prefix is reserved for implicitly-synthesized declarations
func e($f g: Int) {}  // ! cannot declare entity named '$f'; the '$' prefix is reserved for implicitly-synthesized declarations
func e2(f $g: Int) {}  // ! cannot declare entity named '$g'; the '$' prefix is reserved for implicitly-synthesized declarations
struct $S {}  // ! cannot declare entity named '$S'; the '$' prefix is reserved for implicitly-synthesized declarations
class $C {}  // ! cannot declare entity named '$C'; the '$' prefix is reserved for implicitly-synthesized declarations
enum $E {}  // ! cannot declare entity named '$E'; the '$' prefix is reserved for implicitly-synthesized declarations
enum E2 { case $x, y }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
protocol $P {}  // ! cannot declare entity named '$P'; the '$' prefix is reserved for implicitly-synthesized declarations
protocol P2 { associatedtype $A }  // ! cannot declare entity named '$A'; the '$' prefix is reserved for implicitly-synthesized declarations
typealias $T = Int  // ! cannot declare entity named '$T'; the '$' prefix is reserved for implicitly-synthesized declarations
struct G<$T> {}  // ! cannot declare entity named '$T'; the '$' prefix is reserved for implicitly-synthesized declarations
struct M { var $m: Int { 1 } }  // ! cannot declare entity named '$m'; the '$' prefix is reserved for implicitly-synthesized declarations
struct M1 { static func $m() {} }  // ! cannot declare entity named '$m'; the '$' prefix is reserved for implicitly-synthesized declarations
struct M2 { subscript($m: Int) -> Int { 1 } }  // ! cannot declare entity named '$m'; the '$' prefix is reserved for implicitly-synthesized declarations
struct M3 { init($m: Int) {} }  // ! cannot declare entity named '$m'; the '$' prefix is reserved for implicitly-synthesized declarations
func l1() { let $x = 1; _ = $x }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
func l2() { for $x in [1] { _ = $x } }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
func l3(_ o: Int?) { if let $x = o { _ = $x } }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
func l4() { func $x() {}; $x() }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
func l5() { $x: while true { break $x } }  // ? cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
func l6() { _ = { ($x: Int) in 1 } }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
func l7() { _ = { [$x = 1] in 1 } }  // ! cannot declare entity named '$x'; the '$' prefix is reserved for implicitly-synthesized declarations
struct Type {}
struct N { struct Type {} }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
struct N1 { struct Protocol {} }  // ! type member must not be named 'Protocol', since it would conflict with the 'foo.Protocol' expression
struct N2 { enum `Type` {} }
struct N3 { typealias Type = Int }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
struct N4 { var `self`: Int { 1 } }
struct N5 { func `init`() {} }
struct N6 { var Type: Int { 1 } }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
enum N7 { case Type }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
enum N8 { case `Type`, `self`, `init` }
enum N9 { case Protocol(Int) }
struct Self {}  // ! keyword 'Self' cannot be used as an identifier here
struct Any {}  // ! invalid redeclaration of '' | keyword 'Any' cannot be used as an identifier here
enum Q { case self }  // ! keyword 'self' cannot be used as an identifier here
enum Q2 { case init }  // ! keyword 'init' cannot be used as an identifier here
struct R { static var `Type`: Int { 1 } }
func operatorless() { let `$` = 1; _ = `$` }
struct R1<Type> {}
struct R2<Protocol> { }
protocol R3 { associatedtype Type }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
protocol R4 { associatedtype `Type` }
struct S1 { func Type() {} }
struct S2 { func Protocol() {} }
extension S2 { static var Type: Int { 1 } }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
enum S3 { case a, Protocol(Int) }
protocol S4 { var Type: Int { get } }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
func s5() { struct Type {}; let Protocol = 1; _ = Protocol }
func s6() { struct K { var Type = 1 } }  // ! type member must not be named 'Type', since it would conflict with the 'foo.Type' expression
