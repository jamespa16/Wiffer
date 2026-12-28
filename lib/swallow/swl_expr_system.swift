// The state of the expression checker's solver: type variables, constraints between
// types, and a trail by which every change is undone when the search goes back. After
// lib/Sema's ConstraintSystem, ConstraintGraph and CSTrail (swl_expr.swift).
//
// A variable is an interned type of kind `variable` with its index in `vars`. Variables
// that are equal are merged: one stands for all (`find`). A bound variable has a type,
// which may have variables in it. A constraint is looked at when it is made and whenever
// a variable in it is bound or merged; it is then solved (retired), wrong (`failed`), or
// waits. `mark()` and `undo(to:)` bracket an attempt.

struct SwlVarOptions: OptionSet {
    let rawValue: UInt8
    static let lvalue = SwlVarOptions(rawValue: 1)
    static let `inout` = SwlVarOptions(rawValue: 2)
    static let noescape = SwlVarOptions(rawValue: 4)
    static let subtype = SwlVarOptions(rawValue: 8)
    static let pack = SwlVarOptions(rawValue: 16)
}

struct SwlVar {
    var loc: SwlLoc
    var options: SwlVarOptions
    /// The variable that stands for it, itself unless merged.
    var parent: Int32
    var fixed = SwlType.none
    /// When it got its type, or became another one (`now`).
    var fixedAt: Int32 = 0
    /// The generic parameter it was opened from, or -1.
    var param: Int32 = -1
    /// The literal protocol for a literal's own variable, or -1; and the closure or tap.
    var literal: Int32 = -1
    var closure: Int32 = -1
    var isTap = false
    /// Variables that types connect, `T` and what has the type `[T]`, are one tree: the
    /// next one on the way to its root, or -1, and how many are below.
    var link: Int32 = -1
    var linked: Int32 = 1
    /// No other variable of the expression has or had this number; places are used again.
    var serial: Int32 = 0
    /// What was left out when it was the best to try next, for as long as nothing else is
    /// said of it (`SwlLeftOut`). Going back leaves it as it is.
    var leftOut = SwlLeftOut()
}

/// Upstream keeps what it knows of a variable until a constraint of it changes, and leaves
/// the default `Any` or an integer literal out of that when it is the best to try next. If
/// something else is tried instead, a list of choices, they are still gone afterwards.
struct SwlLeftOut {
    var any = false, integer = false
    /// When that was, how many constraints the variable had, and the next one's number.
    var at: Int32 = 0, count: Int32 = 0, next: Int32 = 0
}

enum SwlConstraintKind: UInt8 {
    /// Two types: the same; the same with an lvalue's object on the right; the same
    /// but for `inout` against lvalue (a parameter and its use).
    case bind, equal, bindParam
    /// `a` can be used as `b`, each kind allowing more.
    case subtype, conversion, argument, operatorArgument
    /// `a` conforms to `proto`; for a literal, by a protocol of literals; or some
    /// supertype of it does.
    case conforms, literal, transitivelyConforms
    /// The function type `a`, of the arguments as written, is applied to `b`.
    case applicable
    /// Waits for the type of the initializer `a` (BindTupleOfFunctionParams). Its place in the
    /// list decides where a set of initializers goes when a choice is undone.
    case initializerParams
    /// `a` is one of `choices[extra]`.
    case disjunction
    /// `b` is the member `name` of `a`; in an implicit member, of its metatype.
    case member, implicitMember
    /// `b` is what is in the optional `a`; what is loaded from the lvalue `a`.
    case optionalObject, lvalueObject
    /// `a` is `b` if nothing says otherwise. The second is for closures.
    case defaultable, fallback
    /// `a as! b`
    case checkedCast
    /// A chain's result `a` and the type `b` whose member it started with.
    case chainBase
    /// `a` is the metatype of what `b` is.
    case dynamicType
    /// The body of closure `extra`, whose type is `a`; the same for a string's tap.
    case closureBody, tapBody
    /// The branches of the `if` or `switch` expression `extra`, whose value is `a`.
    case statementBody
    /// `1 ~= $match` of an `if case 1 = a`, for the type of `a`.
    case patternBody
    /// `a` is a class.
    case classLayout
    /// `a` is what is in the existential `b`; `a` is the function `b`, escaping.
    case openedOf, escaping
    /// `b` is what iterating over `a` gives.
    case forEach
    /// Generic arguments `b`, a Pack, for the overload chosen at the location.
    case arguments
    /// `a` is the key path written at the location; `b` is a tuple of its root, its value
    /// and what its components give.
    case keyPath
    /// The key path `a` applied; `b` is a tuple of what to and what that gives.
    case keyPathApplication
}

/// The types that a constraint was made with, and when it was last said: to the variable that
/// is its first side, the one that is its second, and to any other in it.
struct SwlOrigin {
    var a: SwlType, b: SwlType
    /// The first doesn't change when something is undone, unlike the others (`sayAgain`).
    let made: Int32
    var at: Int32, atA: Int32, atB: Int32
    init(a: SwlType, b: SwlType, at: Int32) {
        (self.a, self.b) = (a, b)
        (made, self.at, atA, atB) = (at, at, at, at)
    }
}

struct SwlConstraint {
    var kind: SwlConstraintKind
    var a: SwlType
    var b: SwlType
    var loc: SwlLoc
    var proto: Int32 = -1
    var name = SwlName.empty
    var extra: Int32 = -1
    /// The one conversion to use, once a disjunction chose it.
    var restriction = SwlRestriction.none
    /// Of a disjunction between conversions: the relation that is wanted.
    var relation = SwlConstraintKind.bind
    /// Which way to go to find the parameter of a trailing closure.
    var trailing = SwlTrailingMatch.any
}

