// The expression checker (SELF_HOST_ROADMAP.md SH8): types, overloads and conversions of
// everything inside bodies. On top of the declaration checker (swl_sema.swift).
//
//   if let body = sema.checkBody(of: function) { ... body.nodes ... }   // swl_expr_tree.swift
//
// One SwlExprChecker does one body: a function's, an accessor's, or a variable's initial
// value or default argument. It goes through the statements in order
// (swl_stmt_check.swift); each expression that Swift checks as a unit becomes a system of
// constraints, is solved, and its nodes are rewritten with the answer before the next one
// is looked at. The solver's state is dropped with the checker, and the variables' numbers
// are used again for each expression, so the table of types doesn't grow with them.
//
// # The solver
//
// It is a port of the behaviour of Swift's own constraint solver, lib/Sema of
// github.com/swiftlang/swift at 2b0c27dbdd76ed8b7b5b82bc52980f13bcb8a85d (Apache 2.0 with
// the Runtime Library Exception), which was read for it: which overload wins is defined
// by nothing else. Where each part comes from:
//
//   swl_expr_make.swift      PreCheckTarget: names, literals, types written as expressions
//   swl_expr_gen.swift       CSGen: constraints from expressions
//   swl_expr_system.swift    ConstraintSystem, CSTrail: variables, scopes, undoing
//   swl_expr_match.swift     CSSimplify: how two types relate; conversions
//   swl_expr_call.swift      CSSimplify: matching arguments, applying functions
//   swl_expr_member.swift    CSSimplify, TypeOfReference: members, opening generics
//   swl_expr_bind.swift      CSBindings, BindingProducer, Subtyping: what a variable can be
//   swl_expr_choose.swift    CSOptimizer: which overload set to try first
//   swl_expr_solve.swift     CSStep, CSSolver: the search
//   swl_expr_rank.swift      CSRanking: which solution is best
//   swl_expr_apply.swift     CSApply: the typed tree
//   swl_stmt_*.swift         TypeCheckStmt, TypeCheckPattern, TypeCheckEffects, ...
//
// Differences from it: there are no archetypes (the parameters of the function around an
// expression are types like any other, what is known of them is in `signature`); members of
// a known type take its arguments directly instead of opening the type's parameters; no
// `fixes`: an expression that has no solution is solved for its parts to find the smallest
// one that is wrong.
//
// # Limits
//
// `maxWork` constraint simplifications for one expression, `maxVariables`, and the front
// end's limit on the height of a tree, which bounds every recursion over nodes; types
// have a limit of their own. Going over one is reported as "too complex".

public struct SwlLoc: Hashable {
    /// What about the node a type variable or constraint is for.
    enum Part: UInt8 {
        case node, function, argument, result, member, memberBase, chainResult, constructor, applyArgs
        case parameter        // of a generic declaration: index is its place
        case closureParam, closureResult, closureBody, thrownError
        case contextual, element, dictionaryKey, dictionaryValue, optionalPayload, instance, lvalueObject
        case ternary, branch, pattern, sequence, condition, literal, autoclosure, genericArgument, coercion
        case keyPathRoot, keyPathValue, keyPathType, keyPathIndex
    }
    var node: Int32
    var part: Part = .node
    var index: Int32 = 0
    /// Inside a function type that is being matched with another.
    var inFunction = false
    /// What an autoclosure gives: nothing that is only a pointer during the call.
    var inAutoclosure = false
    /// Only a part of the argument: in an optional, a tuple or a type's arguments
    /// (upstream's locator doesn't end with the argument then).
    var isInner = false
    func with(_ part: Part, _ index: Int = 0) -> SwlLoc { SwlLoc(node: node, part: part, index: Int32(index), inFunction: inFunction, inAutoclosure: inAutoclosure) }
    func inner() -> SwlLoc { var loc = self; if part == .argument { loc.isInner = true }; return loc }
    func function() -> SwlLoc { SwlLoc(node: node, part: part, index: index, inFunction: true, inAutoclosure: inAutoclosure) }
}

/// A block with local functions or types in it (from node to node), and its variables.
struct SwlLocalBlock {
    var first: Int32, last: Int32
    var variables: [SwlName: (name: SwlName, decl: SwlDecl, closure: Int32)] = [:]
}

