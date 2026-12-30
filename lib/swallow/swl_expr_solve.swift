// The search for the types of an expression. After lib/Sema's CSStep.cpp and
// CSSolver.cpp (swl_expr.swift).
//
// `solve` works on the variables and constraints in scope. It simplifies, and if what is
// left falls apart into components that have no variable in common it does them one by
// one, so that their choices don't multiply. Otherwise it takes one step: a variable is
// given a type, one of a set of overloads is chosen, or a closure's body is solved. Where
// a step has more than one possibility each is tried on top of the same state, which is
// then undone; every way that works becomes a SwlSolution. The open choices are a list of
// SwlSteps, not calls in calls.
//
// A closure's body doesn't join the expression's system. When nothing else is left, its
// statements are checked in order, each as a system of its own that shares the
// variables it mentions, and what is found is put into the state for good
// (swl_stmt_check.swift).

#if SWL_TRACE
/// A place in the source: what is in it is traced.
nonisolated(unsafe) var swlTracedPlace = -1
nonisolated(unsafe) var swlTraces = false
#endif

/// One way to give every variable in scope a type.
struct SwlSolution {
    /// What it adds to the score.
    var score = SwlScore()
    var fixed: [(variable: Int32, type: SwlType)] = []
    var overloads: [SwlOverload] = []
    var typed: [(node: Int32, type: SwlType)] = []
    var matches: [SwlMatch] = []
    var openings: [SwlOpening] = []
    var targets: [SwlGoal] = []
    var forced: [Int32] = []
    var defaulted: [Int32] = []
    var restrictions: [(from: SwlType, to: SwlType, how: SwlRestriction)] = []
    var locals: [(decl: Int32, type: SwlType)] = []
    var closures: [(closure: Int32, type: SwlType)] = []
    /// Types that ranking compares, by where they are.
    var preferred: [(serial: Int32, isConstructor: Bool, type: SwlType)] = []
}

/// An expression and what it is for.
struct SwlGoal {
    enum Purpose: UInt8 { case unused, initialization, returned, closureResult, branch, condition, thrown, argument, sequence, compared, subject }
    var node: Int32
    var wanted = SwlType.none
    var purpose = Purpose.unused
    /// What its value is bound to, or -1.
    var pattern: Int32 = -1
    /// The `for` statement whose sequence it is, or -1.
    var loop: Int32 = -1
    /// `if let`: the pattern is for what is in the optional.
    var isOptional = false
    /// The default value of a parameter whose type parameters it can say: they are open.
    var opensParameters = false
    /// That of an `@autoclosure` parameter.
    var isAutoclosure = false
    /// `some P` where it is defined: the type as written; `wanted` has what is behind it.
    var opaque = SwlType.none
    /// The type of the `if` or `switch` expression that this is a branch of.
    var whole = SwlType.none
    /// It is in a closure or an `if` expression that is part of another goal's expression.
    var isNested = false
    /// The closure it is in, or -1.
    var closure: Int32 = -1
}

/// What the search is for: solutions of what is in scope, as changes since `base`.
struct SwlSearch {
    var base: SwlMark
    var solutions: [SwlSolution] = []
}

/// Variables that have nothing to do with the rest, and what is known of them.
struct SwlPart { var vars: [Int32] = []; var constraints: [Int32] = [] }

/// A place in the search from which there is more than one way to go on.
class SwlStep {
    /// Undoes what was tried last and tries the next thing. False when there is nothing
    /// left; what it was all for is the last of `goals`.
    func next(_ c: SwlExprChecker, _ goals: inout [SwlSearch]) -> Bool { false }
}

/// One type after the other for a variable.
final class SwlBindingStep: SwlStep {
    let variable: Int
    var producer: SwlExprChecker.Producer
    var at = 0
    let start: Int
    var sawLiteral = false
    var tried: SwlMark?