enum SwlTrailingMatch: UInt8 { case any, forward, backward }

enum SwlConstraintState: UInt8 { case active, waiting, retired }

enum SwlRestriction: UInt8 {
    case none, deepEquality, superclass, existential, metatypeToExistential, valueToOptional, optionalToOptional
    case arrayToPointer, stringToPointer, inoutToPointer, pointerToPointer
    case arrayUpcast, dictionaryUpcast, setUpcast, anyHashable
}

struct SwlChoice {
    enum Kind: UInt8 { case decl, tupleElement, typeValue, restriction, type, result, direction, function, keyPath, coercion, bridging }
    var kind = Kind.decl
    /// A declaration; which tuple element; `n` of `S<let n: Int>`, which of its parameters.
    var decl: Int32 = -1
    /// What it is a member of; none for others. For `type` (what a `T!` is) and `result`
    /// (what an `if` gives), that type.
    var base = SwlType.none
    var restriction = SwlRestriction.none
    var isFavored = false
    /// Found in what an optional base holds.
    var isUnwrapped = false
    /// That, where the optional has one of the name itself.
    var isFallback = false
    var isDisfavored = false
    var isUnavailable = false
    /// The serial number of its first variable, once it was tried. Upstream opens it only once
    /// (PreparedOverload): what `T` is can be compared, whatever else was chosen before.
    var firstSerial: Int32 = 0
}

struct SwlTrail {
    enum Op: UInt8 { case fixed, parent, options, literal, list, added, state, listed, linked, types, local, disabled, closureType, overload }
    var op: Op
    var index: Int32
    var a: Int32 = 0
    var b: Int32 = 0
}

/// How much is wrong with a solution, the worst kind first: 16 bits for each.
struct SwlScore: Equatable {
    enum Kind: Int {
        case hole, unavailable, forwardTrailing, disfavored, viaOptional
        case forceUnchecked, valueConversion, userConversion, functionConversion, nonDefaultLiteral, collectionUpcast, valueToOptional
        case emptyExistential, genericPointer, valueToPointer, functionToAutoclosure, missingConformance, unapplied
    }
    var w0: UInt64 = 0, w1: UInt64 = 0, w2: UInt64 = 0, w3: UInt64 = 0, w4: UInt64 = 0
    subscript(_ kind: Kind) -> Int {
        let shift = UInt64(48 - kind.rawValue % 4 * 16)
        let word: UInt64
        switch kind.rawValue / 4 { case 0: word = w0; case 1: word = w1; case 2: word = w2; case 3: word = w3; default: word = w4 }
        return Int(word >> shift & 0xFFFF)
    }
    mutating func add(_ kind: Kind, _ count: Int = 1) {
        let value = UInt64(min(count, 0xFFFF - self[kind])) << UInt64(48 - kind.rawValue % 4 * 16)
        switch kind.rawValue / 4 { case 0: w0 += value; case 1: w1 += value; case 2: w2 += value; case 3: w3 += value; default: w4 += value }
    }
    static func < (a: SwlScore, b: SwlScore) -> Bool {
        if a.w0 != b.w0 { return a.w0 < b.w0 }
        if a.w1 != b.w1 { return a.w1 < b.w1 }
        if a.w2 != b.w2 { return a.w2 < b.w2 }
        if a.w3 != b.w3 { return a.w3 < b.w3 }
        return a.w4 < b.w4
    }
    static func + (a: SwlScore, b: SwlScore) -> SwlScore {
        var out = a
        for k in 0...Kind.unapplied.rawValue { let kind = Kind(rawValue: k)!; if b[kind] > 0 { out.add(kind, b[kind]) } }
        return out
    }
    /// `b` was there before `a`.
    static func - (a: SwlScore, b: SwlScore) -> SwlScore {
        SwlScore(w0: a.w0 - b.w0, w1: a.w1 - b.w1, w2: a.w2 - b.w2, w3: a.w3 - b.w3, w4: a.w4 - b.w4)
    }
}

/// A reference and the declaration chosen for it.
struct SwlOverload {
    var loc: SwlLoc
    var choice: SwlChoice
    /// The type of the reference: without `Self`, an lvalue where it can be changed.
    var type: SwlType
    /// The base's instance type with its arguments, or none.
    var base = SwlType.none
    /// The type of what is in the base, if that is an existential.
    var opened = SwlType.none
    /// What stands for the declaration's own generic parameters.
    var args: [SwlType] = []
    /// The serial number of the first generic argument of `base`, while that is open; 0
    /// if it was known.
    var baseSerial: Int32 = 0
    /// `T!` was unwrapped.
    var isForced = false
}

/// Which arguments go to which parameters of a call.
struct SwlMatch {
    var loc: SwlLoc
    /// For each parameter the arguments, by their index.
    var arguments: [[Int32]]
    var function: SwlType
    var isForward = false
}

/// An argument that is an existential, opened for a generic parameter.
struct SwlOpening {
    var loc: SwlLoc
    /// The opened type.
    var existential: SwlType
}

struct SwlMemberKey: Hashable {
    var type: SwlType
    var name: SwlName
}

struct SwlMark {
    var trail: Int, vars: Int, constraints: Int, choices: Int, overloads: Int, typed: Int, matches: Int
    var openings: Int, preferred: Int, forcedNodes: Int, defaulted: Int, targets: Int, restrictions: Int, scopeVars: Int, scopeConstraints: Int
    var score: SwlScore
}

