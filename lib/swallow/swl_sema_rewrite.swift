// The rewrite system behind generic signatures.
//
// Whether two type parameters are the same type, and what is known about one, is
// answered as in swiftc's "requirement machine" (lib/AST/RequirementMachine, whose
// comments explain why this works): a type parameter is a word over an alphabet of
// symbols, requirements are rules that replace part of a word by a smaller one, and
// Knuth-Bendix completion adds rules until the order they are applied in doesn't
// matter. `T.Element.Index` is the word `T [Sequence:Element] [Collection:Index]`;
// `T: P` is the rule `T [P] => T`; what follows from a protocol is said with rules
// that start with its symbol: `[P] Element => [P:Element]`.
//
// Different here:
//
// - All protocols share one system. A group of protocols that mention each other
//   is completed on top of the ones it depends on, then added for good. A
//   signature's own system sits on top of it and holds only the rules that start
//   with a generic parameter.
// - Superclasses, layouts and concrete types are not symbols but properties kept
//   beside the rules, by word. Their types are written in the parameters the word
//   starts from: the signature's, or for a protocol's words its `Self`.
// - There are no rewrite loops: which requirements are redundant is found by leaving
//   them out (swl_sema_generics.swift).

typealias SwlTerm = [Int32]

/// Kinds in the order the reduction order wants them.
enum SwlSymbolKind: UInt8 { case proto, assoc, param, name }

/// Interned symbols.
struct SwlSymbolTable {
    struct Entry: Hashable {
        var kind: SwlSymbolKind
        /// A protocol, a parameter's payload, or a name.
        var a: Int32
        /// `assoc`: the name; `a` is the protocol.
        var b: Int32
    }
    private(set) var entries: [Entry] = []
    private var ids: [Entry: Int32] = [:]

    mutating func id(_ kind: SwlSymbolKind, _ a: Int32, _ b: Int32 = 0) -> Int32 {
        let entry = Entry(kind: kind, a: a, b: b)
        if let id = ids[entry] { return id }
        let id = Int32(entries.count)
        entries.append(entry)
        ids[entry] = id
        return id
    }
}

/// What is known of the types a word stands for, besides conformances.
struct SwlProperties {
    var concrete = SwlType.none
    var superclass = SwlType.none
    var anyObject = false
    var isEmpty: Bool { concrete.isNone && superclass.isNone && !anyObject }
}

final class SwlRewriteSystem {
    struct Rule {
        var left: SwlTerm
        var right: SwlTerm
        var isDeleted = false
    }
    let base: SwlRewriteSystem?
    /// Symbols of protocols whose rules in `base` don't count here: every rule and property
    /// of a protocol is about a word that starts with a symbol of its own.
    private(set) var hidden: Set<Int32> = []
    fileprivate(set) var rules: [Rule] = []
    /// A trie over the left sides: (node << 32 | symbol) to node; 0 is the root.
    private var edges: [UInt64: Int32] = [:]
    /// By node: the rule that ends there, or -1.
    private var ruleAt: [Int32] = [-1]
    /// By node of a word w: the protocols P of the rules `w [P] => w`.
    fileprivate(set) var conformances: [Int32: [Int32]] = [:]
    /// By node.
    fileprivate(set) var properties: [Int32: SwlProperties] = [:]
    var propertyTerms: [Int32: SwlTerm] = [:]
    /// Rules and property words by their first symbol, for finding overlaps.
    fileprivate var byFirst: [Int32: [Int]] = [:]
    fileprivate var propertiesByFirst: [Int32: [Int32]] = [:]
    /// Rules by each symbol after the first, in order. With it a new rule is held against
    /// the few that can have to do with it, not against all.
    fileprivate var byInner: [Int32: [Int]] = [:]

    var isComplete = false
    /// Two requirements contradict each other.
    var conflict: (SwlType, SwlType)?
    /// Completion went over a limit.
    var gaveUp = false

    init(base: SwlRewriteSystem?, without hidden: Set<Int32> = []) { self.base = base; self.hidden = hidden }

    /// `base` for words that start with a symbol.
    @inline(__always)
    func base(for first: Int32) -> SwlRewriteSystem? { hidden.isEmpty || !hidden.contains(first) ? base : nil }
    /// Whether all that it says is about words that start with one of these.
    fileprivate func isOnly(about symbols: Set<Int32>) -> Bool {
        rules.allSatisfy { $0.isDeleted || symbols.contains($0.left[0]) } && propertyTerms.values.allSatisfy { symbols.contains($0[0]) }
    }

    /// The same rules, apart from these from now on.
    fileprivate func copy() -> SwlRewriteSystem {
        let out = SwlRewriteSystem(base: base, without: hidden)
        out.rules = rules; out.edges = edges; out.ruleAt = ruleAt; out.conformances = conformances
        out.properties = properties; out.propertyTerms = propertyTerms
        out.byFirst = byFirst; out.propertiesByFirst = propertiesByFirst; out.byInner = byInner
        out.isComplete = isComplete
        return out
    }