/// What is in scope somewhere: the first of a list that others share, then its own. A
/// function can have thousands of local ones, each of which sees all the others.
/// Which variables called `self` an unwritten `self` can mean, in a body and the local
/// functions in it. (Port of the rules of upstream's `lookupBaseDecl` and
/// `ImplicitSelfUsageChecker` for its language mode 5.)
struct SwlSelves {
    /// Those of `[self]` and `[unowned self]`.
    var captured: Set<Int32> = []
    /// Those of `if let self`, and of these the ones that unwrap a `[weak self]`.
    var unwrapped: Set<Int32> = [], valid: Set<Int32> = []
    /// The closure around a local function captures `self` weakly.
    var isInWeak = false
}

struct SwlScopeSnapshot {
    var base: [(name: SwlName, decl: SwlDecl, closure: Int32)]
    var count: Int
    var own: [(name: SwlName, decl: SwlDecl, closure: Int32)]
    var entries: [(name: SwlName, decl: SwlDecl, closure: Int32)] { Array(base[..<count]) + own }
}

final class SwlExprChecker {
    unowned(unsafe) let sema: SwlSema
    unowned(unsafe) let types: SwlTypes
    let file: SwlFile
    let body: SwlBody
    /// The declaration whose body this is; local declarations are inside it.
    var context: SwlDecl
    let signature: SwlSignature?

    // MARK: Names (swl_expr_make.swift)
    var scopes: [(name: SwlName, decl: SwlDecl, closure: Int32)] = []
    var selfDecl: SwlDecl?
    /// What is wanted of the value that constraints are being made for is only a variable to
    /// upstream, which looks at it when it makes some of them.
    var isWantedOpen = false
    /// The expression whose own type `unwrapEarly` bound.
    var unwrapped: Int32 = -1
    /// The closure being made or checked, or -1.
    var closure: Int32 = -1
    /// What is applied belongs to a default argument, whose function gives it as escaping.
    var makesEscaping = false
    /// Which closure a local variable was declared in.
    var home: [Int32: Int32] = [:]
    /// Labels of the statements around: `outer: for`.
    var hasErrors = false
    /// The only errors are calls without `try`.
    var lacksTry = false
    /// Local functions and types, with what is in scope where they are.
    var localIDs: [Int32] = []
    var snapshots: [Int32: SwlScopeSnapshot] = [:]
    var snapshotBase: [(name: SwlName, decl: SwlDecl, closure: Int32)] = []
    var jumps: [SwlJump] = []
    /// Variables of a case that falls into the next, and those of the same name there,
    /// with the switch.
    var fallsInto: [(node: Int32, from: SwlDecl, to: SwlDecl)] = []
    /// What `let` and `var` have declared in the block being made.
    var blockNames: [SwlName] = []
    /// Patterns with the enum's type before the dot.
    var writtenParents: Set<Int32> = []
    var isInDefer = false
    /// `defer`s around, and those around each variable.
    var defers = 0
    var deferHome: [Int32: Int] = [:]
    /// References from a closure or a `defer` to what is from around it. These count as
    /// functions of their own when it comes to who may initialise something.
    var nested: Set<Int32> = []
    /// Of the pattern being made: `let` or `var`, once there is one; the variables so far;
    /// those of the case's first pattern; and those of a global or a property.
    var patternLet: Bool?
    var patternDecls: [SwlDecl] = []
    /// Local variables that are `weak` or `unowned`: what they hold is checked at the end.
    var ownedLocals: [SwlDecl] = []
    var sharedDecls: [SwlDecl]?
    var existingDecls: [SwlDecl]?
    var patternSources: [Int32: SwlPatternSource] = [:]
    /// Patterns that turned out to be values.
    var remade: [Int32: Int32] = [:]
    /// Variables that a pattern has given a type.
    var bound: Set<Int32> = []
    var isFinishing = false
    /// Comparisons in patterns that are left to check.
    var pendingMatches: [SwlGoal] = []
    /// Where each `_` is that an assignment throws a value away with.
    var discards: Set<Int> = []
    /// A conversion is made where it isn't to be expected that it uses the value up.
    var isVisible = false
    /// The first thing found wrong inside a closure.
    var failure: (node: Int32, message: String)?

