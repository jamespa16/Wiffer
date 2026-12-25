// The typed tree: what the expression checker makes of a body, and what SILGen (SH9)
// lowers. SELF_HOST_ROADMAP.md SH8.
//
// One SwlBody holds a function's body, a variable's initial value or a default
// argument, with everything nested in it except local functions and types, which have
// their own. Its nodes are in one array and refer to each other by index: a node has
// a kind, a type, the source range it came from, a declaration with generic arguments
// where it refers to one, and a list of children.
//
// The same nodes carry a body through the checker:
//   1. made from the syntax tree, with names looked up (swl_expr_make.swift);
//   2. types with variables while the solver works (swl_expr_gen.swift);
//   3. rewritten with the solution (swl_expr_apply.swift): final types, one
//      declaration for each reference, and every implicit conversion, load, default
//      argument and optional injection as a node of its own.
// The kinds marked "before" are gone after step 3. What is left mirrors swiftc's checked
// AST node by node, which is how tools/swallow/oracle compares the two.
//
// What an expression's type is: that of its value; an lvalue (`types.lvalue`) for a
// place that isn't loaded yet, `inout T` for an argument passed by address. A generic
// reference's arguments are in `subs`, a Pack type: the context's parameters, outermost
// first, then the declaration's own; for a protocol's member `Self` first. Conformances
// are not stored: `sema.conformance(of:to:)` gives the one for each requirement of
// `sema.signature(of: decl)`.

public enum SwlNodeKind: UInt8 {
    case error

    // MARK: Expressions
    /// `decl`: the initialiser that makes the value, `subs` its generic arguments;
    /// `text` the token.
    case integerLiteral, floatLiteral, booleanLiteral, nilLiteral
    /// `text`: the decoded contents. `value` 1: a single character, 2: only ASCII.
    case stringLiteral
    /// `#file`, `#line`, ...: `text` its value as a literal of type `type`.
    case magicLiteral
    /// One child, a `tap`. `decl`: `init(stringInterpolation:)`.
    case interpolatedString
    /// `decl`: the variable that the child statements append to; the first child makes it.
    case tap
    /// `decl`, `subs`: a local or global variable, a function, `self`.
    case declRef
    /// Base; `decl`, `subs`: a stored or computed property.
    case memberRef
    /// Base, then arguments; `decl`, `subs`.
    case subscriptRef
    /// The tuple; `value`: which element.
    case tupleElement
    /// The function, then the arguments in the parameters' order: defaultArgument and
    /// varargs nodes stand for what isn't written.
    case call
    /// The same, for an operator.
    case binary, prefixUnary, postfixUnary
    /// A method and its `self`: the function that is left.
    case dotSyntaxCall
    /// An initialiser or enum element and the metatype it makes a value of.
    case constructorRefCall
    /// `self.init` and `super.init`: `decl`, `subs`.
    case otherConstructorRef
    /// Assigns `self` from the initialiser called by the child.
    case rebindSelf
    /// A base whose value isn't used, then the reference.
    case dotSyntaxBaseIgnored
    case superRef
    /// `type` is a metatype.
    case typeRef
    /// The value of a generic parameter `let n: Int`; `subs`: the parameter, or the number
    /// that it is known to be.
    case typeValue
    case tuple
    /// Elements. `decl`: `init(arrayLiteral:)`.
    case array
    /// Keys and values, alternating.
    case dictionary
    /// Statements. `closure` indexes `SwlBody.closures`.
    case closure
    /// An expression evaluated when the function calls it.
    case autoclosure
    case ternary
    /// Place, value.
    case assign
    case discardAssignment
    /// `thrown` of a forceTry: what its expression can throw, or none.
    case tryExpr, forceTry, optionalTry
    case bindOptional, optionalEvaluation, forceValue
    /// `x as T`
    case coerce
    /// `x is T`, `x as! T`, `x as? T`. `value`: SwlCastKind.
    case isCast, forcedCast, conditionalCast
    /// Whether an optional has a value: `x is T` where `x` has more or fewer `?` than `T`,
    /// or is a collection, asks that of an implicit `x as? T`.
    case enumIsCase
    /// `T.self`, `x.self`
    case dotSelf
    /// `type(of: x)`
    case dynamicType
    /// `decl`: whose parameter; `value`: which.
    case defaultArgument
    /// Values for a `T...` parameter; the type is the array.
    case varargs
    case ifExpr, switchExpr
    /// `\A.b[0]?.c`: a node for each component, whose type is what the path gives up to
    /// there. A member's or subscript's is `decl`, a subscript's children are the arguments;
    /// a tuple's element is `value`. A path with `?` ends with a keyPathWrap.
    case keyPath
    case keyPathMember, keyPathSubscript, keyPathTuple, keyPathChain, keyPathForce, keyPathWrap, keyPathSelf
    /// `a[keyPath: k]`: both.
    case keyPathApplication
    /// `consume x`, `copy x`, `borrow x`
    case consume, copy, borrow
    /// `unsafe x`
    case unsafeExpr
    /// `withoutActuallyEscaping(f) { ... }`: the function, then the call of the body, whose
    /// argument is an openedValue that stands for the function as an escaping one.
    case makeTemporarilyEscapable
    /// `repeat e`, `each e`
    case packExpansion, packElement

