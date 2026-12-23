// Swallow's front end (SELF_HOST_ROADMAP.md SH4): Swift source in, syntax trees
// and diagnostics out, on the vendored swift-syntax. No I/O: the caller reads the
// files and prints the messages.
//
//   let front = SwlFrontEnd()
//   let swift = front.addModule("Swift", stdlibSources)     // [SwlSource]
//   let main = front.addModule("main", programSources)
//   for file in main.files { use(file.resolved) }           // #if gone, operators folded
//   for d in front.diagnostics { print(front.format(d)) }
//
// Every file goes through: parse; syntax errors; `#if`, against one fixed
// configuration (SwlBuildConfiguration); and, once all of a module's files have
// got that far, operator folding, with the module's own operators and precedence
// groups and those of the modules added before it.
//
// Bad source gives diagnostics, never a trap: SwlLimits bounds what a file can
// make the parser and the tree walks use, and a file that goes over gets one error
// and stays unresolved.

/// A source file to compile. `path` is only used in messages.
public struct SwlSource {
    public var path: String
    public var bytes: [UInt8]
    public init(path: String, bytes: [UInt8]) { self.path = path; self.bytes = bytes }
}

/// Byte offsets into a file, `end` not included.
public struct SwlRange: Equatable {
    public var start: Int
    public var end: Int
    public init(_ start: Int, _ end: Int) { self.start = start; self.end = end }
}

public enum SwlSeverity: Equatable {
    case error, warning, remark
}

/// Text to put in place of `range`.
public struct SwlEdit {
    public var range: SwlRange
    public var replacement: [UInt8]
}

/// A change that would fix a problem.
public struct SwlFixIt {
    public var message: String
    public var edits: [SwlEdit]
}

public struct SwlNote {
    public var message: String
    /// Index into `SwlFrontEnd.files`.
    public var file: Int
    public var range: SwlRange
}

/// A message about the source. It holds no part of the tree.
public struct SwlDiagnostic {
    public var severity: SwlSeverity
    public var message: String
    /// The kind of message, e.g. "SwiftParser.MissingNodesError".
    public var id: String
    /// Index into `SwlFrontEnd.files`.
    public var file: Int
    /// Empty where something is missing.
    public var range: SwlRange
    public var notes: [SwlNote] = []
    public var fixIts: [SwlFixIt] = []
}

/// One file of a module.
public final class SwlFile {
    /// Index into `SwlFrontEnd.files`.
    public let index: Int
    public let path: String
    public let source: [UInt8]
    /// As parsed: `tree.syntaxTextBytes == source`, whatever the source.
    public let tree: SourceFileSyntax
    /// `tree` with only the active `#if` clauses, and operator sequences folded into
    /// InfixOperatorExpr, TernaryExpr, AsExpr and IsExpr. Its positions are those of
    /// the shortened text: use `range(of:)` and `offset(of:)` for the file's.
    /// The same as `tree` if `isOverLimit`.
    public internal(set) var resolved: SourceFileSyntax
    /// In source order.
    public internal(set) var diagnostics: [SwlDiagnostic] = []
    /// The file is nested too deeply, or too long, to be worked on.
    public let isOverLimit: Bool
    /// `tree` prints back as `source`. Always true, unless there is a bug.
    public let roundTrips: Bool
    /// Height of `tree`, counting what folding adds (swlMeasure).
    public let treeHeight: Int
    var map = SwlPositionMap()
    /// Some diagnostics were left out.
    var isTruncated = false
    private lazy var lineStarts = swlLineStarts(source)

    init(index: Int, source: SwlSource, tree: SourceFileSyntax, isOverLimit: Bool, roundTrips: Bool, treeHeight: Int) {
        self.index = index
        self.path = source.path
        self.source = source.bytes
        self.tree = tree
        self.resolved = tree
        self.isOverLimit = isOverLimit
        self.roundTrips = roundTrips
        self.treeHeight = treeHeight
    }

    /// Where a node of `resolved` is in the file, without its outer trivia. Empty for
    /// a missing node.
    public func range(of node: some SyntaxProtocol) -> SwlRange {
        map.original(node.positionAfterSkippingLeadingTrivia.utf8Offset, node.endPositionBeforeTrailingTrivia.utf8Offset)
    }