    // MARK: What a statement needs (swl_stmt_check.swift)
    var resultType = SwlType.none
    /// The function's result has `some P` in it.
    var opaqueResult = SwlType.none
    /// What this is, if a class's `Self` can't be named in it.
    var noSelf: String?
    /// An initialiser that calls `self.init`: `let` properties can't be given a value in it.
    var delegates = false
    /// What the `return` statements so far give for it.
    var underlying = SwlType.none
    /// For each `do` with `catch` around: the type it says it catches, or none.
    var caught: [SwlType] = []
    /// What the branches of an `if` expression have to give, or have given.
    var branchType = SwlType.none
    /// The same with its variables, for when they are known.
    var branchWhole = SwlType.none
    var branchTypes: [(type: SwlType, loc: SwlLoc)] = []
    /// Inside closures: local declarations and switches to look at when all is solved.
    var pendingLocals: [Int32] = []
    /// Which closure a local declaration is in; the checkers of local functions' bodies;
    /// and the uses of local functions, whose captures are captured there too.
    var localHome: [Int32: Int32] = [:]
    var locals: [(decl: SwlDecl, checker: SwlExprChecker, home: Int32)] = []
    var functionUses: [(decl: SwlDecl, closure: Int32)] = []
    /// Which closure the name of an overloaded local function is in.
    var overloadHome: [Int32: Int32] = [:]
    /// Blocks with local declarations, the innermost first; and the variables declared
    /// after this function in the ones around it, which it can use.
    var localBlocks: [SwlLocalBlock] = []
    var later: [(name: SwlName, decl: SwlDecl, closure: Int32)] = []
    /// Local functions that do, to look at when the variables have their types.
    var lateLocals: [Int32] = []
    var checkedLocals: Set<Int32> = []
    /// What `localValue` has checked.
    var localValues: [Int32: SwlExprChecker] = [:]
    /// This is the value of a local variable with observers, whose errors its function handles.
    var isObservedValue = false
    /// What such values throw, by variable.
    var observedThrows: [Int32: SwlType] = [:]
    /// In an expression pattern, or in the body of what one declares.
    var isInPattern = false
    /// The bodies in local declarations, by the declaration's node.
    var localBodies: [Int32: [SwlExprChecker]] = [:]
    var pendingSwitches: [Int32] = []
    /// Nodes of expressions whose turn hasn't come (`make`), and the types that
    /// expressions name; `none` is a value.
    var premade: [SyntaxIdentifier: Int32] = [:]
    var namedTypes: [SyntaxIdentifier: SwlType] = [:]
    /// The `let n: Int` of a type or function that the last name looked at means, if it does.
    var namedValue: SwlDecl?
    /// What comes out of closures' bodies (swl_stmt_effects.swift).
    var throwing: [Int32: SwlType] = [:]
    /// The parameter of a `didSet` that has none written.
    var oldValue: SwlDecl?
    /// Nodes that something has been reported about.
    var checked: Set<Int32> = []