enum SwlMatchResult { case solved, failed, unsolved }

extension SwlExprChecker {
    // MARK: Variables

    func fresh(_ loc: SwlLoc, _ options: SwlVarOptions = []) -> SwlType {
        let id = Int32(vars.count)
        if vars.count >= SwlExprChecker.maxVariables { isTooComplex = true; failed = true }
        serials += 1
        vars.append(SwlVar(loc: loc, options: options, parent: id, serial: serials))
        varLists.append([]); nodes.append([]); classes.append([])
        scopeVars.append(id)
        return types.variable(Int(id))
    }
    func index(_ t: SwlType) -> Int { Int(types.payload(t)) }
    func find(_ id: Int) -> Int {
        var at = id
        while Int(vars[at].parent) != at { at = Int(vars[at].parent) }
        return at
    }
    func options(_ t: SwlType) -> SwlVarOptions { vars[find(index(t))].options }

    /// What a type is by now, as far as its outermost part: a bound variable's type,
    /// the variable that stands for a merged one, an associated type that is known.
    func resolved(_ t: SwlType) -> SwlType {
        var t = t
        while hasVariables(t) {
            switch types.kind(t) {
            case .variable:
                if index(t) >= vars.count { return lost() }
                let root = find(index(t))
                let fixed = vars[root].fixed
                if fixed.isNone { return root == index(t) ? t : types.variable(root) }
                t = fixed
            case .member:
                let new = simplify(t)
                if new == t { return t }
                t = new
            default: return t
            }
        }
        return t
    }
    func resolvedValue(_ t: SwlType) -> SwlType {
        let t = resolved(t)
        return types.kind(t) == .lvalue ? resolved(types.typeOperand(t, 0)) : t
    }

    /// A type with a variable that is gone: what kept it should have asked for the type
    /// before (`solution`). An error, whatever the program is, and no trap.
    private func lost() -> SwlType {
        fail(SwlRange(Int(context.offset), Int(context.offset)), "internal error: a type is from an expression that is done")
        failed = true
        return .error
    }
    /// With all that is known of its variables put in.
    func simplify(_ t: SwlType) -> SwlType {
        guard hasVariables(t) else { return t }
        // What most of them are: not worth the closure.
        if types.kind(t) == .variable {
            let i = index(t)
            if i >= vars.count { return lost() }
            let root = find(i), fixed = vars[root].fixed
            if fixed.isNone { return root == i ? t : types.variable(root) }
            return simplify(fixed)
        }
        if !types.flags(t).contains(.hasMember), openVariables(of: t) != nil { return t }
        return types.transform(t, only: .hasVariable) { v in
            switch self.types.kind(v) {
            case .variable: return self.simplify(v)
            case .member:
                let old = self.types.typeOperand(v, 0)
                let base = self.simplify(old)
                if self.isVariableOrMember(base) { return base == old ? v : self.types.make(.member, self.types.payload(v), [base.id]) }
                let assoc = self.sema.decls[Int(self.types.payload(v))], of = self.memberBase(base)
                // It takes array literals without conforming to their protocol.
                if self.isInlineArray(of), assoc.parent === self.proto("ExpressibleByArrayLiteral") { return self.types.typeOperand(of, 1) }
                return self.reduce(self.sema.memberType(assoc, of: of))
            default: return nil
            }
        }
    }
    /// What an associated type is looked up in.
    private func memberBase(_ t: SwlType) -> SwlType {
        let t = rvalue(t)
        return types.kind(t) == .dynamicSelf ? types.typeOperand(t, 0) : t
    }

    /// The variables that a type is written with, if there is no type for any of them yet.
    private func openVariables(of t: SwlType) -> Range<Int>? {
        guard let list = types.variables(of: t) else { return nil }
        for i in list {
            let v = Int(types.variableLists[i])
            guard v < vars.count, Int(vars[v].parent) == v, vars[v].fixed.isNone else { return nil }
        }
        return list
    }

    /// Every unbound variable in a type.
    func variables(in t: SwlType, _ f: (Int) -> Void) {
        guard hasVariables(t) else { return }
        var t = t
        while types.kind(t) == .variable {
            if index(t) >= vars.count { _ = lost(); return }
            let root = find(index(t)), fixed = vars[root].fixed
            if fixed.isNone { f(root); return }
            if !hasVariables(fixed) { return }
            t = fixed
        }
        // Mostly none of them has a type, and then they are what the type is written with.
        if let list = openVariables(of: t) {
            for i in list { f(Int(types.variableLists[i])) }
            return
        }
        var seen: [Int32] = []
        var stack = [t]
        while let next = stack.popLast() {
            if !hasVariables(next) || seen.contains(next.id) { continue }
            seen.append(next.id)
            if types.kind(next) == .variable {
                if index(next) >= vars.count { _ = lost(); return }
                let root = find(index(next))
                let fixed = vars[root].fixed
                if !fixed.isNone { stack.append(fixed) }
                else {
                    let type = types.variable(root)
                    if type != next { if seen.contains(type.id) { continue }; seen.append(type.id) }
                    f(root)
                }
                continue
            }
            types.forEachOperand(next) { stack.append($0) }
        }
    }
    func occurs(_ id: Int, in t: SwlType) -> Bool {
        var found = false
        variables(in: t) { if $0 == id { found = true } }
        return found
    }

    func setOptions(_ id: Int, _ new: SwlVarOptions) {
        if vars[id].options == new { return }
        trail.append(SwlTrail(op: .options, index: Int32(id), a: Int32(vars[id].options.rawValue)))
        vars[id].options = new
    }