    /// Where the text at a position in `resolved` is in the file.
    public func offset(of position: AbsolutePosition) -> Int { map.original(position.utf8Offset) }

    /// Line and column of a byte, from 1; columns count bytes, as swiftc's do.
    /// `#sourceLocation` is not applied.
    public func location(_ offset: Int) -> (line: Int, column: Int) {
        let offset = max(0, min(offset, source.count))
        var low = 0, high = lineStarts.count
        while low < high {
            let middle = (low + high) / 2
            if lineStarts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return (low, offset - lineStarts[low - 1] + 1)
    }

    /// A line's text, without its line break.
    func line(_ number: Int) -> ArraySlice<UInt8> {
        guard number >= 1, number <= lineStarts.count else { return [] }
        var end = number < lineStarts.count ? lineStarts[number] : source.count
        let start = lineStarts[number - 1]
        while end > start, source[end - 1] == 10 || source[end - 1] == 13 { end -= 1 }
        return source[start..<end]
    }
}

/// Files compiled together: they share operators.
public final class SwlModule {
    public let name: String
    public internal(set) var files: [SwlFile] = []
    /// Its operators and precedence groups, over those of the modules before it.
    public internal(set) var operators = OperatorTable()

    init(name: String) { self.name = name }
}

public final class SwlFrontEnd {
    public let configuration: SwlBuildConfiguration
    public let limits: SwlLimits
    public private(set) var modules: [SwlModule] = []
    /// Every module's files.
    public private(set) var files: [SwlFile] = []
    private let languageFeatures: Parser.LanguageFeatures
    private var operators: OperatorTable

    /// `standardOperators`: start from a copy of the stdlib's operators, for checking
    /// files without the stdlib's sources.
    public init(configuration: SwlBuildConfiguration = SwlBuildConfiguration(), limits: SwlLimits = SwlLimits(),
                standardOperators: Bool = false) {
        self.configuration = configuration
        self.limits = limits
        operators = standardOperators ? OperatorTable.standardOperators : OperatorTable()
        languageFeatures = configuration.parserFeatures
    }

    public var diagnostics: [SwlDiagnostic] { files.flatMap(\.diagnostics) }
    public var hasErrors: Bool { files.contains { $0.diagnostics.contains { $0.severity == .error } } }

    /// Parses and resolves a module's files. It sees the operators of the modules
    /// added before it, so add the stdlib first.
    @discardableResult
    public func addModule(_ name: String, _ sources: [SwlSource]) -> SwlModule {
        let module = SwlModule(name: name)
        modules.append(module)
        for source in sources {
            let file = parse(source)
            files.append(file)
            module.files.append(file)
        }
        operators = collectOperators(module)
        module.operators = operators
        for file in module.files where !file.isOverLimit { fold(file, operators) }
        return module
    }

    // MARK: Parsing

    /// Parses a file and nothing more: the only diagnostic it can have is that it is
    /// over a limit. It joins no module, and nothing is kept but `files`' entry.
    public func parseOnly(_ source: SwlSource) -> SwlFile {
        let file = makeTree(source)
        files.append(file)
        return file
    }

    private func parse(_ source: SwlSource) -> SwlFile {
        let file = makeTree(source)
        if !file.isOverLimit { resolve(file) }
        return file
    }