    init(_ variable: Int, _ producer: SwlExprChecker.Producer, _ goal: SwlSearch) {
        self.variable = variable
        self.producer = producer
        start = goal.solutions.count
    }
    override func next(_ c: SwlExprChecker, _ goals: inout [SwlSearch]) -> Bool {
        if let tried { c.undo(to: tried) }
        tried = nil
        let any = goals[goals.count - 1].solutions.count > start
        while true {
            while at < producer.round.count {
                let b = producer.round[at]
                at += 1
                if c.isTooComplex { return false }
                if any, b.literal >= 0, !sawLiteral { return false }
                if any, b.kind == .fallback, b.source >= 0, [.defaultable, .fallback].contains(c.constraints[Int(b.source)].kind) { continue }
                if b.literal >= 0 { sawLiteral = true }
                let m = c.mark()
                c.bind(variable, b)
                if !c.failed { tried = m; return true }
                c.undo(to: m)
            }
            if any || !c.nextRound(&producer) { return false }
            at = 0
        }
    }
}

/// One part after the other, then all together.
final class SwlPartsStep: SwlStep {
    let parts: [SwlPart]
    /// Which part is next: those with fewer lists of choices first, and of two that are
    /// equal in that the later one, as in swiftc. If a small part can't be solved, what a
    /// large one costs is saved.
    let order: [Int]
    var solved = 0
    var found: [[SwlSolution]]
    var isRunning = false
    var vars: [Int32] = [], constraints: [Int32] = []
    var score = SwlScore()
    var best: SwlScore?

    init(_ parts: [SwlPart], choices: [Int]) {
        self.parts = parts
        found = [[SwlSolution]](repeating: [], count: parts.count)
        order = parts.indices.sorted { choices[$0] != choices[$1] ? choices[$0] < choices[$1] : $0 > $1 }
    }

    /// Upstream puts the parts' constraints back one part after the other (SplitterStep::resume).
    private func regroup(_ c: SwlExprChecker) {
        var part: [Int32: Int] = [:], lists = [[Int32]](repeating: [], count: parts.count)
        for i in parts.indices { for id in parts[i].constraints { part[id] = i } }
        for id in c.inOrder(Array(part.keys)) { lists[part[id]!].append(id) }
        for list in lists { for id in list { c.lift(id); c.place(id, before: 0) } }
    }
    override func next(_ c: SwlExprChecker, _ goals: inout [SwlSearch]) -> Bool {
        if isRunning {
            var goal = goals.removeLast()
            c.undo(to: goal.base)
            c.scopeVars = vars
            c.scopeConstraints = constraints
            c.score = score
            c.bestScore = best
            isRunning = false
            if solved + 1 == parts.count || goal.solutions.isEmpty { regroup(c) }
            if goal.solutions.isEmpty || c.isTooComplex { c.failed = true; return false }
            c.filter(&goal.solutions, minimize: true)
            found[order[solved]] = goal.solutions
            solved += 1
        }
        if solved < parts.count {
            vars = c.scopeVars
            constraints = c.scopeConstraints
            score = c.score
            best = c.bestScore
            c.scopeVars = parts[order[solved]].vars
            c.scopeConstraints = parts[order[solved]].constraints
            // What is worse already with the score so far isn't looked for in a part either.
            goals.append(SwlSearch(base: c.mark()))
            isRunning = true
            return true
        }
        for part in parts { for id in part.constraints { c.retire(id, keepsPlace: true) } }
        // Every combination, unless there are too many.
        var at = [Int](repeating: 0, count: found.count)
        while true {
            let m = c.mark()
            for (i, s) in found.enumerated() { c.commit(s[at[i]]) }
            #if SWL_TRACE
            c.trace("parts \(found.map(\.count)) at \(at) failed \(c.failed) worse \(c.isWorse)")
            #endif
            if !c.failed, !c.isWorse {
                c.found(&goals[goals.count - 1])
                if c.isTooComplex { return false }
            }
            c.undo(to: m)
            var i = found.count - 1
            while i >= 0 { at[i] += 1; if at[i] < found[i].count { break }; at[i] = 0; i -= 1 }
            if i < 0 { return false }
        }
    }
}

extension SwlExprChecker {
    static let maxDepth = 600
    static let maxSolutions = 4096

    fileprivate var isWorse: Bool { if let bestScore { return bestScore < score }; return false }