    /// Gives an unbound variable its type.
    func assign(_ id: Int, _ type: SwlType) {
        trail.append(SwlTrail(op: .fixed, index: Int32(id)))
        vars[id].fixed = type
        vars[id].fixedAt = now
        connect(id, type)
        activate(id)
        lookAgain(id)
    }
    func merge(_ a: Int, _ b: Int, activates: Bool = true) {
        if a == b { return }
        // The older one stands for both.
        let (keep, drop) = a < b ? (a, b) : (b, a)
        // Which of them prefers subtypes stays with each: ranking looks at both.
        let options = vars[keep].options
        var new = options.intersection(vars[drop].options)
        if options.contains(.subtype) { new.insert(.subtype) }
        setOptions(keep, new)
        if vars[keep].literal < 0, vars[drop].literal >= 0 {
            trail.append(SwlTrail(op: .literal, index: Int32(keep), a: -1))
            vars[keep].literal = vars[drop].literal
        }
        trail.append(SwlTrail(op: .parent, index: Int32(drop), a: vars[drop].parent))
        vars[drop].parent = Int32(keep)
        classes[keep].append(Int32(drop))
        classes[keep] += classes[drop]
        vars[drop].fixedAt = now
        link(keep, drop)
        if activates { activate(keep); activate(drop) }
        noteList(keep)
        varLists[keep] += varLists[drop]
    }
    private func noteList(_ id: Int) { trail.append(SwlTrail(op: .list, index: Int32(id), a: Int32(varLists[id].count))) }
    /// When a variable gets a type upstream looks at everything that it is connected with
    /// again, its own constraints first. That only matters for the order of sets that
    /// nothing else tells apart: one that this step makes comes before those there were.
    private func lookAgain(_ id: Int) {
        if conversionSets.isEmpty { return }
        var again: [Int32] = []
        let root = linkRoot(id)
        for c in conversionSets.suffix(64).reversed() where c >= floor && states[Int(c)] == .waiting && mentions(constraints[Int(c)], root) {
            trail.append(SwlTrail(op: .state, index: c, a: Int32(SwlConstraintState.waiting.rawValue)))
            states[Int(c)] = .active
            note(c)
            again.append(c)
            // With many of them it is the last ones that matter.
            if again.count == 16 { break }
        }
        worklist += again.reversed()
    }
    /// Whether a set has other variables than the one that it is for: ways to convert, and
    /// members of a type that isn't known in full.
    private func canMove(_ c: SwlConstraint) -> Bool {
        c.kind == .disjunction && (!c.b.isNone || choices[Int(c.extra)].contains { !$0.base.isNone && hasVariables($0.base) })
    }
    /// Whether one of a set's variables is connected with `root`.
    private func mentions(_ c: SwlConstraint, _ root: Int) -> Bool {
        var stack = [c.a, c.b], found = false, last = SwlType.none
        for choice in choices[Int(c.extra)] where !choice.base.isNone && choice.base != last { last = choice.base; stack.append(last) }
        while let t = stack.popLast(), !found {
            if !hasVariables(t) { continue }
            if types.kind(t) == .variable { found = linkRoot(index(t)) == root } else { types.forEachOperand(t) { stack.append($0) } }
        }
        return found
    }
    private func linkRoot(_ id: Int) -> Int {
        var at = id
        while vars[at].link >= 0 { at = Int(vars[at].link) }
        return at
    }
    private func link(_ a: Int, _ b: Int) {
        var top = linkRoot(a), low = linkRoot(b)
        if top == low { return }
        if vars[top].linked < vars[low].linked { swap(&top, &low) }
        trail.append(SwlTrail(op: .linked, index: Int32(low), a: Int32(top)))
        vars[low].link = Int32(top)
        vars[top].linked += vars[low].linked
    }
    /// Links a variable with those in the type that it gets.
    private func connect(_ id: Int, _ type: SwlType) {
        var stack = [type], left = 256
        while let t = stack.popLast(), left > 0 {
            if !hasVariables(t) { continue }
            left -= 1
            if types.kind(t) == .variable { link(id, index(t)) } else { types.forEachOperand(t) { stack.append($0) } }
        }
    }
    /// Its own constraints first, then those of each variable that it stands for, then what
    /// came to mention it when another variable got its type (upstream's gatherAllConstraints).
    private func activate(_ id: Int) {
        func one(_ c: Int32) {
            if states[Int(c)] != .waiting || c < floor { return }
            trail.append(SwlTrail(op: .state, index: c, a: Int32(SwlConstraintState.waiting.rawValue)))
            states[Int(c)] = .active
            note(c)
            worklist.append(c)
        }
        for c in nodes[id] { one(c) }
        for v in classes[id] { for c in nodes[Int(v)] { one(c) } }
        for c in varLists[id] { one(c) }
    }
    private func mentionRange(_ id: Int) -> Range<Int> {
        Int(mentionsFrom[id])..<(id + 1 < mentionsFrom.count ? Int(mentionsFrom[id + 1]) : mentions.count)
    }
    private func enterNodes(_ id: Int32) {
        for k in mentionRange(Int(id)) {
            let v = Int(mentions[k].variable)
            mentions[k].at = Int32(nodes[v].count)
            nodes[v].append(id)
        }
    }
    private func leaveNodes(_ id: Int32) { for k in mentionRange(Int(id)) { leaveNode(k, id) } }
    private func leaveNode(_ k: Int, _ id: Int32) {
        let v = Int(mentions[k].variable), last = nodes[v].removeLast()
        if last == id { return }
        nodes[v][Int(mentions[k].at)] = last
        let range = mentionRange(Int(last))
        work += range.count / 64
        for other in range where mentions[other].variable == mentions[k].variable { mentions[other].at = mentions[k].at; break }
    }