    func node(_ term: SwlTerm, create: Bool = false) -> Int32? { node(term[...], create: create) }
    func node(_ term: ArraySlice<Int32>, create: Bool = false) -> Int32? {
        var at: Int32 = 0
        for symbol in term {
            let key = UInt64(UInt32(bitPattern: at)) << 32 | UInt64(UInt32(bitPattern: symbol))
            if let next = edges[key] { at = next; continue }
            if !create { return nil }
            let next = Int32(ruleAt.count)
            ruleAt.append(-1)
            edges[key] = next
            at = next
        }
        return at
    }

    /// The rule for a word that starts at `start` of a term, and its length.
    @inline(__always)
    private func match(_ term: SwlTerm, _ start: Int) -> (rule: Int32, count: Int)? {
        var at: Int32 = 0
        var i = start
        while i < term.count {
            guard let next = edges[UInt64(UInt32(bitPattern: at)) << 32 | UInt64(UInt32(bitPattern: term[i]))] else { return nil }
            at = next
            i += 1
            if ruleAt[Int(at)] >= 0 { return (ruleAt[Int(at)], i - start) }
        }
        return nil
    }

    /// The smallest equal word. `skipping` a rule tells whether others imply it.
    func reduce(_ term: SwlTerm) -> SwlTerm {
        var term = term
        var start = 0
        var steps = 0
        while start < term.count {
            var found: (rule: Int32, count: Int)? = match(term, start)
            var right: SwlTerm = []
            if let found { right = rules[Int(found.rule)].right }
            else if let base = base(for: term[start]) { found = base.match(term, start); if let found { right = base.rules[Int(found.rule)].right } }
            guard let found else { start += 1; continue }
            term.replaceSubrange(start..<(start + found.count), with: right)
            // An earlier start can match now. Left sides are short.
            start = max(0, start - 8)
            steps += 1
            if steps > 10_000 { gaveUp = true; return term }
        }
        return term
    }

    fileprivate func add(_ rule: Rule) -> Int {
        let id = rules.count
        rules.append(rule)
        ruleAt[Int(node(rule.left, create: true)!)] = Int32(id)
        byFirst[rule.left[0], default: []].append(id)
        for (i, symbol) in rule.left.enumerated().dropFirst() where !rule.left[1..<i].contains(symbol) { byInner[symbol, default: []].append(id) }
        return id
    }
    /// The rules, not all of them, among which are those whose left side contains `word`
    /// or, `atStart`, is longer and starts with it. In order.
    fileprivate func candidates(_ word: ArraySlice<Int32>, atStart: Bool = false) -> [Int] {
        if word.count == 1 {
            let first = byFirst[word.first!] ?? []
            guard !atStart, let inner = byInner[word.first!] else { return first }
            return first.isEmpty ? inner : Array(Set(first + inner)).sorted()
        }
        var best = atStart ? byFirst[word.first!] ?? [] : nil
        for symbol in word.dropFirst() {
            guard let list = byInner[symbol] else { return [] }
            if list.count < best?.count ?? Int.max { best = list }
        }
        return best ?? []
    }
    fileprivate func delete(_ id: Int) {
        rules[id].isDeleted = true
        if let node = node(rules[id].left), ruleAt[Int(node)] == Int32(id) { ruleAt[Int(node)] = -1 }
        byFirst[rules[id].left[0]]?.removeAll { $0 == id }
        for symbol in Set(rules[id].left.dropFirst()) { byInner[symbol]?.removeAll { $0 == id } }
    }
    fileprivate func setProperties(_ term: SwlTerm, _ new: SwlProperties) {
        let node = node(term, create: true)!
        if properties[node] == nil {
            propertyTerms[node] = term
            propertiesByFirst[term[0], default: []].append(node)
        }
        properties[node] = new
    }
    fileprivate func removeProperties(_ node: Int32) {
        properties[node] = nil
        if let term = propertyTerms.removeValue(forKey: node) { propertiesByFirst[term[0]]?.removeAll { $0 == node } }
    }