    /// Finds the solutions for what is in scope. The steps with more than one way to go on
    /// are in a list instead of on the stack: an expression can have hundreds of them.
    func solve(_ out: inout [SwlSolution], _ base: SwlMark) {
        var steps: [SwlStep] = []
        var goals = [SwlSearch(base: base)]
        let outer = depth
        defer { depth = outer }
        while true {
            depth = outer + steps.count + 1
            if depth > SwlExprChecker.maxDepth { isTooComplex = true; failed = true }
            if let step = advance(&goals[goals.count - 1]) { steps.append(step) }
            // Back to the last step that has something left to try.
            while let step = steps.last {
                depth = outer + steps.count
                if step.next(self, &goals) { break }
                steps.removeLast()
            }
            if steps.isEmpty { break }
        }
        out += goals[0].solutions
    }
    /// Goes on for as long as there is only one way to; then says what the ways are, or
    /// nil after a solution or if there is none.
    private func advance(_ goal: inout SwlSearch) -> SwlStep? {
        while true {
            simplifyAll()
            if failed || isWorse { return nil }
            work += 1
            if work > sema.workLimit { isTooComplex = true; failed = true; return nil }
            if let id = selectCaptures() {
                retire(id)
                openCaptures(constraints[Int(id)])
                if failed { return nil }
                continue
            }
            contractParameters()
            let parts = components()
            if parts.count > 1 {
                return SwlPartsStep(parts, choices: parts.map { $0.constraints.reduce(0) { constraints[Int($1)].kind == .disjunction ? $0 + 1 : $0 } })
            }
            let best = bestBindings()
            #if SWL_TRACE
            trace("state")
            for id in inOrder(scopeConstraints) where states[Int(id)] != .retired { trace("  " + text(constraints[Int(id)])) }
            if let best { trace("  best $\(best.variable): " + best.bindings.map { sema.text(simplify($0.type)) }.joined(separator: ", ") + " exact \(best.exactCount)") }
            #endif
            if let best, best.exactCount == 1 {
                if best.bindings.count == 1, best.defaults.isEmpty, !best.literals.contains(where: \.isViable) {
                    bind(best.variable, best.bindings[0])
                    // Nothing came of it: the same would be tried for ever.
                    if Int(vars[best.variable].parent) == best.variable, vars[best.variable].fixed.isNone { failed = true }
                    if failed { return nil }
                    continue
                }
                return SwlBindingStep(best.variable, producer(best), goal)
            }
            if let (id, favored) = selectDisjunction(), best == nil || !isFavored(best!, overDisjunction: id) { return choiceStep(id, favored) }
            if failed { return nil }
            if let id = selectBody(), best == nil || isDelayedKeyPath(best!) {
                retire(id)
                solveBody(constraints[Int(id)])
                if failed { return nil }
                continue
            }
            if let best { return SwlBindingStep(best.variable, producer(best), goal) }
            if !allowsFree {
                if scopeVars.contains(where: { Int(vars[Int($0)].parent) == Int($0) && vars[Int($0)].fixed.isNone }) { return nil }
                if scopeConstraints.contains(where: { states[Int($0)] != .retired }) { return nil }
            }
            found(&goal)
            #if SWL_TRACE
            trace("SOLUTION \(score.w0) \(score.w1) \(score.w2) \(score.w3) \(score.w4)")
            #endif
            return nil
        }
    }
    /// The state is a solution.
    @inline(never) fileprivate func found(_ goal: inout SwlSearch) {
        if goal.solutions.count >= SwlExprChecker.maxSolutions { isTooComplex = true; failed = true; return }
        goal.solutions.append(solution(goal.base))
        if bestScore == nil || score < bestScore! { bestScore = score }
    }
    private func isDelayedKeyPath(_ s: SwlBindingSet) -> Bool { isKeyPath(s) && isDelayed(s) }

    #if SWL_TRACE
    // For tools/swallow/oracle: SWL_TRACE is never defined for Wiffer.
    func trace(_ line: @autoclosure () -> String) { if swlTraces { print(String(repeating: " ", count: min(depth, 40)) + line()) } }
    func text(_ c: SwlConstraint) -> String {
        var out = "\(c.kind) " + sema.text(simplify(c.a))
        if !c.b.isNone { out += " -> " + sema.text(simplify(c.b)) }
        if c.proto >= 0 { out += " : " + types.text(sema.decls[Int(c.proto)].name) }
        if !c.name.isEmpty { out += " ." + types.text(c.name) }
        if c.kind == .disjunction { out += " of \(choices[Int(c.extra)].count)" }
        return out + " @\(body[c.loc.node].start)"
    }
    #endif

    // MARK: Components