    // MARK: The solver (swl_expr_system.swift)
    var vars: [SwlVar] = []
    var constraints: [SwlConstraint] = []
    var states: [SwlConstraintState] = []
    var varLists: [[Int32]] = []
    /// The live constraints made with each variable, in upstream's order (ConstraintGraphNode):
    /// one that goes changes places with the last, one that comes back is the last.
    var nodes: [[Int32]] = []
    /// The variables that each constraint was made with, and where it is in their nodes: from
    /// `mentionsFrom` of it to that of the next.
    var mentions: [(variable: Int32, at: Int32)] = []
    var mentionsFrom: [Int32] = []
    /// The other variables that each one stands for, in the order that they came.
    var classes: [[Int32]] = []
    /// In which look at a variable's constraints (`look`) each was last seen: once in each.
    var lookedAt: [Int] = [], look = 0
    /// The sets of ways to convert one type to another.
    var conversionSets: [Int32] = []
    /// Upstream's list of the constraints that wait (InactiveConstraints): of equal sets the
    /// first in it is tried first. By a constraint's number + 1, with -1 for one that isn't in
    /// it; 0 is its end. One that is looked at again goes to the end.
    var listNext: [Int32] = [0], listBefore: [Int32] = [0]
    /// What was looked at again while a goal's constraints are made.
    var lookedEarly: [Int32]?
    /// The types that each constraint was made with, and when.
    var origins: [SwlOrigin] = []
    /// How much later it is than the trail is long.
    var undone: Int32 = 0
    var trail: [SwlTrail] = []
    var worklist: [Int32] = []
    /// The next one in it: first come, first served, as upstream does it.
    var workAt = 0
    var score = SwlScore()
    var bestScore: SwlScore?
    var failed = false
    var work = 0
    var isTooComplex = false
    /// The variables and constraints of the component being solved.
    var scopeVars: [Int32] = []
    var scopeConstraints: [Int32] = []
    /// The sets of overloads and conversions that disjunctions choose from.
    var choices: [[SwlChoice]] = []
    /// Chosen so far; and the one for each node.
    var overloads: [SwlOverload] = []
    var overloadIndex: [Int32: Int32] = [:]
    var typed: [(node: Int32, type: SwlType)] = []
    var matches: [SwlMatch] = []
    /// Calls whose trailing closures are for `callAsFunction` of what they make, if there is a
    /// match for the call that they stand for here: `S() { }`.
    var splits: [Int32: Int32] = [:]
    /// The value of an `if case 1 = a` is solved with the pattern; not when it is solved again
    /// for a better message.
    var solvesPattern = true, hasPatternBody = false
    var openings: [SwlOpening] = []
    /// What the variables of solutions that were taken over were, for `SwlSolution.preferred`.
    var preferred: [(serial: Int32, isConstructor: Bool, type: SwlType)] = []
    /// While an expression is rewritten: the existentials that are open for a call or a
    /// member, with the type of what is in them, by the node of the function.
    var opened: [Int32: [(existential: Int32, type: SwlType)]] = [:]
    var restrictions: [(from: SwlType, to: SwlType, how: SwlRestriction)] = []
    /// Nodes that got a type only because nothing else was known: `[]` as `[Any]`.
    var defaulted: [Int32] = []
    /// Nodes whose reference or result, a `T!`, is unwrapped.
    var forcedNodes: [Int32] = []
    /// Expressions in closures' bodies, to be rewritten once all is solved.
    var targets: [SwlGoal] = []
    /// Types of closures' parameters and of what is declared in them, while they are open.
    var localTypes: [Int32: SwlType] = [:]
    /// The same for variables of a closure around this body that is still being solved.
    var givenTypes: [Int32: SwlType] = [:]
    /// The local variables that a string with interpolations uses, by its `tap`.
    var tapUses: [Int32: [Int32]] = [:]
    /// The closure that an `if` or `switch` expression is directly in: its branches are
    /// solved later, perhaps from outside of the closure.
    var statementClosures: [Int32: Int32] = [:]
    var hasEscapingAutoclosure = false
    var selves = SwlSelves()
    /// The closures with `[weak self]`.
    var weakClosures: Set<Int32> = []
    /// The function types of closures.
    var closureInfo: [Int32: SwlType] = [:]
    /// Overloads ruled out by the arguments' labels.
    var disabled: [[UInt64]] = []
    /// What is known of a set of overloads, by constraint, and of operators' chains.
    /// By the set of overloads.
    var analyses: [SwlAnalysis] = []
    var newestAnalysed: Int32 = -1
    var serials: Int32 = 0
    var chains: [Int32: [(type: SwlType, isLiteral: Bool)]] = [:]
    /// Where `typed` has a node, if it has it.
    var typedAt: [Int32] = []
    /// Set while a closure's body is being solved inside an expression.
    var isNested = false
    /// Constraints before this one are of the expressions around, and rest.
    var floor: Int32 = 0
    /// The type that `.a` is looked up in, for each such node.
    var chainBases: [Int32: SwlType] = [:]
    /// The variables that a node has before its parts have a type.
    var early: [Int32: SwlType] = [:]
    /// The node that each node is in, where that has been needed.
    var parents: [Int32] = []
    /// The whole expression that is being solved, and how deep in it each node is, once
    /// two solutions have been compared: 0 for what isn't in it.
    var outermost: Int32 = -1
    var levels: [Int32] = []
    /// The node that the first of them is for.
    var firstLevel = 0
    /// Whether a closure's `$0` was compared with an `inout` parameter before anything said
    /// what it is, and whether that is fine (the second attempt).
    var sawOpenInout = false, opensInout = false
    /// Whatever failed has been reported.
    var isReported = false
    /// Variables may be left over: only whether there is a contradiction matters.
    var allowsFree = false
    var totalWork = 0
    var tupleParts = 0
    /// What two tuples have in common, during one look for that.
    var joined: [SwlJoin: (type: SwlType, hasFailed: Bool)] = [:]
    var mostWork = 0
    var depth = 0