    // MARK: Constraints

    /// The overloads of a function that is now called: looked at before, while there was
    /// only one of its arguments, nothing was known of the call.
    func reconsider(_ function: SwlType) {
        let v = resolved(function)
        guard isVariable(v) else { return }
        for c in varLists[index(v)] where states[Int(c)] == .waiting && c >= floor && constraints[Int(c)].kind == .disjunction {
            trail.append(SwlTrail(op: .state, index: c, a: Int32(SwlConstraintState.waiting.rawValue)))
            states[Int(c)] = .active
            note(c)
            worklist.append(c)
        }
    }

    @discardableResult
    func add(_ c: SwlConstraint, active: Bool = false) -> Int32 {
        let id = Int32(constraints.count)
        constraints.append(c)
        origins.append(SwlOrigin(a: c.a, b: c.b, at: now))
        states.append(active ? .active : .waiting)
        // Looking at it for the first time doesn't move it.
        listNext.append(-1)
        listBefore.append(-1)
        place(id, before: 0)
        if canMove(c) { conversionSets.append(id) }
        mentionsFrom.append(Int32(mentions.count))
        varsOfConstraint(c) { v in
            trail.append(SwlTrail(op: .added, index: Int32(v), a: Int32(mentions.count)))
            varLists[v].append(id)
            mentions.append((Int32(v), Int32(nodes[v].count)))
            nodes[v].append(id)
        }
        scopeConstraints.append(id)
        if active { worklist.append(id) }
        return id
    }
    func varsOfConstraint(_ c: SwlConstraint, _ f: (Int) -> Void) {
        // Mostly one or two.
        var first = -1, second = -1, more: [Int] = []
        func one(_ v: Int) {
            if v == first || v == second || more.contains(v) { return }
            if first < 0 { first = v } else if second < 0 { second = v } else { more.append(v) }
            f(v)
        }
        variables(in: c.a, one)
        if !c.b.isNone { variables(in: c.b, one) }
        // What the overloads are members of.
        if c.kind == .disjunction {
            var last = SwlType.none
            for choice in choices[Int(c.extra)] where !choice.base.isNone && choice.base != last { last = choice.base; variables(in: last, one) }
        }
    }
    /// With `keepsPlace` only here: upstream has it in its list still.
    func retire(_ id: Int32, keepsPlace: Bool = false) {
        if states[Int(id)] != .retired, !keepsPlace {
            trail.append(SwlTrail(op: .listed, index: id, a: max(0, listNext[Int(id) + 1])))
            lift(id)
        }
        trail.append(SwlTrail(op: .state, index: id, a: Int32(states[Int(id)].rawValue)))
        if states[Int(id)] != .retired { leaveNodes(id) }
        states[Int(id)] = .retired
    }
    func setTypes(_ id: Int32, _ a: SwlType, _ b: SwlType) {
        let old = constraints[Int(id)]
        if old.a == a, old.b == b { return }
        trail.append(SwlTrail(op: .types, index: id, a: old.a.id, b: old.b.id))
        constraints[Int(id)].a = a
        constraints[Int(id)].b = b
        varsOfConstraint(constraints[Int(id)]) { v in
            if !varLists[v].contains(id) { noteList(v); varLists[v].append(id) }
        }
    }

    /// Requires a relation: solves it now, or keeps it for later.
    func require(_ kind: SwlConstraintKind, _ a: SwlType, _ b: SwlType, _ loc: SwlLoc) {
        if failed { return }
        switch match(a, b, kind, loc) {
        case .solved: break
        case .failed: failed = true
        case .unsolved: add(SwlConstraint(kind: kind, a: a, b: b, loc: loc))
        }
    }
    func requireConformance(_ type: SwlType, _ proto: SwlDecl, _ loc: SwlLoc, _ kind: SwlConstraintKind = .conforms) {
        if failed { return }
        let c = SwlConstraint(kind: kind, a: type, b: .none, loc: loc, proto: proto.id)
        switch simplifyConformance(c) {
        case .solved: break
        case .failed: failed = true
        case .unsolved: add(c)
        }
    }

    /// Looks at every constraint whose variables changed, until nothing changes.
    func simplifyAll() {
        while workAt < worklist.count {
            let id = worklist[workAt]
            workAt += 1
            if listNext[Int(id) + 1] < 0, states[Int(id)] == .active { place(id, before: 0) }
            if failed { dropWork(); return }
            if states[Int(id)] != .active { continue }
            work += 1
            if work > sema.workLimit { isTooComplex = true; failed = true; dropWork(); return }
            // A type that was too large is an error, whatever a constraint expects of it.
            if types.overflowed { failed = true; continue }
            switch simplify(id) {
            case .solved: retire(id)
            // It goes, too, and is the last one when this is undone (retireFailedConstraint).
            case .failed: failed = true; retire(id)
            case .unsolved:
                if states[Int(id)] == .active {
                    trail.append(SwlTrail(op: .state, index: id, a: Int32(SwlConstraintState.active.rawValue)))
                    states[Int(id)] = .waiting
                    let c = constraints[Int(id)]
                    // Whether a pointer's parameter was known by itself makes a difference (convert).
                    let isPointer = c.kind == .argument && pointerKind(withoutOptionals(c.b)) != nil
                    // And whether an argument's type was known when the call was made (opening).
                    let isCall = c.kind == .disjunction && choices[Int(c.extra)].first?.kind == .direction
                    setTypes(id, isCall ? c.a : simplify(c.a), c.b.isNone || isPointer ? c.b : simplify(c.b))
                }
            }
        }
        if types.overflowed { failed = true }
        dropWork()
    }
    func dropWork() {
        for id in worklist.suffix(from: min(workAt, worklist.count)) where Int(id) < constraints.count && states[Int(id)] != .retired && listNext[Int(id) + 1] < 0 { place(id, before: 0) }
        worklist.removeAll(keepingCapacity: true)
        workAt = 0
    }