    /// A closure's parameter and what its body sees of it are one variable as soon as it
    /// can't be `inout`: it doesn't wait for the body then (upstream's `contractEdges`).
    @inline(never) private func contractParameters() {
        for i in scopeConstraints.indices {
            let id = scopeConstraints[i]
            if constraints[Int(id)].kind != .bindParam || states[Int(id)] == .retired { continue }
            let a = resolved(constraints[Int(id)].a), b = resolved(constraints[Int(id)].b)
            if !isVariable(a) || !isVariable(b) { continue }
            if options(a).contains(.inout) {
                let types = parameterBindings(of: index(a))
                if types.isEmpty || types.contains(where: { isInout($0) }) { continue }
            }
            retire(id)
            merge(index(a), index(b), activates: false)
        }
    }

    @inline(never) private func components() -> [SwlPart] {
        // The number of a variable in `up`, or -1.
        var place = [Int32](repeating: -1, count: vars.count)
        var open: [Int32] = []
        for v in scopeVars {
            if Int(vars[Int(v)].parent) != Int(v) || !vars[Int(v)].fixed.isNone || place[Int(v)] >= 0 { continue }
            place[Int(v)] = Int32(open.count)
            open.append(v)
        }
        work += open.count / 4 + 1
        var up = Array(open.indices), groups = open.count, isLoose = false
        func root(_ i: Int) -> Int { var i = i; while up[i] != i { up[i] = up[up[i]]; i = up[i] }; return i }
        // The root is the first of its group: one of `open`, if there is any in it.
        func join(_ i: Int, _ j: Int) {
            let a = root(i), b = root(j)
            if a == b { return }
            up[max(a, b)] = min(a, b)
            if max(a, b) < open.count { groups -= 1 }
        }
        var live: [(id: Int32, at: Int)] = []
        for id in scopeConstraints where states[Int(id)] != .retired {
            var first = -1
            forEachVariable(of: constraints[Int(id)]) { v in
                let i = Int(place[v])
                if i < 0 { return }
                if first < 0 { first = i } else { join(first, i) }
            }
            if first < 0 { isLoose = true }
            live.append((id, first))
        }
        // What follows only joins, and most states are of one part already.
        if groups < 2, !isLoose { return [] }
        // What a variable was given still connects what was said of it, as upstream has it:
        // after `$E := Int?` both `$a -> $E` and `$b -> $E` are of one part.
        var fixedVars: [Int] = []
        if open.count > 1 || isLoose {
            for v in scopeVars where Int(vars[Int(v)].parent) == Int(v) && !vars[Int(v)].fixed.isNone {
                place[Int(v)] = Int32(open.count + fixedVars.count)
                fixedVars.append(Int(v))
            }
            up += open.count..<open.count + fixedVars.count
        }
        /// Joins with the variables that a type is written with, each as the one it was joined with.
        func connect(_ i: Int, _ t: SwlType) {
            func one(_ v: Int) { work += 1; let k = place[find(v)]; if k >= 0 { join(i, Int(k)) } }
            variables(writtenIn: t, one)
        }
        for (i, v) in fixedVars.enumerated() { connect(open.count + i, vars[v].fixed) }
        if !fixedVars.isEmpty {
            for (id, first) in live where first >= 0 {
                if groups < 2, !isLoose { return [] }
                connect(first, origins[Int(id)].a)
                connect(first, origins[Int(id)].b)
            }
            // `[B] -> [$E]`, with a type for `$E` by now, is of the part that `$E` is of.
            for i in live.indices where live[i].at < 0 && ![.closureBody, .tapBody, .statementBody, .patternBody].contains(constraints[Int(live[i].id)].kind) {
                let origin = origins[Int(live[i].id)]
                var first = -1
                variables(writtenIn: origin.a) { if first < 0 { first = Int(place[find($0)]) } }
                variables(writtenIn: origin.b) { if first < 0 { first = Int(place[find($0)]) } }
                if first < 0 { continue }
                live[i].at = first
                connect(first, origin.a)
                connect(first, origin.b)
            }
        }
        if groups < 2, !isLoose { return [] }
        // A part for each group with something open or a constraint, in the order of their
        // first variables, and for each constraint without any.
        var isPart = [Bool](repeating: false, count: up.count), count = 0
        func need(_ i: Int) { if !isPart[root(i)] { isPart[root(i)] = true; count += 1 } }
        for i in open.indices { need(i) }
        for (_, at) in live { if at < 0 { count += 1 } else { need(at) } }
        if count < 2 { return [] }
        var out: [SwlPart] = [], index = [Int](repeating: -1, count: up.count)
        for v in scopeVars {
            let i = Int(place[find(Int(v))])
            if i < 0 || !isPart[root(i)] { continue }
            let r = root(i)
            if index[r] < 0 { index[r] = out.count; out.append(SwlPart()) }
            out[index[r]].vars.append(v)
        }
        for (id, at) in live { if at >= 0 { out[index[root(at)]].constraints.append(id) } }
        for (id, at) in live where at < 0 { out.append(SwlPart(constraints: [id])) }
        return out
    }
    /// The variables that a type is written with, also those that have a type.
    private func variables(writtenIn t: SwlType, _ f: (Int) -> Void) {
        if t.id < 0 || !hasVariables(t) { return }
        if let list = types.variables(of: t) { for at in list { f(Int(types.variableLists[at])) }; return }
        var stack = [t]
        while let next = stack.popLast() {
            if !hasVariables(next) { continue }
            if types.kind(next) == .variable { f(self.index(next)) } else { work += 1; types.forEachOperand(next) { stack.append($0) } }
        }
    }
    /// The variables that a constraint connects; a closure's also with those of what it uses.
    private func forEachVariable(of c: SwlConstraint, _ f: (Int) -> Void) {
        varsOfConstraint(c, f)
        if c.kind == .closureBody || c.kind == .fallback {
            let i = c.kind == .closureBody ? c.extra : isVariable(simplify(c.a)) ? vars[index(simplify(c.a))].closure : -1
            if i >= 0 {
                let closure = body.closures[Int(i)]
                for d in closure.captures { if let t = localTypes[d.id] { variables(in: t, f) } }
                // `[x]`, `[n = x + 1]`: worked out before the body.
                var stack = closure.captureList.map(\.value)
                while let at = stack.popLast() {
                    if body[at].kind == .declRef, body[at].decl >= 0, let t = localTypes[body[at].decl] { variables(in: t, f) }
                    if body[at].kind == .closure { stack += body.closures[Int(body[at].value)].captureList.map(\.value) }
                    stack += body.children(at)
                }
            }
        }
        if tapUses.isEmpty { return }
        // What a string interpolates decides its part, not the type of the string.
        func uses(_ tap: Int32) { for d in tapUses[tap] ?? [] { if let t = localTypes[d] { variables(in: t, f) } } }
        if c.kind == .tapBody || c.kind == .statementBody { uses(c.extra) } else { varsOfConstraint(c) { if vars[$0].isTap { uses(vars[$0].closure) } } }
    }