    /// What followed a node before it was rewritten (swl_expr_apply.swift).
    var saved: [Int32: Int32] = [:]
    /// What a call's function was written as, before that was.
    var callees: [Int32: Int32] = [:]
    /// `let x: T` without a value.
    var uninitialized: Set<Int32> = []

    // MARK: Answers kept between expressions
    var literalDefaults: [Int32: SwlType] = [:]
    var transitiveProtocols: [Int64: Bool] = [:]
    var memberCache: [SwlMemberKey: [SwlDecl]] = [:]
    var conformCache: [Int64: Bool] = [:]
    var requirementCache: [Int32: [SwlRequirement]] = [:]

    /// Two to three seconds. A message about two lists, `"... \(a.count) " + a.map { ... }
    /// .joined(separator: "|") + " // " + b.map { ... }...`, takes 2.8 million: swiftc tries
    /// 50 thousand choices for it, and accepts it. The most in our programs and the stdlib is
    /// 0.2 million.
    static let maxWork = 5_000_000
    /// Elements of tuples that one body converts one by one.
    static let maxTupleParts = 1 << 15
    static let maxVariables = 100_000

    init(_ sema: SwlSema, _ context: SwlDecl, _ file: SwlFile, _ body: SwlBody? = nil) {
        self.sema = sema
        types = sema.types
        self.file = file
        self.context = context
        self.body = body ?? SwlBody(owner: context, file: Int32(file.index))
        signature = sema.signature(of: context)
    }

    // MARK: Messages

    func fail(_ node: Int32, _ message: String, id: String = "expr") {
        hasErrors = true
        sema.report(message, file: Int32(file.index), SwlRange(Int(body[node].start), Int(body[node].end)), "expr")
    }
    func fail(_ range: SwlRange, _ message: String) {
        hasErrors = true
        sema.report(message, file: Int32(file.index), range, "expr")
    }

    // MARK: Known types

    func known(_ name: String) -> SwlType { sema.known(name).map { types.nominal($0) } ?? .error }
    lazy var intType = known("Int")
    lazy var doubleType = known("Double")
    lazy var boolType = known("Bool")
    lazy var stringType = known("String")
    lazy var characterType = known("Character")
    lazy var optionalDecl: SwlDecl? = sema.known("Optional")
    lazy var arrayDecl: SwlDecl? = sema.known("Array")
    lazy var keyPathDecls: [SwlDecl?] = ["AnyKeyPath", "PartialKeyPath", "KeyPath", "WritableKeyPath", "ReferenceWritableKeyPath"].map { sema.known($0) }
    lazy var dictionaryDecl: SwlDecl? = sema.known("Dictionary")
    lazy var setDecl: SwlDecl? = sema.known("Set")
    lazy var anyHashableDecl: SwlDecl? = sema.known("AnyHashable")
    lazy var doubleDecl: SwlDecl? = sema.known("Double")
    lazy var pointerDecls: [SwlDecl?] = [sema.known("UnsafePointer"), sema.known("UnsafeMutablePointer"),
                                         sema.known("UnsafeRawPointer"), sema.known("UnsafeMutableRawPointer")]

