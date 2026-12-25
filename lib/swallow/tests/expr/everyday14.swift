// A spreadsheet: cells, formulas, a dependency graph, formats, undo by key paths.
precedencegroup Pipe { associativity: left higherThan: AssignmentPrecedence lowerThan: TernaryPrecedence }
infix operator |>: Pipe
infix operator =~: ComparisonPrecedence
postfix operator %%
func |> <A, B>(a: A, f: (A) throws -> B) rethrows -> B { try f(a) }
postfix func %% (x: Double) -> Double { x / 100 }
struct Address: Hashable, Comparable, LosslessStringConvertible {
    let column: Int, row: Int
    init(_ column: Int, _ row: Int) { (self.column, self.row) = (column, row) }
    init?(_ text: String) {
        var column = 0, rest = text[...]
        while let c = rest.first?.asciiValue, case 65...90 = c { column = column * 26 + Int(c - 64); rest.removeFirst() }
        guard column > 0, let row = Int(rest), row > 0 else { return nil }
        self.init(column - 1, row - 1)
    }
    var description: String {
        var letters = "", n = column + 1
        repeat { letters = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + letters; n = (n - 1) / 26 } while n > 0
        return letters + "\(row + 1)"
    }
    static func < (a: Self, b: Self) -> Bool { (a.row, a.column) < (b.row, b.column) }
}
struct Block: Sequence {
    let from: Address, to: Address
    func makeIterator() -> some IteratorProtocol<Address> { (from.row...to.row).lazy.flatMap { row in (from.column...to.column).lazy.map { Address($0, row) } }.makeIterator() }
    static func =~ (a: Address, b: Block) -> Bool { b.from.row...b.to.row ~= a.row && b.from.column...b.to.column ~= a.column }
}
enum Value: Equatable, CustomStringConvertible {
    case empty, number(Double), text(String), failure(Fault)
    enum Fault: String, Error, CaseIterable { case cycle = "#CYCLE", division = "#DIV/0", value = "#VALUE", syntax = "#ERR", name = "#NAME" }
    var number: Double { get throws(Fault) { switch self { case .empty: 0; case .number(let n): n; case .text(let t): if let n = Double(t) { n } else { throw .value }; case .failure(let f): throw f } } }
    var description: String { switch self { case .empty: ""; case let .number(n) where n == n.rounded() && abs(n) < 1e15: "\(Int(n))"; case let .number(n): "\(n)"; case .text(let t): t; case .failure(let f): f.rawValue } }
}
extension Value: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByStringLiteral { init(floatLiteral v: Double) { self = .number(v) }; init(integerLiteral v: Int) { self = .number(.init(v)) }; init(stringLiteral v: String) { self = .text(v) } }
protocol Visitor<Result> { associatedtype Result; associatedtype Failure: Error = Never; mutating func visit(_ f: Formula) throws(Failure) -> Result }
indirect enum Formula {
    case constant(Value), cell(Address), block(Block), negate(Formula), call(String, [Formula]), binary(Formula, Op, Formula)
    enum Op: Character { case add = "+", subtract = "-", multiply = "*", divide = "/", join = "&", less = "<", equal = "="
        var power: Int { switch self { case .less, .equal: 1; case .join: 2; case .add, .subtract: 3; case .multiply, .divide: 4 } } }
    func accept<V: Visitor>(_ v: inout V) throws(V.Failure) -> V.Result { try v.visit(self) }
    var children: [Formula] { switch self { case .constant, .cell, .block: []; case .negate(let f): [f]; case .call(_, let list): list; case .binary(let a, _, let b): [a, b] } }
}
struct References: Visitor { var found: Set<Address> = []
    mutating func visit(_ f: Formula) { switch f { case .cell(let a): found.insert(a); case .block(let b): found.formUnion(b); default: for c in f.children { c.accept(&self) } } } }