    /// Adds a completed system's rules to this one.
    fileprivate func absorb(_ other: SwlRewriteSystem, _ symbols: SwlSymbolTable) {
        for rule in other.rules where !rule.isDeleted {
            _ = add(rule)
            noteConformance(rule, symbols)
        }
        for (node, properties) in other.properties.sorted(by: { $0.key < $1.key }) {
            if let term = other.propertyTerms[node] { setProperties(term, properties) }
        }
    }
    /// A rule can say that a word conforms by way of others: of `B.P -> B, B.Q -> B` and
    /// `B -> A` can come `A.P -> A.Q, A.Q -> A`.
    fileprivate func noteConformances(_ symbols: SwlSymbolTable) {
        for rule in rules where !rule.isDeleted && rule.left.count > 1 && rule.right.count == rule.left.count && symbols.entries[Int(rule.left.last!)].kind == .proto {
            let word = reduce(Array(rule.left.dropLast()))
            if reduce(rule.right) == word { noteConformance(Rule(left: word + [rule.left.last!], right: word), symbols) }
        }
    }
    fileprivate func noteConformance(_ rule: Rule, _ symbols: SwlSymbolTable) {
        guard rule.left.count == rule.right.count + 1, let last = rule.left.last, symbols.entries[Int(last)].kind == .proto,
              Array(rule.left.dropLast()) == rule.right else { return }
        let node = node(rule.right, create: true)!
        let proto = symbols.entries[Int(last)].a
        if !(conformances[node] ?? []).contains(proto) { conformances[node, default: []].append(proto) }
    }
}

extension SwlSema {
    static let maxRules = 6000
    /// Of one completion, in rules looked at. All those of the whole stdlib
    /// together take 6 million, a function with 100 parameters that are sequences 22.
    static let maxRuleWork = 30_000_000
    /// Of all completions to find a declaration's minimal requirements;
    /// the most in the stdlib and our programs is 0.4 million.
    static let maxMinimizing = 30_000_000
    static let maxTermLength = 24
    /// A longer word doesn't get a type that its end has already.
    static let maxOwnLength = 8

    // MARK: Words and types

    func symbol(protocol proto: SwlDecl) -> Int32 { rewriteSymbols.id(.proto, proto.id) }
    func symbol(assoc name: SwlName, _ proto: SwlDecl) -> Int32 { rewriteSymbols.id(.assoc, proto.id, name.id) }

    /// The word for a type parameter. `root` stands for `Self` in a protocol's rules.
    func term(for type: SwlType, root: SwlDecl? = nil) -> SwlTerm {
        var out: SwlTerm = []
        var at = type
        while true {
            switch types.kind(at) {
            case .member:
                let assoc = decls[Int(types.payload(at))]
                out.append(symbol(assoc: assoc.name, assoc.parent!))
                at = types.typeOperand(at, 0)
            case .nameMember:
                out.append(rewriteSymbols.id(.name, types.payload(at)))
                at = types.typeOperand(at, 0)
            default:
                if let root { out.append(symbol(protocol: root)) } else { out.append(rewriteSymbols.id(.param, types.payload(at))) }
                out.reverse()
                return out
            }
        }
    }

    /// The type a word spells, not yet the canonical one. A word that starts with a
    /// protocol's symbol is in that protocol's `Self`.
    func spelledType(_ term: ArraySlice<Int32>) -> SwlType {
        var type = SwlType.none
        for symbol in term {
            let entry = rewriteSymbols.entries[Int(symbol)]
            switch entry.kind {
            case .param: type = types.make(.param, entry.a)
            case .proto: if type.isNone { type = types.param(0, 0) }
            case .assoc:
                if type.isNone { type = types.param(0, 0) }
                type = associatedType(SwlName(id: entry.b), in: decls[Int(entry.a)]).map { types.member(type, anchor(of: $0)) } ?? .error
            case .name: type = types.nameMember(type, SwlName(id: entry.a))
            }
        }
        return type
    }

    /// The associated type of a name in a protocol or what it inherits.
    func associatedType(_ name: SwlName, in proto: SwlDecl) -> SwlDecl? {
        if let own = proto.memberTable[name]?.first(where: { $0.kind == .associatedType }) { return own }
        for p in allInheritedProtocols(of: proto) {
            if let found = p.memberTable[name]?.first(where: { $0.kind == .associatedType }) { return found }
        }
        return nil
    }

    /// The associated type that introduced the name: one that overrides no other.
    func anchor(of assoc: SwlDecl) -> SwlDecl {
        if let anchor = assoc.anchorDecl { return anchor }
        guard let proto = assoc.parent, proto.kind == .protocol, proto.allInheritedState != .running else { return assoc }
        var best = assoc
        if !has(assoc, names.nonoverride) {
            for p in allInheritedProtocols(of: proto) {
                for other in p.memberTable[assoc.name] ?? [] where other.kind == .associatedType {
                    let overrides = allInheritedProtocols(of: p).contains { q in q.memberTable[assoc.name]?.contains { $0.kind == .associatedType } ?? false }
                    if overrides, !has(other, names.nonoverride) { continue }
                    if best === assoc || compareTypeDecls(p, best.parent!) < 0 { best = other }
                }
            }
        }
        assoc.anchorDecl = best
        return best
    }

    // MARK: Orders

    /// Swift's order on names: by UTF-8.
    func compareText(_ a: SwlName, _ b: SwlName) -> Int {
        if a == b { return 0 }
        return swlCompare(types.text(a), types.text(b))
    }