    // MARK: Solutions

    /// What the type that a member was found in was open with.
    private func prefer(_ o: SwlOverload, _ out: inout SwlSolution) {
        guard o.baseSerial > 0, let parent = sema.decls[Int(o.choice.decl)].parent else { return }
        for (i, type) in sema.contextSubstitution(of: parent, for: o.base).args.enumerated() { out.preferred.append((o.baseSerial + Int32(i), false, type)) }
    }

    /// The state as an answer: everything since `base`, without variables. Each type in it
    /// goes through `settled`, also one in a goal: after `undo` the number of a variable
    /// made since `base` means nothing, or another one.
    func solution(_ base: SwlMark) -> SwlSolution {
        var out = SwlSolution(score: score - base.score)
        work += (typed.count - base.typed + overloads.count - base.overloads) / 4
        // Only while looking for what is wrong is there anything unknown left.
        func settled(_ t: SwlType) -> SwlType {
            // Both ways to write an `inout` parameter come up then, and are the same solution.
            let t = opensInout ? flagged(simplify(t)) : simplify(t)
            guard allowsFree, hasVariables(t) else { return t }
            return types.transform(t, only: .hasVariable) { self.types.kind($0) == .variable && self.index($0) >= base.vars ? .error : nil }
        }
        for v in scopeVars {
            let type = settled(types.variable(Int(v)))
            let isConstructor = vars[Int(v)].loc.part == .constructor
            if vars[Int(v)].options.contains(.subtype) || isConstructor { out.preferred.append((vars[Int(v)].serial, isConstructor, type)) }
            if Int(v) < base.vars { out.fixed.append((v, type)) }
        }
        // What only the statements inside mention, `{ if $0 == x { 1 } else { 2 } }`: a
        // variable from around it that wasn't in scope when this search began.
        if isNested {
            work += (trail.count - base.trail) / 16
            for e in trail[base.trail...] where (e.op == .fixed || e.op == .parent) && Int(e.index) < base.vars && !scopeVars.contains(e.index) {
                out.fixed.append((e.index, settled(types.variable(Int(e.index)))))
            }
        }
        for var o in overloads[base.overloads...] {
            o.type = settled(o.type)
            o.choice.base = o.choice.base.isNone ? .none : settled(o.choice.base)
            if !o.base.isNone { o.base = settled(o.base) }
            if !o.opened.isNone { o.opened = settled(o.opened) }
            o.args = o.args.map { settled($0) }
            prefer(o, &out)
            out.overloads.append(o)
        }
        // Those from before that are open here: `Set([x]).filter { $0 == nil }`, what is a set of
        // when only the closure is left.
        var open: [Int] = []
        for i in 0..<base.overloads where overloads[i].baseSerial > 0 { open.append(i) }
        work += base.overloads / 64
        if !open.isEmpty {
            var isHere = [Bool](repeating: false, count: vars.count)
            for v in scopeVars { isHere[Int(v)] = true }
            for i in open {
                var o = overloads[i]
                guard types.contains(o.base, { self.types.kind($0) == .variable && self.index($0) < isHere.count && isHere[self.index($0)] }) else { continue }
                o.base = settled(o.base)
                prefer(o, &out)
            }
        }
        // A part's variables are the solution's as well, like those it had already.
        out.preferred += preferred[base.preferred...]
        out.preferred.sort { $0.serial < $1.serial }
        var count = 0
        for i in out.preferred.indices where count == 0 || out.preferred[count - 1].serial != out.preferred[i].serial {
            out.preferred[count] = out.preferred[i]
            count += 1
        }
        out.preferred.removeLast(out.preferred.count - count)
        for t in typed[base.typed...] { out.typed.append((t.node, settled(t.type))) }
        for var m in matches[base.matches...] { m.function = settled(m.function); out.matches.append(m) }
        for var o in openings[base.openings...] { o.existential = settled(o.existential); out.openings.append(o) }
        for var t in targets[base.targets...] {
            if !t.wanted.isNone { t.wanted = settled(t.wanted) }
            if !t.whole.isNone { t.whole = settled(t.whole) }
            out.targets.append(t)
        }
        out.forced = Array(forcedNodes[base.forcedNodes...])
        out.defaulted = Array(defaulted[base.defaulted...])
        for r in restrictions[base.restrictions...] {
            let from = settled(r.from), to = settled(r.to)
            if !out.restrictions.contains(where: { $0.from == from && $0.to == to && $0.how == r.how }) { out.restrictions.append((from, to, r.how)) }
        }
        var seenLocals: [Int32] = [], seenClosures: [Int32] = []
        for e in trail[base.trail...] {
            if e.op == .local, !seenLocals.contains(e.index) { seenLocals.append(e.index); out.locals.append((e.index, settled(localTypes[e.index]!))) }
            if e.op == .closureType, !seenClosures.contains(e.index) { seenClosures.append(e.index); out.closures.append((e.index, settled(closureInfo[e.index]!))) }
        }
        return out
    }