struct Parser {
    private var rest: Substring
    init(_ s: String) { rest = s[...] }
    private mutating func skip() { rest = rest.drop(while: \.isWhitespace) }
    private mutating func take(_ c: Character) -> Bool { skip(); return rest.first == c ? { rest.removeFirst(); return true }() : false }
    private mutating func word(_ ok: (Character) -> Bool) -> String { let w = rest.prefix(while: ok); rest = rest[w.endIndex...]; return String(w) }
    static func parse(_ s: String) throws(Value.Fault) -> Formula { var p = Parser(s); let f = try p.binary(0); p.skip(); guard p.rest.isEmpty else { throw .syntax }; return f }
    private mutating func binary(_ least: Int) throws(Value.Fault) -> Formula {
        var left = try primary()
        while skip(as: ()), let op = rest.first.flatMap(Formula.Op.init), op.power > least { rest = rest.dropFirst(); left = .binary(left, op, try binary(op.power)) }
        return left
    }
    private mutating func skip(as _: Void) -> Bool { skip(); return true }
    private mutating func primary() throws(Value.Fault) -> Formula {
        if take("-") { return .negate(try primary()) }
        if take("(") { let f = try binary(0); guard take(")") else { throw .syntax }; return f }
        if take("\"") { defer { _ = take("\"") }; return .constant(.text(word { $0 != "\"" })) }
        guard let c = rest.first else { throw .syntax }
        if c.isNumber { guard let n = Double(word { $0.isNumber || $0 == "." }) else { throw .syntax }; return .constant(.number(take("%") ? n%% : n)) }
        let name = word { $0.isLetter || $0.isNumber }
        if take("(") {
            var list: [Formula] = []
            if !take(")") { repeat { list.append(try binary(0)) } while take(","); guard take(")") else { throw .syntax } }
            return .call(name, list)
        }
        guard let a = Address(name) else { throw .name }
        guard take(":") else { return .cell(a) }
        guard let b = Address(word { $0.isLetter || $0.isNumber }) else { throw .syntax }
        return .block(.init(from: min(a, b), to: max(a, b)))
    }
}
final class Sheet {
    struct Cell { var input = ""; var formula: Formula?; var value: Value = .empty; var width: Int? = nil, format: Format = .plain }
    enum Format: Equatable { case plain, fixed(Int), percent }
    private var cells: [Address: Cell] = [:], users: [Address: Set<Address>] = [:], undo: [(Sheet) -> Void] = []
    var observers: [ObjectIdentifier: (Address, Value) -> Void] = [:]
    subscript(_ a: Address) -> Value { _read { yield cells[a, default: .init()].value } }
    subscript<T>(_ a: Address, _ path: WritableKeyPath<Cell, T>) -> T {
        get { cells[a, default: Cell()][keyPath: path] }
        set { let old = self[a, path]; undo.append { $0.cells[a, default: Cell()][keyPath: path] = old }; cells[a, default: Cell()][keyPath: path] = newValue }
    }
    static let functions: [String: ([Double]) throws(Value.Fault) -> Double] = [
        "SUM": { $0.reduce(0, +) }, "MAX": { $0.max() ?? 0 }, "MIN": { $0.min() ?? 0 }, "COUNT": { Double($0.count) },
        "AVG": { v throws(Value.Fault) in if v.isEmpty { throw .division }; return v.reduce(0) { $0 + $1 } / Double(v.count) },
    ]
    func evaluate(_ f: Formula, from: Address) throws(Value.Fault) -> Value {
        switch f {
        case .constant(let v): return v
        case .cell(let a): if case .failure(let e) = self[a] { throw e }; return self[a]
        case .block: throw .value
        case .negate(let f): return .number(-(try evaluate(f, from: from).number))
        case .call("IF", let list) where 2...3 ~= list.count: return try evaluate(list[try evaluate(list[0], from: from).number != 0 ? 1 : list.count - 1], from: from)
        case let .call(name, list):
            guard let function = Self.functions[name] else { throw .name }
            var numbers: [Double] = []
            for f in list { if case .block(let b) = f { for a in b where self[a] != .empty { numbers.append(try self[a].number) } } else { numbers.append(try evaluate(f, from: from).number) } }
            return .number(try function(numbers))
        case let .binary(a, op, b):
            let (x, y) = (try evaluate(a, from: from), try evaluate(b, from: from))
            if op == .join { return .text("\(x)\(y)") }
            if op == .equal { return x == y ? 1 : 0 }
            let (l, r) = (try x.number, try y.number)
            return switch op { case .add: .number(l + r); case .subtract: .number(l - r); case .multiply: .number(l * r); case .less: l < r ? 1.0 : 0.0
            case .divide: if r == 0 { throw .division } else { .number(l / r) }
            case .join, .equal: .empty }
        }
    }
    func set(_ a: Address, _ input: String) {
        var before = References(), after = References()
        self[a, \.formula]?.accept(&before)
        self[a, \.input] = input
        if input.first == "=" {
            do { let f = try Parser.parse(String(input.dropFirst())); f.accept(&after); self[a, \.formula] = f } catch { self[a, \.formula] = nil; self[a, \.value] = .failure(error) }
        } else { self[a, \.formula] = nil; self[a, \.value] = Double(input).map(Value.number) ?? (input.isEmpty ? .empty : .text(input)) }
        before.found.subtracting(after.found).forEach { users[$0]?.remove(a) }
        after.found.forEach { users[$0, default: []].insert(a) }
        update(a)
    }
    private func update(_ start: Address) {
        var order: [Address] = [], state: [Address: Bool] = [:], isCyclic = false
        func walk(_ a: Address) { switch state[a] { case true?: return; case false?: isCyclic = true; case nil: state[a] = false; users[a]?.sorted().forEach(walk); state[a] = true; order.append(a) } }
        walk(start)
        for a in order.reversed() {
            if isCyclic { cells[a, default: Cell()].value = .failure(.cycle) } else if let f = cells[a]?.formula { do { cells[a]!.value = try evaluate(f, from: a) } catch { cells[a]?.value = .failure(error) } }
            for (_, tell) in observers { tell(a, self[a]) }
        }
    }
    func revert(_ n: Int = 1) { for _ in 0..<n { undo.popLast()?(self) } }
    func render(_ b: Block) -> String {
        let widths = Dictionary(grouping: b, by: \.column).mapValues { $0.map { self[$0, \.width] ?? "\(self[$0])".count }.max() ?? 0 }
        return Dictionary(grouping: b) { $0.row }.sorted { $0.key < $1.key }.map { _, row in
            row.sorted().map { a in let t = show(a); return String(repeating: " ", count: Swift.max(0, widths[a.column, default: 0] - t.count)) + t }.joined(separator: "|")
        }.joined(separator: "\n")
    }
    private func show(_ a: Address) -> String {
        switch (self[a], cells[a]?.format) {
        case (.number(let n), .percent?): "\((n * 100).rounded())%"
        case (.number(let n), .fixed(let d)?) where d > 0: { (x: Double) in "\(x)" }((0..<d).reduce(n) { x, _ in x * 10 }.rounded(.down) / (0..<d).reduce(1) { x, _ in x * 10 })
        case (let v, _): v |> { "\($0)" }
        }
    }
}
func demo() -> [String] {
    let s = Sheet(); var log: [String] = []
    s.observers[ObjectIdentifier(s)] = { log.append("\($0)=\($1)") }
    for (i, text) in ["1", "2.5", "=A1+B1*2", "=SUM(A1:C1)/AVG(A1:B1)", "=IF(A1<B1, \"yes\" & C1, 50%)", "=1/0"].enumerated() { s.set(Address(i, 0), text) }
    s.set(.init("A1")!, "=C1"); s.revert(3)
    s[Address(1, 0), \.format] = .fixed(2); s[Address(2, 0), \.width]? += 3
    let block = Block(from: .init(0, 0), to: Address(5, 1))
    return log + [s.render(block), "\(Address(27, 3) =~ block)", Value.Fault.allCases.map(\.rawValue).joined()] + block.prefix(2).map(String.init(describing:))
}