    // MARK: Implicit conversions
    case load
    /// `&x`, and the implicit one for `mutating` methods and `+=`.
    case inoutRef
    case injectIntoOptional
    /// Another function type with the same representation or a thunk's.
    case functionConversion
    /// What a member of a class gave as `Self` of that class, as the type it was asked of.
    case covariantReturnConversion
    /// The same for a method that gives `Self`, where it isn't called.
    case covariantFunctionConversion
    case metatypeConversion
    /// Any value `as AnyObject`: only in what can't be used in Embedded Swift.
    case bridgeToObjC
    case erasure
    case derivedToBase, archetypeToSuper
    /// A value as the `some P` that it is behind, where that is defined; also in a type
    /// made of it: `(some P)?`.
    case underlyingToOpaque
    case arrayToPointer, stringToPointer, inoutToPointer, pointerToPointer
    case destructureTuple
    /// `[T]` to `[U]` element by element: the collection, then what an element converts to,
    /// of an openedValue that stands for it; of a dictionary a key and a value.
    case collectionUpcast
    case anyHashableErasure
    /// An existential, then the expression that it is open in. In that an openedValue stands
    /// for what is in the existential of the innermost openExistential around it; its type,
    /// `opened`, is its own for each place. It also stands for the first child of a
    /// destructureTuple, element by element, and of a makeTemporarilyEscapable.
    case openExistential, openedValue
    case unreachable

    // MARK: Before the solver only
    /// `text`: the name; `alternatives` has what was found.
    case unresolvedName
    /// Base; `text`: the member.
    case unresolvedDot
    /// `.member`
    case unresolvedMember
    /// The end of a chain of members, calls and subscripts that starts with one.
    case unresolvedChain
    /// `Foo<Int>` where Foo is a function or needs the solver.
    case unresolvedSpecialize
    case paren

    // MARK: Patterns
    /// `decl`: the variable.
    case namedPattern
    case anyPattern
    case tuplePattern
    /// A pattern; `type` as written.
    case typedPattern
    /// `decl`; its payload's pattern, if it has one.
    case enumPattern
    case somePattern
    case boolPattern
    /// `value`: SwlCastKind. Pattern for the result, if any.
    case isPattern
    /// The value to compare with, then the whole comparison `value ~= $match`,
    /// in which `matchVariable` is what is being matched.
    case exprPattern
    case matchVariable

    // MARK: Statements
    case brace
    /// The value of a branch of an `if` or `switch` expression.
    case thenStmt
    /// `return nil` in an initialiser.
    case failStmt
    case returnStmt, throwStmt, breakStmt, continueStmt, fallthroughStmt, yieldStmt, discardStmt
    /// Conditions, body, else. `value`: how many conditions.
    case ifStmt, guardStmt, whileStmt
    /// Body, condition.
    case repeatStmt
    /// Pattern, sequence, `where` (or `none`), body. `loops` has the calls.
    case forStmt
    /// Value, cases.
    case switchStmt
    /// Items, then the body. `value`: how many items.
    case caseClause
    /// Pattern, guard.
    case caseItem
    /// Body, catch clauses. The type is what the body throws, or Never.
    case doStmt
    case deferStmt
    /// Pattern, initial value.
    case bindingDecl
    /// `if let`: pattern, value.
    case bindingCondition
    case availableCondition
    /// A local function or type: `decl`.
    case localDecl
    /// Nothing: a missing `else`, `where` or initial value.
    case none

    var isStatement: Bool { rawValue >= SwlNodeKind.brace.rawValue }
    var isPattern: Bool { rawValue >= SwlNodeKind.namedPattern.rawValue && !isStatement }
}