    /// Makes an answer part of the state.
    func commit(_ s: SwlSolution, addingScore: Bool = true) {
        for (v, type) in s.fixed where vars[Int(v)].fixed.isNone {
            let root = find(Int(v))
            if !vars[root].fixed.isNone { continue }
            let type = simplify(type)
            if isVariable(type) { merge(root, find(index(type))); continue }
            assign(root, type)
        }
        for o in s.overloads { add(o) }
        typed += s.typed
        matches += s.matches
        openings += s.openings
        preferred += s.preferred
        targets += s.targets
        forcedNodes += s.forced
        defaulted += s.defaulted
        restrictions += s.restrictions
        for (d, t) in s.locals { setLocal(sema.decls[Int(d)], t) }
        for (c, t) in s.closures { setClosureType(c, t) }
        if addingScore { score = score + s.score }
    }

    /// What was found before the search began has variables in it, which have types now.
    private func simplifyState() {
        // Only a closure's parameters can be `inout` without saying so. From here on they do,
        // wherever its type is a part of another.
        if closureInfo.contains(where: { types.functionParams(simplify($0.value)).contains { !$0.flags.contains(.inout) && isInout($0.type) } }) {
            for i in vars.indices where !vars[i].fixed.isNone { vars[i].fixed = flagged(simplify(vars[i].fixed)) }
            for (closure, type) in closureInfo.sorted(by: { $0.key < $1.key }) { closureInfo[closure] = flagged(simplify(type)) }
            for (d, type) in localTypes.sorted(by: { $0.key < $1.key }) { localTypes[d] = flagged(simplify(type)) }
            for i in overloads.indices { overloads[i].type = flagged(simplify(overloads[i].type)) }
            for i in matches.indices { matches[i].function = flagged(simplify(matches[i].function)) }
            for i in typed.indices { typed[i].type = flagged(simplify(typed[i].type)) }
        }
        for i in overloads.indices {
            overloads[i].type = simplify(overloads[i].type)
            if !overloads[i].choice.base.isNone { overloads[i].choice.base = simplify(overloads[i].choice.base) }
            if !overloads[i].base.isNone { overloads[i].base = simplify(overloads[i].base) }
            if !overloads[i].opened.isNone { overloads[i].opened = simplify(overloads[i].opened) }
            overloads[i].args = overloads[i].args.map { simplify($0) }
        }
        for i in matches.indices { matches[i].function = simplify(matches[i].function) }
        for i in openings.indices { openings[i].existential = simplify(openings[i].existential) }
        for i in restrictions.indices { restrictions[i].from = simplify(restrictions[i].from); restrictions[i].to = simplify(restrictions[i].to) }
        for i in typed.indices { typed[i].type = simplify(typed[i].type) }
    }