    private func makeTree(_ source: SwlSource) -> SwlFile {
        let index = files.count
        func over(_ tree: SourceFileSyntax, _ message: String, _ id: String, at offset: Int, roundTrips: Bool, height: Int) -> SwlFile {
            let file = SwlFile(index: index, source: source, tree: tree, isOverLimit: true, roundTrips: roundTrips, treeHeight: height)
            file.diagnostics = [SwlDiagnostic(severity: .error, message: message, id: "Swallow." + id, file: index, range: SwlRange(offset, offset))]
            return file
        }
        guard source.bytes.count <= limits.fileSize else {
            return over(Parser.parse(source: ""), "file is larger than \(limits.fileSize) bytes", "fileSize", at: 0, roundTrips: false, height: 0)
        }
        let (tree, shape) = source.bytes.withUnsafeBufferPointer { bytes in
            let tree = Parser.parse(source: bytes, maximumNestingLevel: limits.nesting, swiftVersion: .v5, languageFeatures: languageFeatures)
            return (tree, swlMeasure(tree.raw, source: bytes))
        }
        if tree.hasMaximumNestingLevelOverflow {
            let offset = swlOverflowOffset(tree.raw)
            return over(tree, "nesting is too deep, or the code too tangled, to parse", "nesting", at: offset,
                        roundTrips: shape.roundTrips, height: shape.height)
        }
        if shape.height > limits.treeHeight {
            return over(tree, "code is nested too deeply, or an expression has too many operators", "treeHeight", at: 0,
                        roundTrips: shape.roundTrips, height: shape.height)
        }
        return SwlFile(index: index, source: source, tree: tree, isOverLimit: false, roundTrips: shape.roundTrips, treeHeight: shape.height)
    }

    /// Syntax errors, and `#if`.
    private func resolve(_ file: SwlFile) {
        // Walks cache a node for everything they visit in the tree they are given, so
        // they get another root over the same nodes; it has the same node ids.
        let work = file.tree.anotherRoot
        let regions = work.configuredRegions(in: configuration)
        if work.hasError || work.hasWarning {
            // `#if compiler(>=9)` and the like may hold what we can't parse.
            let found = ParseDiagnosticsGenerator.diagnostics(for: work, maximumCount: limits.diagnostics + 1, ignoring: regions.isEmpty ? nil : {
                regions.isActive($0) == .unparsed
            })
            for diagnostic in found { add(diagnostic, to: file) }
        }
        for diagnostic in regions.diagnostics { add(diagnostic, to: file) }
        if !regions.isEmpty {
            let remover = SwlInactiveRemover(regions)
            if let resolved = remover.rewrite(work, detach: true).as(SourceFileSyntax.self) {
                file.resolved = resolved.anotherRoot
                file.map = SwlPositionMap(removed: remover.removed)
            }
        }
        sort(file)
    }

    // MARK: Operators

    /// The module's operators and precedence groups over `operators`. A module may
    /// declare again what another one has, but not what it has itself.
    private func collectOperators(_ module: SwlModule) -> OperatorTable {
        var own = OperatorTable()
        var fileOfRoot: [SyntaxIdentifier: SwlFile] = [:]
        var declared: [SwlFile] = []
        for file in module.files where !file.isOverLimit {
            let before = own.count
            let tree = file.resolved.anotherRoot
            fileOfRoot[Syntax(tree).id] = file
            own.addSourceFile(tree) { (error: OperatorError) in
                var diagnostic = make(error, file, shift: 0)
                let old: Syntax?
                switch error {
                case .operatorAlreadyExists(let existing, _): old = existing.syntax.map { Syntax($0) }
                case .groupAlreadyExists(let existing, _): old = existing.syntax.map { Syntax($0) }
                default: old = nil
                }
                if let old, let oldFile = fileOfRoot[old.root.id] {
                    diagnostic.notes = [SwlNote(message: "previous declaration is here", file: oldFile.index, range: oldFile.range(of: old))]
                }
                add(diagnostic, to: file)
            }
            if own.count != before { declared.append(file) }
        }
        var all = operators
        all.override(with: own)
        // Unknown groups are reported where they are named, and forgotten, so that
        // folding doesn't trip over them at every use.
        func unknown(_ name: String, _ node: Syntax?) {
            guard let node, let file = fileOfRoot[node.root.id] else { return }
            add(make(.missingGroup(name, referencedFrom: node), file, shift: 0), to: file)
        }
        for (name, group) in own.precedenceGraph.precedenceGroups {
            let known = group.relations.filter { all.precedenceGraph.lookupGroup($0.groupName) != nil }
            if known.count == group.relations.count { continue }
            for relation in group.relations where all.precedenceGraph.lookupGroup(relation.groupName) == nil {
                unknown(relation.groupName, relation.syntax.map { Syntax($0) })
            }
            all.precedenceGraph.precedenceGroups[name]?.relations = known
        }
        for (name, op) in own.infixOperators {
            let standard = "DefaultPrecedence"
            var group = op.precedenceGroup
            if let named = group, all.precedenceGraph.lookupGroup(named) == nil {
                unknown(named, op.syntax?.operatorPrecedenceAndTypes.map { Syntax($0.precedenceGroup) })
                group = nil
            }
            if group == nil, all.precedenceGraph.lookupGroup(standard) != nil { group = standard }
            if group != op.precedenceGroup {
                all.infixOperators[name] = Operator(kind: .infix, name: name, precedenceGroup: group, syntax: op.syntax)
            }
        }
        for file in declared { sort(file) }
        return all
    }