    // The list of what waits.
    func place(_ id: Int32, before at: Int32) {
        let i = id + 1, last = listBefore[Int(at)]
        listNext[Int(last)] = i
        listBefore[Int(i)] = last
        listNext[Int(i)] = at
        listBefore[Int(at)] = i
    }
    func lift(_ id: Int32) {
        let i = Int(id) + 1, next = listNext[i], last = listBefore[i]
        if next < 0 { return }
        listNext[Int(last)] = next
        listBefore[Int(next)] = last
        listNext[i] = -1
        listBefore[i] = -1
    }
    /// It is going to be looked at again.
    private func note(_ id: Int32) {
        let c = constraints[Int(id)]
        if c.kind == .disjunction, !canMove(c) { return }
        if lookedEarly == nil { lift(id) } else if !lookedEarly!.suffix(256).contains(id) { lookedEarly!.append(id) }
    }
    /// The constraints among these in the order of the list.
    func inOrder(_ some: [Int32]) -> [Int32] {
        if some.count < 2 { return some }
        var left = Set(some), out: [Int32] = [], at = listNext[0]
        while at > 0, !left.isEmpty {
            if left.remove(at - 1) != nil { out.append(at - 1) }
            at = listNext[Int(at)]
        }
        return out + left.sorted()
    }

    private func isReduced(_ t: SwlType) -> Bool { !t.isNone && types.kind(t) == .member && hasVariables(t) && simplify(t) != t }
    func simplify(_ id: Int32) -> SwlMatchResult {
        let c = constraints[Int(id)]
        switch c.kind {
        case .bind, .equal, .bindParam, .subtype, .conversion, .argument, .operatorArgument:
            // As they were first: the variables in them, though known by now, connect what
            // comes of it with the rest (`components`).
            let first = origins[Int(id)]
            if c.restriction != .none { return simplify(restriction: c.restriction, resolved(first.a), resolved(first.b), c.kind, c.loc) }
            let result = match(first.a, first.b, c.kind, c.loc)
            // One side was `$T.ArrayLiteralElement` and there is a type for it now: a new
            // constraint, about what that is made of (getFixedTypeRecursive).
            if result == .unsolved, isReduced(origins[Int(id)].a) || isReduced(origins[Int(id)].b) {
                add(SwlConstraint(kind: c.kind, a: simplify(c.a), b: simplify(c.b), loc: c.loc))
                return .solved
            }
            return result
        case .conforms, .literal, .transitivelyConforms: return simplifyConformance(c)
        case .applicable:
            // With the arguments' types as they were when the call was made (opening).
            var call = c
            call.a = origins[Int(id)].a
            return simplifyApplicable(call)
        case .initializerParams: return isVariableOrMember(resolvedValue(c.a)) ? .unsolved : .solved
        case .disjunction: return simplifyDisjunction(id)
        case .member, .implicitMember: return simplifyMember(c)
        case .optionalObject: return simplifyOptionalObject(c)
        case .lvalueObject:
            let a = resolved(c.a)
            if isVariableOrMember(a) { return .unsolved }
            guard isLValue(a) else { return .failed }
            return match(types.typeOperand(a, 0), c.b, .equal, c.loc) == .failed ? .failed : later(.equal, types.typeOperand(a, 0), c.b, c.loc)
        case .defaultable, .fallback:
            return isVariableOrMember(resolved(c.a)) ? .unsolved : .solved
        case .checkedCast: return simplifyCast(c)
        case .chainBase: return simplifyChainBase(c)
        case .dynamicType:
            let b = resolvedValue(c.b)
            if isVariableOrMember(b) {
                // The other way, once the metatype is known.
                let a = resolvedValue(c.a)
                if isVariableOrMember(a) { return .unsolved }
                guard types.kind(a) == .metatype || types.kind(a) == .existentialMetatype else { return .failed }
                let instance = types.typeOperand(a, 0)
                if types.kind(a) == .metatype, isVariableOrMember(resolved(instance)) { return .unsolved }
                return later(.bind, instance, b, c.loc)
            }
            let type = types.kind(b) == .existential ? types.make(.existentialMetatype, 0, [b.id]) : types.metatype(b)
            require(.bind, c.a, type, c.loc)
            return failed ? .failed : .solved
        case .openedOf:
            let b = resolvedValue(c.b)
            if isVariableOrMember(b) { return .unsolved }
            guard types.kind(b) == .existential || types.kind(b) == .existentialMetatype else { return .failed }
            return later(.bind, c.a, types.opened(b, opening(c.loc.node)), c.loc)
        case .escaping:
            let b = resolvedValue(c.b)
            if isVariableOrMember(b) { return .unsolved }
            guard types.kind(b) == .function else { return .failed }
            return later(.bind, c.a, types.function(types.functionParams(b), result(b), throwing: throwsOperand(b), functionFlags(b).union(.escaping)), c.loc)
        case .closureBody, .tapBody, .statementBody, .patternBody: return .unsolved
        case .classLayout:
            let a = resolvedValue(c.a)
            if isVariableOrMember(a) { return .unsolved }
            if types.isTypeParameter(a) { return signature?.isClass(a) == true ? .solved : .failed }
            return sema.isClassArgument(a) ? .solved : .failed
        case .forEach: return simplifyForEach(c)
        case .arguments: return simplifyArguments(c)
        case .keyPath: return simplifyKeyPath(c)
        case .keyPathApplication: return simplifyKeyPathApplication(c)
        }
    }
    /// The number of an opened existential: of an argument, or of the base of a member.
    func opening(_ node: Int32, _ argument: Int = -1) -> Int32 { node &* 16 &+ Int32(min(argument, 14) + 1) }
    /// For a constraint that has turned into another.
    func later(_ kind: SwlConstraintKind, _ a: SwlType, _ b: SwlType, _ loc: SwlLoc) -> SwlMatchResult {
        require(kind, a, b, loc)
        return failed ? .failed : .solved
    }