    @inline(__always) func decl(_ t: SwlType) -> SwlDecl { sema.decls[Int(types.payload(t))] }
    func nominal(_ t: SwlType) -> SwlDecl? { types.kind(t) == .nominal ? decl(t) : nil }
    func object(_ t: SwlType) -> SwlType? {
        types.kind(t) == .nominal && optionalDecl != nil && types.payload(t) == optionalDecl!.id && types.operandCount(t) == 1 ? types.typeOperand(t, 0) : nil
    }
    func withoutOptionals(_ t: SwlType) -> SwlType {
        var t = t
        while let next = object(t) { t = next }
        return t
    }
    func optional(_ t: SwlType) -> SwlType { sema.optional(t) }
    func lvalue(_ t: SwlType) -> SwlType { t.isError ? .error : types.make(.lvalue, 0, [t.id]) }
    func inout_(_ t: SwlType) -> SwlType { t.isError ? .error : types.make(.lvalue, 1, [t.id]) }
    func isLValue(_ t: SwlType) -> Bool { types.kind(t) == .lvalue && types.payload(t) == 0 }
    func isInout(_ t: SwlType) -> Bool { types.kind(t) == .lvalue && types.payload(t) == 1 }
    func rvalue(_ t: SwlType) -> SwlType { types.kind(t) == .lvalue ? types.typeOperand(t, 0) : t }
    func isVariable(_ t: SwlType) -> Bool { types.kind(t) == .variable }
    func hasVariables(_ t: SwlType) -> Bool { types.flags(t).contains(.hasVariable) }
    /// A variable, or an associated type of one.
    func isVariableOrMember(_ t: SwlType) -> Bool {
        guard hasVariables(t) else { return false }
        var t = t
        while types.kind(t) == .member || types.kind(t) == .nameMember { t = types.typeOperand(t, 0) }
        return types.kind(t) == .variable
    }
    func isNominal(_ t: SwlType, _ d: SwlDecl?) -> Bool { d != nil && types.kind(t) == .nominal && types.payload(t) == d!.id }
    func isNever(_ t: SwlType) -> Bool { t == types.never }
    /// `InlineArray<n, T>`, by either of its names.
    func isInlineArray(_ t: SwlType) -> Bool {
        guard let d = nominal(t), types.operandCount(t) == 2, d.module === sema.swift else { return false }
        return types.text(d.name) == "InlineArray" || types.text(d.name) == "_InlineArray"
    }
    /// 0: UnsafePointer, 1: UnsafeMutablePointer, 2: UnsafeRawPointer, 3: UnsafeMutableRawPointer.
    func pointerKind(_ t: SwlType) -> Int? {
        guard types.kind(t) == .nominal, behavior(t) == .pointer else { return nil }
        for (i, d) in pointerDecls.enumerated() where isNominal(t, d) { return i }
        return nil
    }
    func pointee(_ t: SwlType) -> SwlType { types.operandCount(t) == 1 ? types.typeOperand(t, 0) : .void }
    func argument(_ t: SwlType, _ i: Int) -> SwlType { types.typeOperand(t, i) }
    func throwsType(_ function: SwlType) -> SwlType {
        let flags = SwlFunctionFlags(rawValue: types.payload(function))
        if types.operand(function, 1) >= 0 { return SwlType(id: types.operand(function, 1)) }
        return flags.contains(.throwing) ? types.anyError : .none
    }
    func functionFlags(_ t: SwlType) -> SwlFunctionFlags { SwlFunctionFlags(rawValue: types.payload(t)) }
    func result(_ function: SwlType) -> SwlType { types.typeOperand(function, 0) }

    /// Whether a type without variables conforms, given what is known here.
    func conforms(_ type: SwlType, _ proto: SwlDecl) -> Bool {
        let key = Int64(type.id) << 32 | Int64(proto.id)
        if let known = conformCache[key] { return known }
        if hasVariables(type) {
            // What it is made of may still make a conditional one hold. A function or a tuple
            // is no number, whatever is in it (`Double(v.count)`, tried with `count(where:)`).
            return isVariableOrMember(type) || types.kind(type) != .nominal && sema.isInvertible(proto) || sema.conformance(of: type, to: proto) != nil
        }
        let answer = sema.satisfies(type, proto, signature)
        conformCache[key] = answer
        return answer
    }
    /// The canonical spelling of a type here.
    func reduce(_ type: SwlType) -> SwlType {
        guard let signature, !types.flags(type).isDisjoint(with: [.hasParam]) else { return type }
        return signature.reduce(type)
    }
}