    /// The canonical order of type declarations: how deep, which module, the types
    /// around them, their names.
    func compareTypeDecls(_ a: SwlDecl, _ b: SwlDecl) -> Int {
        if a === b { return 0 }
        func depth(_ d: SwlDecl) -> Int {
            var n = 0
            var at = d.parent
            while let next = at, next.kind != .module { n += 1; at = next.kind == .extension ? next.extended?.parent : next.parent }
            return n
        }
        let da = depth(a), db = depth(b)
        if da != db { return da < db ? -1 : 1 }
        if da == 0, let ma = a.module, let mb = b.module, ma !== mb { return compareText(ma.name, mb.name) }
        if let na = a.nominalParent, let nb = b.nominalParent {
            let c = compareTypeDecls(na, nb)
            if c != 0 { return c }
        }
        if a.kind == .protocol, b.kind == .protocol {
            let ra = has(a, names.reparentable), rb = has(b, names.reparentable)
            if ra != rb { return ra ? 1 : -1 }
        }
        let c = compareText(a.name, b.name)
        return c != 0 ? c : a.id < b.id ? -1 : 1
    }

    /// Protocols that inherit more come first.
    private func compareProtocols(_ a: Int32, _ b: Int32) -> Int {
        if a == b { return 0 }
        let pa = decls[Int(a)], pb = decls[Int(b)]
        let na = allInheritedProtocols(of: pa).count, nb = allInheritedProtocols(of: pb).count
        return na != nb ? nb - na : compareTypeDecls(pa, pb)
    }

    private func compare(symbol a: Int32, _ b: Int32) -> Int {
        if a == b { return 0 }
        let ea = rewriteSymbols.entries[Int(a)], eb = rewriteSymbols.entries[Int(b)]
        if ea.kind != eb.kind { return ea.kind.rawValue < eb.kind.rawValue ? -1 : 1 }
        switch ea.kind {
        case .proto: return compareProtocols(ea.a, eb.a)
        case .assoc:
            let c = compareText(SwlName(id: ea.b), SwlName(id: eb.b))
            return c != 0 ? c : compareProtocols(ea.a, eb.a)
        case .param: return ea.a < eb.a ? -1 : 1
        case .name: return compareText(SwlName(id: ea.a), SwlName(id: eb.a))
        }
    }

    /// The reduction order: fewer unresolved names, then shorter, then by symbol.
    private func compare(term a: SwlTerm, _ b: SwlTerm) -> Int {
        func names(_ t: SwlTerm) -> Int { t.reduce(0) { $0 + (rewriteSymbols.entries[Int($1)].kind == .name ? 1 : 0) } }
        let na = names(a), nb = names(b)
        if na != nb { return na < nb ? -1 : 1 }
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in 0..<a.count {
            let c = compare(symbol: a[i], b[i])
            if c != 0 { return c }
        }
        return 0
    }

    // MARK: Building

    /// Something still to be added to a system.
    enum Work {
        case equal(SwlTerm, SwlTerm)
        case concrete(SwlTerm, SwlType)
        case superclass(SwlTerm, SwlType)
        case anyObject(SwlTerm)
    }

    /// Queues what a requirement says. `root`: it is one of this protocol's.
    func lower(_ requirement: SwlRequirement, root: SwlDecl?, _ work: inout [Work], _ conflict: inout (SwlType, SwlType)?) {
        guard types.isTypeParameter(requirement.subject) else {
            if requirement.kind == .sameType { unify(requirement.subject, requirement.type, root: root, &work, &conflict) }
            return
        }
        let subject = term(for: requirement.subject, root: root)
        switch requirement.kind {
        case .conformance: work.append(.equal(subject + [symbol(protocol: requirement.proto!)], subject))
        case .superclass: work.append(.superclass(subject, requirement.type))
        case .layout: work.append(.anyObject(subject))
        case .sameType:
            if types.isTypeParameter(requirement.type) { work.append(.equal(subject, term(for: requirement.type, root: root))) }
            else { work.append(.concrete(subject, requirement.type)) }
        }
    }

    /// Makes two types equal, of which at least one isn't a type parameter.
    func unify(_ a: SwlType, _ b: SwlType, root: SwlDecl?, _ work: inout [Work], _ conflict: inout (SwlType, SwlType)?) {
        if a == b { return }
        let pa = types.isTypeParameter(a), pb = types.isTypeParameter(b)
        if pa && pb { work.append(.equal(term(for: a, root: root), term(for: b, root: root))); return }
        if pa { work.append(.concrete(term(for: a, root: root), b)); return }
        if pb { work.append(.concrete(term(for: b, root: root), a)); return }
        if a.isError || b.isError { return }
        guard types.kind(a) == types.kind(b), types.payload(a) == types.payload(b), types.operandCount(a) == types.operandCount(b),
              types.kind(a) != .integer else { conflict = (a, b); return }
        var left: [SwlType] = [], right: [SwlType] = []
        types.forEachOperand(a) { left.append($0) }
        types.forEachOperand(b) { right.append($0) }
        if left.count != right.count || left.isEmpty { conflict = (a, b); return }
        for (x, y) in zip(left, right) { unify(x, y, root: root, &work, &conflict) }
    }