    // MARK: Steps

    @inline(never) fileprivate func bind(_ v: Int, _ b: SwlBinding) {
        work += 1
        // Also `[…]?`, where there is a `nil` too.
        let type = b.literal >= 0 || isUnbound(b.type) ? openUnbounds(in: b.type, vars[v].loc) : b.type
        if failed { return }
        if b.source >= 0, constraints[Int(b.source)].kind == .defaultable { defaulted.append(constraints[Int(b.source)].loc.node) }
        require(.bind, types.variable(v), type, vars[v].loc)
    }

    /// The closure or string to look into next: the first in the source.
    @inline(never) private func selectBody() -> Int32? {
        var best: Int32?
        for id in scopeConstraints where states[Int(id)] != .retired && [.closureBody, .tapBody, .statementBody, .patternBody].contains(constraints[Int(id)].kind) {
            if best == nil || body[constraints[Int(id)].loc.node].start < body[constraints[Int(best!)].loc.node].start { best = id }
        }
        return best
    }

    // MARK: Whole expressions

    /// The variables of what is around that a new expression mentions. Not a part of
    /// solveNested, whose frame is on the stack once for each closure in a closure.
    @inline(never) private func outerVariables(before first: Int, parts: Int) -> [Int32] {
        var outer: Set<Int> = []
        for id in scopeConstraints { forEachVariable(of: constraints[Int(id)]) { if $0 < first { outer.insert($0) } } }
        // `let y = x` with a parameter whose type isn't known has no constraint for it.
        for k in parts..<typed.count { variables(in: simplify(typed[k].type)) { if $0 < first { outer.insert($0) } } }
        return outer.sorted().map { Int32($0) }
    }