    // MARK: Undoing

    func mark() -> SwlMark {
        SwlMark(trail: trail.count, vars: vars.count, constraints: constraints.count, choices: choices.count, overloads: overloads.count, typed: typed.count,
                matches: matches.count, openings: openings.count, preferred: preferred.count, forcedNodes: forcedNodes.count, defaulted: defaulted.count, targets: targets.count, restrictions: restrictions.count,
                scopeVars: scopeVars.count, scopeConstraints: scopeConstraints.count, score: score)
    }
    /// The time, for what comes after what: it doesn't go back when something is undone.
    var now: Int32 { undone + Int32(trail.count) }
    /// What a constraint said of a variable was taken back, and is said again now that this
    /// is undone: upstream puts it behind what the variable has (SolverTrail::Change::undo).
    /// Not so for a variable that had its type then (`except`: whose type goes now): what is
    /// said of that one stays as it is.
    private func sayAgain(_ id: Int, except: Int = -1, _ time: inout Int32) {
        if id >= origins.count { return }
        time += 1
        func hears(_ t: SwlType) -> Bool {
            guard let v = side(t) else { return true }
            return v != except && vars[v].fixed.isNone
        }
        origins[id].at = time
        if hears(origins[id].a) { origins[id].atA = time }
        if hears(origins[id].b) { origins[id].atB = time }
    }
    /// The variable that is one side of a constraint, or its optional or address.
    func side(_ t: SwlType) -> Int? {
        var t = t
        while !t.isNone, hasVariables(t) {
            if types.kind(t) == .variable { return find(index(t)) }
            if types.kind(t) == .lvalue { t = types.typeOperand(t, 0) } else if let inner = object(t) { t = inner } else { return nil }
        }
        return nil
    }
    /// The same for what depended on a variable that has no type any more.
    private func sayAgain(of v: Int, _ time: inout Int32) {
        work += varLists[v].count / 16
        for id in varLists[v].reversed() where states[Int(id)] != .retired || listNext[Int(id) + 1] >= 0 {
            let c = constraints[Int(id)]
            switch c.kind {
            case .bind, .equal, .bindParam, .subtype, .conversion, .argument, .operatorArgument, .optionalObject, .chainBase, .lvalueObject:
                let a = resolved(c.a), b = resolved(c.b)
                if isVariable(a) && index(a) != v || isVariable(b) && index(b) != v { sayAgain(Int(id), except: v, &time) }
            default: break
            }
        }
    }
    func undo(to m: SwlMark) {
        dropWork()
        var time = now
        defer { undone = time + 1 - Int32(trail.count) }
        while trail.count > m.trail {
            let e = trail.removeLast()
            let i = Int(e.index)
            switch e.op {
            case .fixed: vars[i].fixed = .none; if i < m.vars { sayAgain(of: i, &time) }
            case .parent:
                let stood = Int(vars[i].parent)
                classes[stood].removeLast(1 + classes[i].count)
                vars[i].parent = e.a
                if i < m.vars { sayAgain(of: i, &time) }
            case .options: vars[i].options = SwlVarOptions(rawValue: UInt8(e.a))
            case .literal: vars[i].literal = e.a
            case .overload: overloadIndex[e.index] = e.a < 0 ? nil : e.a
            case .added:
                leaveNode(Int(e.a), varLists[i].removeLast())
                vars[i].leftOut = SwlLeftOut()
            case .list:
                varLists[i].removeLast(varLists[i].count - Int(e.a))
                vars[i].leftOut = SwlLeftOut()
            case .state:
                if states[i] == .retired {
                    // Not if it only was in a part that was solved: it kept its place then.
                    if i < m.constraints, listNext[i + 1] < 0 { sayAgain(i, &time) }
                    if e.a != Int32(SwlConstraintState.retired.rawValue) { enterNodes(e.index) }
                }
                states[i] = SwlConstraintState(rawValue: UInt8(e.a))!
            // In front of what it was in front of, wherever that is now (SolverTrail::Change::undo).
            case .listed: lift(e.index); place(e.index, before: listNext[Int(e.a)] >= 0 ? e.a : 0)
            case .linked: vars[i].link = -1; vars[Int(e.a)].linked -= vars[i].linked
            case .types: constraints[i].a = SwlType(id: e.a); constraints[i].b = SwlType(id: e.b)
            case .local: localTypes[e.index] = e.a < 0 ? nil : SwlType(id: e.a)
            case .disabled: disabled[Int(e.index)][Int(e.a) >> 6] &= ~(1 << UInt64(e.a & 63))
            case .closureType: closureInfo[e.index] = e.a < 0 ? nil : SwlType(id: e.a)
            }
        }
        vars.removeLast(vars.count - m.vars)
        varLists.removeLast(varLists.count - m.vars)
        nodes.removeLast(nodes.count - m.vars)
        classes.removeLast(classes.count - m.vars)
        constraints.removeLast(constraints.count - m.constraints)
        origins.removeLast(origins.count - m.constraints)
        if mentionsFrom.count > m.constraints {
            mentions.removeLast(mentions.count - Int(mentionsFrom[m.constraints]))
            mentionsFrom.removeLast(mentionsFrom.count - m.constraints)
        }
        states.removeLast(states.count - m.constraints)
        for id in m.constraints..<max(m.constraints, listNext.count - 1) { lift(Int32(id)) }
        listNext.removeLast(listNext.count - 1 - m.constraints)
        listBefore.removeLast(listBefore.count - 1 - m.constraints)
        while let last = conversionSets.last, last >= m.constraints { conversionSets.removeLast() }
        choices.removeLast(choices.count - m.choices)
        // The next set with such a number is another one.
        if disabled.count > m.choices { disabled.removeLast(disabled.count - m.choices) }
        if analyses.count > m.choices { analyses.removeLast(analyses.count - m.choices) }
        if Int(newestAnalysed) >= m.vars {
            for i in analyses.indices where Int(analyses[i].newest) >= m.vars { analyses[i] = SwlAnalysis() }
            newestAnalysed = Int32(m.vars) - 1
        }
        overloads.removeLast(overloads.count - m.overloads)
        typed.removeLast(typed.count - m.typed)
        matches.removeLast(matches.count - m.matches)
        openings.removeLast(openings.count - m.openings)
        preferred.removeLast(preferred.count - m.preferred)
        forcedNodes.removeLast(forcedNodes.count - m.forcedNodes)
        defaulted.removeLast(defaulted.count - m.defaulted)
        targets.removeLast(targets.count - m.targets)
        restrictions.removeLast(restrictions.count - m.restrictions)
        scopeVars.removeLast(max(0, scopeVars.count - m.scopeVars))
        scopeConstraints.removeLast(max(0, scopeConstraints.count - m.scopeConstraints))
        score = m.score
        failed = isTooComplex
        dropWork()
    }