    /// Completes `system` with the queued work. `root` says whose `Self` a word that
    /// starts with a protocol symbol is in: such systems are for protocols.
    func complete(_ system: SwlRewriteSystem, _ initial: [Work], isProtocol: Bool) {
        var queue = initial
        var next = 0
        let limit = ruleWork + SwlSema.maxRuleWork
        func root(_ term: SwlTerm) -> SwlDecl? { isProtocol ? decls[Int(rewriteSymbols.entries[Int(term[0])].a)] : nil }

        /// A type from the properties of `suffix`, written in the parameters of the
        /// term that `prefix` starts.
        func rebased(_ type: SwlType, _ prefix: ArraySlice<Int32>) -> SwlType {
            if prefix.isEmpty || type.isNone { return type }
            let me = spelledType(prefix)
            return substituteSelf(type, me)
        }
        func requeue(_ properties: SwlProperties, on term: SwlTerm, prefix: ArraySlice<Int32> = []) {
            if !properties.concrete.isNone { queue.append(.concrete(term, rebased(properties.concrete, prefix))) }
            if !properties.superclass.isNone { queue.append(.superclass(term, rebased(properties.superclass, prefix))) }
            if properties.anyObject { queue.append(.anyObject(term)) }
        }

        func addRule(_ a: SwlTerm, _ b: SwlTerm) {
            let x = system.reduce(a), y = system.reduce(b)
            if x == y { return }
            let (left, right) = compare(term: x, y) < 0 ? (y, x) : (x, y)
            if left.count > SwlSema.maxTermLength { system.gaveUp = true; return }
            ruleWork += system.propertyTerms.count
            // Rules the new one makes reducible are taken out and added again.
            for id in system.candidates(left[...]) {
                let rule = system.rules[id]
                ruleWork += 1
                guard rule.left.count >= left.count, swlContains(rule.left, left) else { continue }
                system.delete(id)
                queue.append(.equal(rule.left, rule.right))
            }
            // What was known of the replaced word is now known of the other.
            // (By node: a table's order is another one in every run, and the queue keeps it.)
            var replaced: [Int32] = []
            for (node, term) in system.propertyTerms where swlContains(term, left) { replaced.append(node) }
            for node in replaced.sorted() {
                let old = system.properties[node]!, term = system.propertyTerms[node]!
                system.removeProperties(node)
                requeue(old, on: term)
            }
            let id = system.add(SwlRewriteSystem.Rule(left: left, right: right))
            system.noteConformance(system.rules[id], rewriteSymbols)
            overlaps(left, right)
        }

        /// Critical pairs of a new rule with every rule.
        func overlaps(_ left: SwlTerm, _ right: SwlTerm) {
            // left = p s, other = s q: p s q is both `right q` and `p other'`.
            for start in 0..<left.count {
                let suffix = left[start...]
                for source in [system, system.base(for: left[start])] {
                    guard let source else { continue }
                    for id in source.candidates(suffix, atStart: true) {
                        let other = source.rules[id]
                        ruleWork += 1
                        if start == 0, other.left.count == left.count { continue }
                        guard other.left.count > suffix.count, swlHasPrefix(other.left, suffix) else { continue }
                        queue.append(.equal(right + other.left[suffix.count...], Array(left[..<start]) + other.right))
                    }
                    for node in source.propertiesByFirst[left[start]] ?? [] {
                        guard let term = source.propertyTerms[node], term.count >= suffix.count, swlHasPrefix(term, suffix) else { continue }
                        requeue(source.properties[node]!, on: right + term[suffix.count...], prefix: left[..<start])
                    }
                }
            }
            for id in system.byInner[left[0]] ?? [] {
                let other = system.rules[id]
                ruleWork += 1
                for start in 1..<max(1, other.left.count) where other.left[start] == left[0] {
                    let suffix = other.left[start...]
                    guard left.count > suffix.count, swlHasPrefix(left, suffix) else { continue }
                    queue.append(.equal(other.right + left[suffix.count...], Array(other.left[..<start]) + right))
                }
            }
        }

        func addProperty(_ term: SwlTerm, _ change: (inout SwlProperties) -> Void) {
            let term = system.reduce(term)
            if term.count > SwlSema.maxTermLength { system.gaveUp = true; return }
            var all = system.node(term).flatMap { system.properties[$0] } ?? SwlProperties()
            let isNew = all.isEmpty
            if isNew { all = properties(of: term, in: system) }
            change(&all)
            system.setProperties(term, all)
            guard isNew, isProtocol else { return }
            for id in system.byInner[term[0]] ?? [] {
                let rule = system.rules[id]
                ruleWork += 1
                for start in 1..<rule.left.count where rule.left[start] == term[0] {
                    let suffix = rule.left[start...]
                    guard term.count >= suffix.count, swlHasPrefix(term, suffix) else { continue }
                    requeue(all, on: rule.right + term[suffix.count...], prefix: rule.left[..<start])
                }
            }
        }

        /// The witnesses that a concrete type or superclass gives the associated types
        /// of the protocols the word conforms to.
        func concretize() -> Bool {
            var found = false
            var words: [(Int32, SwlTerm, SwlProperties)] = []
            for (node, term) in system.propertyTerms.sorted(by: { $0.key < $1.key }) {
                if let own = system.properties[node] { words.append((node, term, own)) }
            }
            // A word whose end says its type, and that conforms to more than its end does.
            for rule in system.rules where !rule.isDeleted && rule.right.count > SwlSema.maxOwnLength && rule.left.count == rule.right.count + 1 && swlHasPrefix(rule.left, rule.right[...]) {
                guard rewriteSymbols.entries[Int(rule.left.last!)].kind == .proto, let node = system.node(rule.right) else { continue }
                if let own = system.properties[node], !own.concrete.isNone || !own.superclass.isNone { continue }
                words.append((node, rule.right, properties(of: rule.right, in: system)))
            }
            for (node, term, known) in words {
                let type = known.concrete.isNone ? known.superclass : known.concrete
                if type.isNone { continue }
                for proto in protocols(of: term, in: system) {
                    let key = UInt64(UInt32(bitPattern: node)) << 32 | UInt64(UInt32(bitPattern: proto.id))
                    if !concretized.insert(key).inserted { continue }
                    let assocs = ([proto] + allInheritedProtocols(of: proto)).flatMap { p in p.members.filter { $0.kind == .associatedType } }
                    if assocs.isEmpty { continue }
                    guard let conformance = conformance(of: type, to: proto, allowMissing: true) else { continue }
                    for assoc in assocs {
                        let witness = typeWitness(assoc, in: conformance)
                        if witness.isError { continue }
                        let member = term + [symbol(assoc: assoc.name, proto)]
                        if types.isTypeParameter(witness) { queue.append(.equal(member, self.term(for: witness, root: root(term)))) }
                        else if let same = (1...term.count).reversed().first(where: { properties(of: Array(term[..<$0]), in: system).concrete == witness }) {
                            // `Range<Int>.Indices` is `Range<Int>` again, and so on for ever.
                            queue.append(.equal(member, Array(term[..<same])))
                        } else { queue.append(.concrete(member, witness)) }
                        found = true
                    }
                }
            }
            return found
        }
        var concretized: Set<UInt64> = []
        /// `T == Derived<U>, T: Base<Int>` says what U is.
        func meet(_ p: SwlProperties, _ term: SwlTerm, _ conflict: inout (SwlType, SwlType)?) {
            if p.concrete.isNone || p.superclass.isNone { return }
            if let up = asSuperclass(p.concrete, of: p.superclass) { unify(up, p.superclass, root: root(term), &queue, &conflict) }
        }

        repeat {
            while next < queue.count {
                let work = queue[next]
                next += 1
                ruleWork += 1
                if ruleWork > limit || system.rules.count > SwlSema.maxRules || system.gaveUp { system.gaveUp = true; break }
                switch work {
                case .equal(let a, let b): addRule(a, b)
                case .anyObject(let term):
                    // What the end of a word says already would go on for ever: of `B: AnyObject`
                    // and `B.A == A.B` come `A.B`, `A.A.B` and so on.
                    if properties(of: system.reduce(term), in: system).anyObject { continue }
                    addProperty(term) { $0.anyObject = true }
                case .concrete(let term, let type):
                    // The same with `A.IndexDistance == Int` of a collection. Short words get it all the
                    // same: what looks for contradictions starts from what they have themselves.
                    let word = system.reduce(term)
                    if word.count > SwlSema.maxOwnLength, properties(of: word, in: system).concrete == type { continue }
                    addProperty(term) { p in
                        var conflict: (SwlType, SwlType)?
                        if p.concrete.isNone {
                            p.concrete = type
                            meet(p, term, &conflict)
                            if let conflict { system.conflict = conflict }
                            return
                        }
                        unify(p.concrete, type, root: root(term), &queue, &conflict)
                        if let conflict { system.conflict = conflict }
                    }
                case .superclass(let term, let type):
                    let word = system.reduce(term)
                    if word.count > SwlSema.maxOwnLength, properties(of: word, in: system).superclass == type { continue }
                    addProperty(term) { p in
                        var conflict: (SwlType, SwlType)?
                        if p.superclass.isNone {
                            p.superclass = type
                            meet(p, term, &conflict)
                            if let conflict { system.conflict = conflict }
                            return
                        }
                        // Of two, one inherits from the other, and is kept.
                        if let up = asSuperclass(p.superclass, of: type) { unify(up, type, root: root(term), &queue, &conflict) }
                        else if let up = asSuperclass(type, of: p.superclass) { unify(up, p.superclass, root: root(term), &queue, &conflict); p.superclass = type }
                        else { conflict = (p.superclass, type) }
                        if let conflict { system.conflict = conflict }
                    }
                }
                if next > 4096 { queue.removeFirst(next); next = 0 }
            }
            system.noteConformances(rewriteSymbols)
        } while !system.gaveUp && concretize()
        system.isComplete = true
    }