    /// Checks one expression in the middle of a closure's body: what it finds becomes
    /// part of the state around it.
    /// With `joined` it is the types of an expression's branches, with nothing of what is
    /// around it: they decide what they have in common by themselves (upstream's TypeJoinExpr).
    func solveNested(_ given: SwlGoal, joined: SwlConstraint? = nil) {
        var target = given
        let savedVars = scopeVars, savedConstraints = scopeConstraints, savedFloor = floor, savedBest = bestScore, savedScore = score
        scopeVars = []
        scopeConstraints = []
        floor = Int32(constraints.count)
        bestScore = nil
        score = SwlScore()
        let firstVar = Int32(vars.count)
        let hadParts = typed.count
        if let c = joined {
            require(branchTypes.count == 1 ? .conversion : .equal, join(branchTypes, SwlLoc(node: c.extra)), c.a, c.loc)
            simplifyAll()
        } else { generate(&target) }
        if types.overflowed { failed = true }
        target.isNested = true
        if joined == nil { targets.append(target) }
        var solutions: [SwlSolution] = []
        if !failed {
            scopeVars = outerVariables(before: Int(firstVar), parts: hadParts) + scopeVars
            let m = mark()
            // Everything since the expression began is part of the state already.
            solve(&solutions, m)
            undo(to: m)
            if isTooComplex { solutions = [] }
            filter(&solutions, minimize: true)
        }
        let used = scopeConstraints
        scopeVars = savedVars
        scopeConstraints = savedConstraints
        floor = savedFloor
        bestScore = savedBest
        let added = score
        score = savedScore
        guard solutions.count == 1 else { failed = true; return }
        for id in used where states[Int(id)] != .retired { retire(id) }
        commit(solutions[0], addingScore: false)
        // What a statement converts says nothing about what is around the closure
        // (upstream's updateScoreAfterConjunction).
        score.add(.hole, added[.hole] + solutions[0].score[.hole])
        score.add(.unavailable, added[.unavailable] + solutions[0].score[.unavailable])
        simplifyAll()
        if target.pattern >= 0, !failed, let type = typed.last(where: { $0.node == target.node })?.type { bind(pattern: target.pattern, simplify(patternType(target, simplify(type)))) }
    }

    /// Checks an expression, or an expression with the pattern it is bound to, and rewrites
    /// it. False if it is wrong.
    @discardableResult
    func run(_ given: SwlGoal) -> Bool {
        var target = given
        if isNested {
            if !failed { solveNested(target) }
            return !failed
        }
        reset()
        hasPatternBody = false
        outermost = target.node
        #if SWL_TRACE
        swlTraces = Int(body[target.node].start) <= swlTracedPlace && swlTracedPlace <= Int(body[target.node].end)
        #endif
        generate(&target)
        if types.overflowed { failed = true }
        var solutions: [SwlSolution] = []
        if !failed {
            let m = mark(), fresh = worklist
            solve(&solutions, m)
            undo(to: m)
            // `b ? { $0 += 1 } : nil`: that `$0` isn't `inout` yet keeps the closure from what
            // is wanted. swiftc finds the type when it looks for what is wrong.
            if solutions.isEmpty, sawOpenInout, !isTooComplex, !isReported, !types.overflowed {
                analyses.removeAll()
                newestAnalysed = -1
                worklist = fresh
                opensInout = true
                solve(&solutions, m)
                opensInout = false
                undo(to: m)
            }
            if isTooComplex { solutions = [] }
            #if SWL_TRACE
            trace("solutions \(solutions.count) of \(body[target.node].kind), too complex \(isTooComplex)")
            #endif
            filter(&solutions, minimize: false)
        }
        totalWork += work
        mostWork = max(mostWork, work)
        if solutions.count == 1 {
            commit(solutions[0])
            targets.append(target)
            simplifyState()
            // Each part can be small enough and what is made of them too large.
            if types.overflowed {
                types.overflowed = false
                if target.pattern >= 0 { poison(target.pattern) }
                body[target.node].type = .error
                fail(target.node, "this expression's type is too large")
                return false
            }
            apply()
            if types.overflowed { types.overflowed = false; fail(target.node, "this expression's type is too large") }
            runMatches()
            runPending()
            return true
        }
        if hasPatternBody, !isReported, !types.overflowed, !isTooComplex {
            // What is wrong is said better by the value, or by the pattern with that.
            solvesPattern = false
            defer { solvesPattern = true }
            return run(given)
        }
        if target.pattern >= 0 { poison(target.pattern) }
        body[target.node].type = .error
        hasErrors = true
        let isTooLarge = types.overflowed
        types.overflowed = false
        if isReported { return false }
        if isTooLarge { fail(target.node, "this expression's type is too large") }
        else if isTooComplex { fail(target.node, "the compiler is unable to type-check this expression in reasonable time; try breaking up the expression into distinct sub-expressions") }
        else if solutions.count > 1 { diagnoseAmbiguity(target, solutions) }
        else { diagnose(target) }
        return false
    }
}