public struct SwlNodeFlags: OptionSet {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    /// Not written: made by the checker.
    static let implicit = SwlNodeFlags(rawValue: 1)
    /// A stored property used without its accessors, in an initialiser or accessor.
    static let direct = SwlNodeFlags(rawValue: 2)
    /// Through `super`.
    static let viaSuper = SwlNodeFlags(rawValue: 4)
    /// The call can throw `SwlNode.thrown`.
    static let throwing = SwlNodeFlags(rawValue: 8)
    /// `let` in a pattern, as opposed to `var`.
    static let isLet = SwlNodeFlags(rawValue: 16)
    /// The last arguments were trailing closures.
    static let trailing = SwlNodeFlags(rawValue: 32)
    /// A call written `T(...)`, not `T.init(...)`.
    static let shortInit = SwlNodeFlags(rawValue: 64)
    /// A closure with one expression, or a `return` without the keyword.
    static let single = SwlNodeFlags(rawValue: 128)
    /// Its value isn't used and that's fine.
    static let `static` = SwlNodeFlags(rawValue: 256)
    /// The function of a call.
    static let applied = SwlNodeFlags(rawValue: 512)
    /// Written `f(a:b:)`.
    static let compound = SwlNodeFlags(rawValue: 1024)
    /// Already has its final form.
    static let applied2 = SwlNodeFlags(rawValue: 2048)
    /// An `&x` that was written.
    static let explicit = SwlNodeFlags(rawValue: 4096)
    /// What a closure or a branch with one expression gives, without a `return`.
    static let impliedResult = SwlNodeFlags(rawValue: 8192)
    /// `x` of `{ return x }`; with `impliedResult` of `{ x }`, or a branch of such an `if`.
    static let onlyResult = SwlNodeFlags(rawValue: 32768)
    /// What an assignment changes.
    static let assigned = SwlNodeFlags(rawValue: 16384)
}

/// How a cast can be done, for SILGen.
public enum SwlCastKind: Int32 { case unresolved, coercion, value, array, dictionary, set }

public struct SwlNode {
    public internal(set) var kind: SwlNodeKind
    public internal(set) var flags: SwlNodeFlags = []
    public internal(set) var type = SwlType.none
    /// Offsets in the file: of the first token and of the start of the last one.
    public internal(set) var start: Int32
    public internal(set) var end: Int32
    /// Index of a declaration in `sema.decls`, or -1.
    public internal(set) var decl: Int32 = -1
    /// Generic arguments, as a Pack type; `none` without any.
    public internal(set) var subs = SwlType.none
    /// Depends on the kind; an index into `SwlBody.texts` where the kind has a text.
    public internal(set) var value: Int32 = -1
    /// An argument's label, and what a throwing call throws.
    var label = SwlName.empty
    public internal(set) var thrown = SwlType.none
    var first: Int32 = -1
    var next: Int32 = -1
}

/// What a closure's node lacks.
public struct SwlClosure {
    public internal(set) var params: [SwlDecl] = []
    /// Local variables and `self` of the functions around it that it uses.
    public internal(set) var captures: [SwlDecl] = []
    /// The same as it is written: local functions, not what those capture, and variables
    /// of files.
    var uses: [SwlDecl] = []
    /// `[weak x = y]`: the variable and its initial value.
    public internal(set) var captureList: [(decl: SwlDecl, value: Int32)] = []
    var paramTypes: [SwlType] = []
    /// `consuming` and the like, where a type is written.
    var paramFlags: [SwlParamFlags] = []
    var resultType = SwlType.none
    var throwsClause = SwlType.none
    /// Contains `throw` or `try` that nothing inside catches, or says `throws`.
    var canThrow = false
    var hasExplicitThrows = false
    var hasSignature = false
    /// `$0`... : how many are used.
    var anonymous = 0
    var node: Int32 = -1
    /// The closure or -1 that it is directly in.
    var parent: Int32 = -1
}

/// What `for x in s` calls.
public struct SwlLoop {
    public internal(set) var iterator = SwlType.none
    public internal(set) var makeIterator: SwlDecl?
    public internal(set) var makeSubs = SwlType.none
    public internal(set) var next: SwlDecl?
    public internal(set) var nextSubs = SwlType.none
    /// What `next` returns inside the optional.
    public internal(set) var element = SwlType.none
}