    /// `type` seen as an instance of the class of `target`: itself or a superclass.
    func asSuperclass(_ type: SwlType, of target: SwlType) -> SwlType? {
        var at = type
        while !at.isNone, types.kind(at) == .nominal {
            if types.payload(at) == types.payload(target) { return at }
            at = superclassType(of: at)
        }
        return nil
    }

    /// Replaces a protocol's `Self` by a type, leaving members of parameters as they are.
    func substituteSelf(_ type: SwlType, _ me: SwlType) -> SwlType {
        let zero = types.param(0, 0)
        if me == zero { return type }
        return substitute(type) { $0 == zero ? me : nil }
    }

    // MARK: Protocols

    /// The rules of a protocol, and of all it mentions, are in the shared system.
    /// Protocols that mention each other are added together (Tarjan's algorithm,
    /// with its own stack).
    func ensureRules(for proto: SwlDecl) {
        if proto.protocolState == .done { return }
        if proto.protocolState == .running { return }
        struct Frame { var proto: SwlDecl; var needs: [SwlDecl]; var next = 0; var low: Int }
        var order: [Int32: Int] = [:]
        var pending: [SwlDecl] = []
        var frames: [Frame] = []
        func open(_ p: SwlDecl) {
            order[p.id] = order.count
            p.protocolState = .running
            pending.append(p)
            frames.append(Frame(proto: p, needs: dependencies(of: p), low: order.count - 1))
        }
        openProtocols += 1
        defer { openProtocols -= 1 }
        open(proto)
        while let top = frames.indices.last {
            if frames[top].next < frames[top].needs.count {
                let need = frames[top].needs[frames[top].next]
                frames[top].next += 1
                if need.protocolState == .done { continue }
                if let place = order[need.id] { frames[top].low = min(frames[top].low, place); continue }
                if need.protocolState == .running { continue }
                open(need)
                continue
            }
            let frame = frames.removeLast()
            if let under = frames.indices.last { frames[under].low = min(frames[under].low, frame.low) }
            guard frame.low == order[frame.proto.id]! else { continue }
            var group: [SwlDecl] = []
            while let last = pending.popLast() {
                group.append(last)
                if last === frame.proto { break }
            }
            addRules(for: group)
        }
    }

