// Tree work for the front end (swl_frontend.swift): measuring a parsed tree
// without recursion, taking out inactive `#if` code, and folding operators, all
// keeping track of where the text came from.

/// Height of the tree under `root` once `#if`s are gone and operators folded, at
/// most, and whether its text is exactly `source`. Uses its own stack, so any tree
/// can be measured; everything that walks a tree recursively has to wait for this.
///
/// Folding `a + b + c` makes a tree one deeper per operator, and removing an `#if`
/// around `.b.c` puts its base under `.b`, so those two nodes count what they can
/// become. The levels of an `#if`'s condition count three times: evaluating one
/// takes that much more stack than anything else does for a level.
func swlMeasure(_ root: RawSyntax, source: UnsafeBufferPointer<UInt8>) -> (height: Int, roundTrips: Bool) {
    struct Level {
        let node: RawSyntax
        let children: RawLayoutChildren
        var next = 0
        /// The tallest child, or for `#if` in a postfix expression, their sum.
        var below = 0
    }
    var at = 0
    var same = true
    func compare(_ text: SyntaxText) {
        guard same, let base = text.baseAddress, text.count > 0 else { return }
        guard text.count <= source.count - at else { same = false; return }
        for i in 0..<text.count where base[i] != source[at + i] { same = false; return }
        at += text.count
    }
    guard let layout = root.layoutView else { return (1, false) }  // only for whole files
    var stack = [Level(node: root, children: layout.children)]
    var height = 0
    while let top = stack.indices.last {
        let level = stack[top]
        if level.next < level.children.count {
            stack[top].next += 1
            guard let child = level.children[level.next] else { continue }
            if let layout = child.layoutView {
                stack.append(Level(node: child, children: layout.children))
                continue
            }
            switch child.header {
            case .smolParsedToken: compare(child.asSmolParsedToken.wholeText)
            case .parsedToken: if child.asParsedToken.presence == .present { compare(child.asParsedToken.wholeText) }
            default:
                let bytes = child.syntaxTextBytes
                bytes.withUnsafeBufferPointer { compare(SyntaxText(baseAddress: $0.baseAddress, count: $0.count)) }
            }
            stack[top].below = max(level.below, 1)
            continue
        }
        stack.removeLast()
        height = level.below + 1
        guard let parent = stack.indices.last else { break }
        if level.node.kind == .exprList, stack[parent].node.kind == .sequenceExpr {
            height += level.children.count / 2
        }
        // Its fourth child is the condition.
        if stack[parent].node.kind == .ifConfigClause, stack[parent].next == 4 {
            height = min(height, 1 << 24) * 3  // `#if` can be in an `#if`'s condition
        }
        if stack[parent].node.kind == .postfixIfConfigExpr {
            stack[parent].below += height
        } else {
            stack[parent].below = max(stack[parent].below, height)
        }
    }
    return (height, same && at == source.count)
}

/// Where the text of a tree without its inactive `#if` code is in the file.
struct SwlPositionMap {
    /// Kept stretches after the first removal: where each starts in the shortened
    /// text, and how much was removed before it.
    private var starts: [Int] = []
    private var shifts: [Int] = []

    init() {}

    /// `removed`: ranges of the file, in order, not overlapping.
    init(removed: [SwlRange]) {
        var total = 0
        for range in removed where range.end > range.start {
            let start = range.start - total
            total += range.end - range.start
            if starts.last == start { shifts[shifts.count - 1] = total } else { starts.append(start); shifts.append(total) }
        }
    }

    /// The offset in the file of the text that starts at `offset`.
    func original(_ offset: Int) -> Int {
        var low = 0, high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? offset : offset + shifts[low - 1]
    }

    /// `start..<end`, where a removed stretch right after the text isn't part of it.
    func original(_ start: Int, _ end: Int) -> SwlRange {
        let first = original(start)
        return SwlRange(first, end > start ? original(end - 1) + 1 : first)
    }
}

/// Replaces each `#if` by its active clause. Upstream's ActiveSyntaxRewriter does
/// the same, but copies the whole file for every statement in it, and forgets
/// `#if`s inside the closures of a `#if`'s own postfix expression.
final class SwlInactiveRemover: SyntaxRewriter {
    private let regions: ConfiguredRegions
    /// What was taken out, in order.
    private(set) var removed: [SwlRange] = []
    /// The base for a postfix expression inside `#if`, by the node it goes on.
    private var bases: [SyntaxIdentifier: ExprSyntax] = [:]

    init(_ regions: ConfiguredRegions) {
        self.regions = regions
        super.init(viewMode: .sourceAccurate)
    }

    private func remove(_ start: AbsolutePosition, _ end: AbsolutePosition) {
        removed.append(SwlRange(start.utf8Offset, end.utf8Offset))
    }

    private func elements<List: SyntaxCollection>(_ list: List, ifConfig: (List.Element) -> IfConfigDeclSyntax?) -> List? {
        var out: [List.Element] = []
        var changed = false
        for (index, element) in list.enumerated() {
            if let decl = ifConfig(element) {
                if !changed { out = Array(list.prefix(index)); changed = true }
                guard let active = regions.activeClause(for: decl)?.elements else {
                    remove(decl.position, decl.endPosition)
                    continue
                }
                remove(decl.position, active.position)
                if let inner = Syntax(active).as(List.self) {
                    out += Array(elements(inner, ifConfig: ifConfig) ?? inner)
                }
                remove(active.endPosition, decl.endPosition)
                continue
            }
            let new = rewrite(Syntax(element), detach: true)
            if new.raw.id != element._syntaxNode.raw.id, let new = new.as(List.Element.self) {
                if !changed { out = Array(list.prefix(index)); changed = true }
                out.append(new)
            } else if changed {
                out.append(element)
            }
        }
        return changed ? List(out) : nil
    }