    private func fold(_ file: SwlFile, _ table: OperatorTable) {
        guard file.resolved.hasSequenceExpr else { return }
        let folder = SwlFolder(table)
        guard let folded = folder.rewrite(file.resolved.anotherRoot, detach: true).as(SourceFileSyntax.self) else { return }
        for (error, shift) in folder.errors {
            let diagnostic = make(error, file, shift: shift)
            // Folding looks the same operator up again as it goes.
            if file.diagnostics.contains(where: { $0.range == diagnostic.range && $0.id == diagnostic.id }) { continue }
            add(diagnostic, to: file)
        }
        file.resolved = folded.anotherRoot
        if !folder.errors.isEmpty { sort(file) }
    }

    // MARK: Diagnostics

    /// From a node of `file.resolved`, or of a detached copy of part of it that starts
    /// `shift` later in it.
    private func make(_ error: OperatorError, _ file: SwlFile, shift: Int) -> SwlDiagnostic {
        let node = error.diagnosticDisplayNode
        let start = node.positionAfterSkippingLeadingTrivia.utf8Offset + shift
        let end = node.endPositionBeforeTrailingTrivia.utf8Offset + shift
        return SwlDiagnostic(severity: .error, message: error.message, id: error.diagnosticID.text, file: file.index,
                             range: file.map.original(start, end))
    }

    /// From a diagnostic about `file.tree`.
    private func add(_ diagnostic: Diagnostic, to file: SwlFile) {
        func range(_ node: Syntax, from position: AbsolutePosition) -> SwlRange {
            let start = max(0, min(position.utf8Offset, file.source.count))
            // Something missing is reported just after what comes before it.
            if node.raw.byteLength == 0 { return SwlRange(start, start) }
            return SwlRange(start, max(start, min(node.endPositionBeforeTrailingTrivia.utf8Offset, file.source.count)))
        }
        let severity: SwlSeverity
        switch diagnostic.diagMessage.severity {
        case .error: severity = .error
        case .warning: severity = .warning
        case .note, .remark: severity = .remark
        }
        add(SwlDiagnostic(
            severity: severity, message: diagnostic.message, id: diagnostic.diagnosticID.text, file: file.index,
            range: range(diagnostic.node, from: diagnostic.position),
            notes: diagnostic.notes.map { SwlNote(message: $0.message, file: file.index, range: range($0.node, from: $0.position)) },
            fixIts: diagnostic.fixIts.map { fixIt in
                SwlFixIt(message: fixIt.message.message, edits: fixIt.edits.map {
                    SwlEdit(range: SwlRange($0.range.lowerBound.utf8Offset, $0.range.upperBound.utf8Offset), replacement: $0.replacementBytes)
                })
            }), to: file)
    }

    /// Past the limit, one more says that there were others: an error if one was, so
    /// that the file isn't taken for a good one.
    private func add(_ diagnostic: SwlDiagnostic, to file: SwlFile) {
        if file.diagnostics.count < limits.diagnostics { file.diagnostics.append(diagnostic); return }
        if file.isTruncated && (diagnostic.severity != .error || file.diagnostics.contains { $0.id == "Swallow.tooMany" && $0.severity == .error }) { return }
        file.diagnostics.removeAll { $0.id == "Swallow.tooMany" }
        file.isTruncated = true
        file.diagnostics.append(SwlDiagnostic(
            severity: diagnostic.severity == .error ? .error : .warning, message: "too many errors or warnings; the rest are not shown",
            id: "Swallow.tooMany", file: file.index, range: SwlRange(file.source.count, file.source.count)))
    }