    /// The protocols that a protocol's requirements name.
    private func dependencies(of proto: SwlDecl) -> [SwlDecl] {
        var out: [SwlDecl] = []
        for requirement in writtenRequirements(of: proto) {
            if let p = requirement.proto, !out.contains(where: { $0 === p }) { out.append(p) }
        }
        return out
    }

    private func addRules(for group: [SwlDecl]) {
        // The first one had the error. Each of the others would take as long again.
        if group.contains(where: { dependencies(of: $0).contains { $0.isTooComplicated } }) {
            for proto in group {
                proto.isTooComplicated = true
                proto.protocolState = .done
                proto.requirementSignature = writtenRequirements(of: proto)
            }
            return
        }
        let system = protocolSystem(for: group, on: protocolRules) { self.writtenRequirements(of: $0) }
        if system.gaveUp {
            report("the requirements of protocol '\(types.text(group[0].name))' are too complicated", group[0])
            for proto in group { proto.isTooComplicated = true }
        }
        if let conflict = system.conflict {
            report("no type can satisfy the requirements of protocol '\(types.text(group[0].name))': '\(shown(conflict.0))' and '\(shown(conflict.1))' can't be the same type", group[0])
        }
        // Making it can have added other protocols. There is one system for all: with a copy
        // for each protocol, n of them would be n * n rules.
        var hidden: Set<Int32> = []
        for proto in group {
            hidden.insert(symbol(protocol: proto))
            for p in [proto] + allInheritedProtocols(of: proto) { for m in p.members where m.kind == .associatedType { hidden.insert(symbol(assoc: m.name, proto)) } }
        }
        let before = protocolRules!
        if !system.isOnly(about: hidden) { protocolRules = before.copy(); hidden = [] }
        protocolRules.absorb(system, rewriteSymbols)
        protocolRules.gaveUp = system.gaveUp
        protocolRules.isComplete = true
        for proto in group { proto.protocolState = .done }
        minimizeRequirements(of: group, on: before, without: hidden)
        protocolRules.gaveUp = false
    }