    override func visit(_ node: CodeBlockItemListSyntax) -> CodeBlockItemListSyntax {
        elements(node) { if case .decl(let decl) = $0.item { return decl.as(IfConfigDeclSyntax.self) } else { return nil } } ?? node
    }
    override func visit(_ node: MemberBlockItemListSyntax) -> MemberBlockItemListSyntax {
        elements(node) { $0.decl.as(IfConfigDeclSyntax.self) } ?? node
    }
    override func visit(_ node: SwitchCaseListSyntax) -> SwitchCaseListSyntax {
        elements(node) { if case .ifConfigDecl(let decl) = $0 { return decl } else { return nil } } ?? node
    }
    override func visit(_ node: AttributeListSyntax) -> AttributeListSyntax {
        elements(node) { if case .ifConfigDecl(let decl) = $0 { return decl } else { return nil } } ?? node
    }

    override func visit(_ node: MemberAccessExprSyntax) -> ExprSyntax {
        let base = bases.isEmpty ? nil : bases[node.id]
        let new = super.visit(node)
        guard let base, var member = new.as(MemberAccessExprSyntax.self) else { return new }
        member.base = base
        return ExprSyntax(member)
    }

    override func visit(_ node: PostfixIfConfigExprSyntax) -> ExprSyntax {
        let base = node.base.flatMap { rewrite($0, detach: true).as(ExprSyntax.self) } ?? bases[node.id]
        let config = node.config
        guard let active = regions.activeClause(for: config)?.elements, case .postfixExpression(let postfix) = active else {
            remove(config.position, config.endPosition)
            return base ?? ExprSyntax(MissingExprSyntax(placeholder: .identifier("<#expression#>", presence: .missing)))
        }
        // The base goes where the postfix expression has none: at the start of the
        // chain of calls and members.
        var start = postfix
        while true {
            let inner: ExprSyntax?
            switch start.as(ExprSyntaxEnum.self) {
            case .memberAccessExpr(let e): inner = e.base
            case .postfixIfConfigExpr(let e): inner = e.base
            case .functionCallExpr(let e): inner = e.calledExpression
            case .subscriptCallExpr(let e): inner = e.calledExpression
            case .optionalChainingExpr(let e): inner = e.expression
            case .forceUnwrapExpr(let e): inner = e.expression
            case .postfixOperatorExpr(let e): inner = e.expression
            case .genericSpecializationExpr(let e): inner = e.expression
            default: inner = nil
            }
            guard let inner else { break }
            start = inner
        }
        guard start.is(MemberAccessExprSyntax.self) || start.is(PostfixIfConfigExprSyntax.self) else {
            remove(config.position, config.endPosition)  // the parser makes no such thing
            return base ?? postfix
        }
        if let base { bases[start.id] = base }
        remove(config.position, active.position)
        let new = rewrite(postfix, detach: true).as(ExprSyntax.self) ?? postfix
        remove(active.endPosition, config.endPosition)
        return new
    }
}

/// Folds every operator sequence. Upstream's `foldAll` does the same, but an error
/// in a sequence around another one comes out with positions in a detached tree.
final class SwlFolder: SyntaxRewriter {
    private let table: OperatorTable
    /// Errors, with what to add to their nodes' positions to get one in the tree.
    private(set) var errors: [(error: OperatorError, shift: Int)] = []

    init(_ table: OperatorTable) {
        self.table = table
        super.init(viewMode: .fixedUp)
    }

    override func visitAny(_ node: Syntax) -> Syntax? { node.hasSequenceExpr ? nil : node }

    override func visit(_ node: SequenceExprSyntax) -> ExprSyntax {
        guard let inner = super.visit(node).as(SequenceExprSyntax.self), Self.isWellFormed(inner) else { return ExprSyntax(node) }
        let shift = node.position.utf8Offset - inner.position.utf8Offset
        do {
            // The handler is a throwing one on purpose: folding throws some errors
            // whatever the handler does, and would do it to a caller that isn't
            // looking if the handler couldn't throw.
            return try table.foldSingle(inner) { (error: OperatorError) throws in errors.append((error, shift)) }
        } catch {
            if let error = error as? OperatorError { errors.append((error, shift)) }
            return ExprSyntax(inner)
        }
    }

    /// Operand, operator, ..., operand: what `foldSingle` takes for granted.
    private static func isWellFormed(_ sequence: SequenceExprSyntax) -> Bool {
        var needsType = false
        var count = 0
        for element in sequence.elements {
            defer { count += 1 }
            if count % 2 == 0 {
                if needsType && !element.is(TypeExprSyntax.self) { return false }
                continue
            }
            switch element.kind {
            case .unresolvedIsExpr, .unresolvedAsExpr: needsType = true
            case .binaryOperatorExpr, .unresolvedTernaryExpr, .assignmentExpr, .arrowExpr: needsType = false
            default: return false
            }
        }
        return count % 2 == 1
    }
}