public final class SwlBody {
    public let owner: SwlDecl
    public let file: Int32
    public internal(set) var nodes: [SwlNode] = []
    public internal(set) var texts: [String] = []
    public internal(set) var closures: [SwlClosure] = []
    /// Where a call with trailing closures would end without them; only until it is checked.
    var argumentEnds: [Int32: Int32] = [:]
    public internal(set) var loops: [SwlLoop] = []
    /// What an unresolved name can be.
    var alternatives: [[SwlDecl]] = []
    public internal(set) var root: Int32 = -1
    /// Bodies of local functions, of their default arguments, and of the members of local
    /// types.
    public internal(set) var nested: [SwlBody] = []
    /// Of a default argument: which parameter of `owner` it is for.
    public internal(set) var parameter: Int32 = -1
    /// Where the name of a member with labels starts, `init(side:)`; a cast's `as` or `is`.
    var nameStarts: [Int32: Int32] = [:]
    /// A local function's: what it uses of the functions around it.
    public internal(set) var captures: [SwlDecl] = []
    var uses: [SwlDecl] = []
    /// `self` and the parameters that have a name, `newValue` included, as the body has them.
    public internal(set) var selfDecl: SwlDecl?
    public internal(set) var params: [SwlDecl] = []
    public internal(set) var hasErrors = false
    /// A body with more nodes than this is an error.
    static let maxNodes = 4_000_000

    init(owner: SwlDecl, file: Int32) { self.owner = owner; self.file = file }

    func add(_ kind: SwlNodeKind, _ range: SwlRange, _ children: [Int32] = [], _ flags: SwlNodeFlags = []) -> Int32 {
        let id = Int32(nodes.count)
        nodes.append(SwlNode(kind: kind, flags: flags, start: Int32(range.start), end: Int32(range.end)))
        setChildren(id, children)
        return id
    }
    func add(_ kind: SwlNodeKind, at other: Int32, _ children: [Int32] = [], type: SwlType = .none, _ flags: SwlNodeFlags = .implicit) -> Int32 {
        let id = add(kind, SwlRange(Int(nodes[Int(other)].start), Int(nodes[Int(other)].end)), children, flags)
        nodes[Int(id)].type = type
        return id
    }
    func setChildren(_ id: Int32, _ children: [Int32]) {
        nodes[Int(id)].first = children.first ?? -1
        for (i, c) in children.enumerated() { nodes[Int(c)].next = i + 1 < children.count ? children[i + 1] : -1 }
    }
    public func children(_ id: Int32) -> [Int32] {
        var out: [Int32] = []
        var at = nodes[Int(id)].first
        while at >= 0 { out.append(at); at = nodes[Int(at)].next }
        return out
    }
    func child(_ id: Int32, _ index: Int) -> Int32 {
        var at = nodes[Int(id)].first, i = index
        while i > 0, at >= 0 { at = nodes[Int(at)].next; i -= 1 }
        return at
    }

    /// Puts a new node in the place of `id`, whose only child is what was there. The
    /// place keeps its number; what was there gets a new one, which is returned.
    @discardableResult
    func wrap(_ id: Int32, _ kind: SwlNodeKind, _ type: SwlType) -> Int32 {
        let inner = Int32(nodes.count)
        var old = nodes[Int(id)]
        let next = old.next
        let label = old.label
        old.next = -1
        old.label = .empty
        nodes.append(old)
        if old.kind == .closure { closures[Int(old.value)].node = inner }
        if let end = argumentEnds.removeValue(forKey: id) { argumentEnds[inner] = end }
        var new = SwlNode(kind: kind, flags: .implicit, start: old.start, end: old.end)
        new.type = type
        new.first = inner
        new.next = next
        new.label = label
        nodes[Int(id)] = new
        return inner
    }
    /// Takes the node of `other` for `id`: the place keeps its number and neighbours.
    func replace(_ id: Int32, with other: Int32) {
        let next = nodes[Int(id)].next, label = nodes[Int(id)].label
        nodes[Int(id)] = nodes[Int(other)]
        nodes[Int(id)].next = next
        nodes[Int(id)].label = label
        if nodes[Int(id)].kind == .closure { closures[Int(nodes[Int(id)].value)].node = id }
    }

    func text(_ string: String) -> Int32 { texts.append(string); return Int32(texts.count - 1) }
    subscript(id: Int32) -> SwlNode {
        get { nodes[Int(id)] }
        _modify { yield &nodes[Int(id)] }
    }
}