    /// The rules of some protocols on top of those of all that they name.
    func protocolSystem(for group: [SwlDecl], on base: SwlRewriteSystem, without hidden: Set<Int32> = [], _ requirements: (SwlDecl) -> [SwlRequirement]) -> SwlRewriteSystem {
        let system = SwlRewriteSystem(base: base, without: hidden)
        var work: [Work] = []
        for proto in group {
            let me = symbol(protocol: proto)
            work.append(.equal([me, me], [me]))
            for p in [proto] + allInheritedProtocols(of: proto) {
                for member in p.members {
                    let name = rewriteSymbols.id(.name, member.name.id)
                    if member.kind == .associatedType {
                        work.append(.equal([me, name], [symbol(assoc: member.name, proto)]))
                    } else if member.kind == .typealias, member.genericClause == nil, associatedType(member.name, in: proto) == nil {
                        // A typealias in a protocol says the same as `Self.Name == X`.
                        // `= C.D` can't be looked up before there are rules for these protocols.
                        let isNew = member.typeState == .none && group.contains { $0 === p }
                        let type = isNew && member.typeSyntax != nil ? resolve(member.typeSyntax!, SwlTypeScope(decl: member, stage: .structural, allowsUnbound: true, isSilent: true)) : underlyingType(of: member)
                        if type.isError { continue }
                        if types.isTypeParameter(type) { work.append(.equal([me, name], term(for: type, root: proto))) }
                        else { work.append(.concrete([me, name], type)) }
                    }
                }
            }
            for requirement in requirements(proto) { lower(requirement, root: proto, &work, &system.conflict) }
        }
        complete(system, work, isProtocol: true)
        return system
    }

    // MARK: Asking

    /// The protocols that a reduced word conforms to, inherited ones included.
    func protocols(of term: SwlTerm, in system: SwlRewriteSystem) -> [SwlDecl] {
        var out: [SwlDecl] = []
        for isBase in [false, true] {
            for start in 0..<term.count {
                guard let source = isBase ? system.base(for: term[start]) : system, let node = source.node(term[start...]) else { continue }
                for id in source.conformances[node] ?? [] where !out.contains(where: { $0.id == id }) {
                    // A rule can have been replaced since.
                    out.append(decls[Int(id)])
                }
            }
        }
        // A word that is one protocol's symbol conforms to it.
        if term.count == 1, rewriteSymbols.entries[Int(term[0])].kind == .proto {
            let proto = decls[Int(rewriteSymbols.entries[Int(term[0])].a)]
            if !out.contains(where: { $0 === proto }) { out.append(proto) }
        }
        // While the rules of these protocols are being made, those for what they
        // inherit can be missing.
        for proto in out {
            for p in allInheritedProtocols(of: proto) where !out.contains(where: { $0 === p }) { out.append(p) }
        }
        return out
    }

    /// What is known of a reduced word, its own properties and those that follow from
    /// the protocols it is an associated type of.
    func properties(of term: SwlTerm, in system: SwlRewriteSystem) -> SwlProperties {
        var out = SwlProperties()
        for start in 0..<term.count {
            for source in [system, system.base(for: term[start])] {
                guard let source, let node = source.node(term[start...]), let found = source.properties[node] else { continue }
                func rebase(_ type: SwlType) -> SwlType {
                    type.isNone || start == 0 ? type : substituteSelf(type, spelledType(term[..<start]))
                }
                if out.concrete.isNone { out.concrete = rebase(found.concrete) }
                if out.superclass.isNone { out.superclass = rebase(found.superclass) }
                if found.anyObject { out.anyObject = true }
            }
        }
        return out
    }
}

func swlContains(_ term: SwlTerm, _ part: SwlTerm) -> Bool {
    if part.count > term.count { return false }
    for start in 0...(term.count - part.count) {
        var same = true
        for i in 0..<part.count where term[start + i] != part[i] { same = false; break }
        if same { return true }
    }
    return false
}

func swlHasPrefix(_ term: SwlTerm, _ prefix: ArraySlice<Int32>) -> Bool {
    if prefix.count > term.count { return false }
    var i = 0
    for symbol in prefix { if term[i] != symbol { return false }; i += 1 }
    return true
}

/// By UTF-8 bytes: -1, 0 or 1.
func swlCompare(_ a: String, _ b: String) -> Int {
    var x = a.utf8.makeIterator(), y = b.utf8.makeIterator()
    while true {
        let p = x.next(), q = y.next()
        guard let p else { return q == nil ? 0 : -1 }
        guard let q else { return 1 }
        if p != q { return p < q ? -1 : 1 }
    }
}