    func setLocal(_ decl: SwlDecl, _ type: SwlType) {
        trail.append(SwlTrail(op: .local, index: decl.id, a: localTypes[decl.id]?.id ?? -1))
        localTypes[decl.id] = type
    }
    func setClosureType(_ closure: Int32, _ type: SwlType) {
        trail.append(SwlTrail(op: .closureType, index: closure, a: closureInfo[closure]?.id ?? -1))
        closureInfo[closure] = type
    }
    func add(_ o: SwlOverload) {
        trail.append(SwlTrail(op: .overload, index: o.loc.node, a: overloadIndex[o.loc.node] ?? -1))
        overloadIndex[o.loc.node] = Int32(overloads.count)
        overloads.append(o)
    }
    func overload(at node: Int32) -> SwlOverload? { overloadIndex[node].map { overloads[Int($0)] } }
    func disable(_ list: Int32, _ choice: Int) {
        if isDisabled(list, choice) { return }
        while disabled.count <= Int(list) { disabled.append([]) }
        if disabled[Int(list)].isEmpty { disabled[Int(list)] = [UInt64](repeating: 0, count: (choices[Int(list)].count + 63) / 64) }
        disabled[Int(list)][choice >> 6] |= 1 << UInt64(choice & 63)
        trail.append(SwlTrail(op: .disabled, index: list, a: Int32(choice)))
    }
    func isDisabled(_ list: Int32, _ choice: Int) -> Bool {
        guard Int(list) < disabled.count, choice >> 6 < disabled[Int(list)].count else { return false }
        return disabled[Int(list)][choice >> 6] >> UInt64(choice & 63) & 1 != 0
    }
    func disabledBits(_ list: Int32) -> [UInt64] { Int(list) < disabled.count ? disabled[Int(list)] : [] }

    /// Nothing is left of the last expression.
    func reset() {
        vars.removeAll(keepingCapacity: true); varLists.removeAll(keepingCapacity: true)
        nodes.removeAll(keepingCapacity: true); classes.removeAll(keepingCapacity: true); mentions.removeAll(keepingCapacity: true); mentionsFrom.removeAll(keepingCapacity: true)
        constraints.removeAll(keepingCapacity: true); origins.removeAll(keepingCapacity: true); states.removeAll(keepingCapacity: true)
        choices.removeAll(keepingCapacity: true); overloads.removeAll(keepingCapacity: true); typed.removeAll(keepingCapacity: true)
        matches.removeAll(keepingCapacity: true); openings.removeAll(); preferred.removeAll(keepingCapacity: true); defaulted.removeAll(); forcedNodes.removeAll(); saved.removeAll(); callees.removeAll(); targets.removeAll(); restrictions.removeAll()
        trail.removeAll(keepingCapacity: true); dropWork()
        listNext = [0]; listBefore = [0]; conversionSets.removeAll(keepingCapacity: true); lookedEarly = nil
        scopeVars.removeAll(keepingCapacity: true); scopeConstraints.removeAll(keepingCapacity: true)
        localTypes = givenTypes; overloadIndex.removeAll(); chainBases.removeAll(); early.removeAll(); isReported = false; closureInfo.removeAll(); disabled.removeAll(); analyses.removeAll(); newestAnalysed = -1; chains.removeAll()
        outermost = -1; unwrapped = -1; levels.removeAll(); sawOpenInout = false
        serials = 0; undone = 0; score = SwlScore(); bestScore = nil; failed = false; work = 0; isTooComplex = false; depth = 0
    }
}