    private func sort(_ file: SwlFile) {
        if file.diagnostics.count > 1 { file.diagnostics.sort { $0.range.start < $1.range.start } }
    }

    /// `path:line:column: error: message`, the source line with the range marked, and
    /// the same for each note, then the fix-its. No final line break.
    public func format(_ diagnostic: SwlDiagnostic) -> String {
        let kind: String
        switch diagnostic.severity {
        case .error: kind = "error"
        case .warning: kind = "warning"
        case .remark: kind = "remark"
        }
        var out = format(kind, diagnostic.message, files[diagnostic.file], diagnostic.range)
        for fixIt in diagnostic.fixIts {
            out += "\n  fix-it: " + fixIt.message
        }
        for note in diagnostic.notes {
            out += "\n" + format("note", note.message, files[note.file], note.range)
        }
        return out
    }

    private func format(_ kind: String, _ message: String, _ file: SwlFile, _ range: SwlRange) -> String {
        let (line, column) = file.location(range.start)
        var out = file.path + ":\(line):\(column): " + kind + ": " + message
        let text = file.line(line)
        guard text.count <= 200 else { return out }
        out += "\n" + String(decoding: text, as: UTF8.self) + "\n"
        // One mark per character, tabs kept, so that the marks line up.
        for (index, byte) in text.prefix(column - 1).enumerated() where byte & 0xc0 != 0x80 || index == 0 {
            out += byte == 9 ? "\t" : " "
        }
        out += "^"
        let marked = text.dropFirst(column).prefix(max(0, range.end - range.start - 1))
        for byte in marked where byte & 0xc0 != 0x80 { out += "~" }
        return out
    }
}

/// Offsets where lines start. `\n`, `\r\n` and `\r` end a line, as in the lexer.
private func swlLineStarts(_ source: [UInt8]) -> [Int] {
    var starts = [0]
    for i in source.indices {
        if source[i] == 10 || (source[i] == 13 && !(i + 1 < source.count && source[i + 1] == 10)) { starts.append(i + 1) }
    }
    return starts
}

/// Where the parser gave up: the text before the first node marked with it.
private func swlOverflowOffset(_ root: RawSyntax) -> Int {
    var node = root
    var offset = 0
    while let layout = node.layoutView {
        if node.kind == .unexpectedNodes { return offset + (node.firstToken(viewMode: .sourceAccurate)?.leadingTriviaByteLength ?? 0) }
        var next: RawSyntax? = nil
        for case let child? in layout.children {
            if child.recursiveFlags.contains(.hasMaximumNestingLevelOverflow) { next = child; break }
            offset += Int(child.byteLength)
        }
        guard let next else { return offset }
        node = next
    }
    return offset
}

extension SourceFileSyntax {
    /// The same tree under a new root, which has made none of its nodes yet.
    var anotherRoot: SourceFileSyntax {
        Syntax(raw: raw, rawNodeArena: raw.arenaReference.retained).cast(SourceFileSyntax.self)
    }
}

extension MessageID {
    var text: String { domain + "." + id }
}

extension OperatorTable {
    var count: Int {
        precedenceGraph.precedenceGroups.count + infixOperators.count + prefixOperators.count + postfixOperators.count
    }

    mutating func override(with other: OperatorTable) {
        var groups = precedenceGraph.precedenceGroups
        for (name, group) in other.precedenceGraph.precedenceGroups { groups[name] = group }
        // One by one, because the graph also keeps who says `lowerThan` of whom.
        precedenceGraph = PrecedenceGraph()
        for name in groups.keys.sorted() { precedenceGraph.add(groups[name]!) { _ in } }
        for (name, op) in other.infixOperators { infixOperators[name] = op }
        for (name, op) in other.prefixOperators { prefixOperators[name] = op }
        for (name, op) in other.postfixOperators { postfixOperators[name] = op }
    }
}
