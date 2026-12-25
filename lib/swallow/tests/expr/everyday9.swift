// A small spreadsheet: cells, formulas, a dependency graph, formatting.
infix operator <=>: ComparisonPrecedence
infix operator |>: AdditionPrecedence
prefix operator √
enum Order: Int8 { case less = -1, same, more }
extension Comparable { static func <=> (a: Self, b: Self) -> Order { a < b ? .less : a == b ? .same : .more } }
func |> <A, B>(a: A, f: (A) throws -> B) rethrows -> B { try f(a) }
prefix func √ (x: Double) -> Double { x.squareRoot() }

struct CellRef: Hashable, Comparable, CustomStringConvertible {
    var column: UInt16, row: Int32
    init(_ column: UInt16, _ row: Int32) { (self.column, self.row) = (column, row) }
    init?(parsing text: some StringProtocol) {
        var column: UInt16 = 0, row: Int32 = 0, sawDigit = false
        for unit in text.utf8 {
            switch unit {
            case UInt8(ascii: "A")...UInt8(ascii: "Z") where !sawDigit:
                let (high, overflow) = column.multipliedReportingOverflow(by: 26)
                guard !overflow else { return nil }
                column = high &+ UInt16(unit - UInt8(ascii: "A")) &+ 1
            case 48...57:
                sawDigit = true
                row = row &* 10 &+ Int32(unit &- 48)
            default: return nil
            }
        }
        guard column > 0, sawDigit, row > 0 else { return nil }
        self.init(column - 1, row - 1)
    }
    static func < (a: CellRef, b: CellRef) -> Bool { (a.row, a.column) < (b.row, b.column) }
    var description: String {
        var letters: [UInt8] = [], n = Int(column) + 1
        repeat { n -= 1; letters.append(UInt8(65 + n % 26)); n /= 26 } while n > 0
        return String(decoding: letters.reversed(), as: UTF8.self) + "\(row + 1)"
    }
}

enum Value: Equatable { case empty, number(Double), text(String), flag(Bool), failure(Problem)
    enum Problem: String, Error, CaseIterable { case cycle, badReference = "ref", type, divide }
    var asNumber: Double? {
        switch self {
        case .number(let x): x
        case .flag(let b): b ? 1 : 0
        case .empty: 0
        case .text(let s) where s.isEmpty: 0
        case .text, .failure: nil
        }
    }
}
extension Value: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral {
    init(floatLiteral x: Double) { self = .number(x) }
    init(integerLiteral x: Int) { self = .number(Double(x)) }
    init(stringLiteral x: String) { self = .text(x) }
    init(booleanLiteral x: Bool) { self = .flag(x) }
}

indirect enum Formula {
    case constant(Value), cell(CellRef), range(CellRef, CellRef)
    case unary(op: Unary, Formula), binary(Formula, op: Binary, Formula)
    case call(name: String, args: [Formula])
    enum Unary { case minus, not }
    enum Binary: String, CaseIterable { case add = "+", subtract = "-", multiply = "*", divide = "/", equal = "=", concat = "&"
        var strength: Int { switch self { case .multiply, .divide: 3; case .add, .subtract: 2; case .concat: 1; case .equal: 0 } }
    }
    static func + (a: Formula, b: Formula) -> Formula { .binary(a, op: .add, b) }
    static prefix func - (a: Formula) -> Formula { .unary(op: .minus, a) }
    func visit(_ body: (CellRef) -> Void) {
        switch self {
        case .constant: break
        case .cell(let c): body(c)
        case let .range(a, b):
            for row in a.row...max(a.row, b.row) { for column in a.column...max(a.column, b.column) { body(CellRef(column, row)) } }
        case .unary(_, let f): f.visit(body)
        case .binary(let a, _, let b): a.visit(body); b.visit(body)
        case .call(_, let args): args.forEach { $0.visit(body) }
        }
    }
    var references: Set<CellRef> { var out: Set<CellRef> = []; visit { out.insert($0) }; return out }
}

struct Lexer: Sequence, IteratorProtocol {
    enum Token: Equatable { case number(Double), text(String), name(Substring), symbol(Character), end }
    private(set) var rest: Substring
    var peeked: Token?
    init(_ text: String) { rest = text[...] }
    private mutating func take(while test: (Character) -> Bool) -> Substring {
        let part = rest.prefix(while: test)
        defer { rest = rest.dropFirst(part.count) }
        return part
    }
    mutating func next() -> Token? {
        if let token = peeked.take() { return token }
        _ = take { $0 == " " }
        guard let first = rest.first else { return nil }
        if first.isNumber {
            var value = 0.0, scale: Double?
            for c in take(while: { $0.isNumber || $0 == "." }) {
                if let digit = c.wholeNumberValue {
                    if let s = scale { value += Double(digit) * s; scale = s / 10 } else { value = value * 10 + Double(digit) }
                } else { scale = scale ?? 0.1 }
            }
            return .number(value)
        }
        if first == "\"" {
            rest.removeFirst()
            let body = take { $0 != "\"" }
            if !rest.isEmpty { rest.removeFirst() }
            return .text(String(body))
        }
        if first.isLetter { return .name(take { $0.isLetter || $0.isNumber }) }
        rest.removeFirst()
        return .symbol(first)
    }
    mutating func peek() -> Token { if peeked == nil { peeked = next() }; return peeked ?? .end }
}

struct Parser {
    enum Failure: Error, Equatable { case unexpected(Lexer.Token), depth(limit: Int) }
    var lexer: Lexer, depth = 0
    static let limit = 64
    mutating func parse() throws(Failure) -> Formula {
        let formula = try expression(0)
        guard case .end = lexer.peek() else { throw .unexpected(lexer.peek()) }
        return formula
    }
    private mutating func nested<T>(_ body: (inout Parser) throws(Failure) -> T) throws(Failure) -> T {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.limit else { throw .depth(limit: Self.limit) }
        return try body(&self)
    }
    private mutating func expression(_ strength: Int) throws(Failure) -> Formula {
        var left = try primary()
        while case .symbol(let c) = lexer.peek(), let op = Formula.Binary(rawValue: String(c)), op.strength >= strength {
            _ = lexer.next()
            let right = try nested { p throws(Failure) in try p.expression(op.strength + 1) }
            left = .binary(left, op: op, right)
        }
        return left
    }
    private mutating func primary() throws(Failure) -> Formula {
        switch lexer.next() {
        case .number(let x)?: return .constant(.number(x))
        case .text(let s)?: return .constant(.text(s))
        case .symbol("-")?: return -(try nested { (p) throws(Failure) in try p.primary() })
        case .symbol("(")?:
            let inner = try nested { (p: inout Parser) throws(Failure) -> Formula in try p.expression(0) }
            try expect(")")
            return inner
        case .name(let name)?:
            if lexer.peek() == .symbol("(") { _ = lexer.next(); return try .call(name: String(name), args: arguments()) }
            guard let a = CellRef(parsing: name) else { return .constant(.failure(.badReference)) }
            if case .symbol(":") = lexer.peek() {
                _ = lexer.next()
                if case .name(let other)? = lexer.next(), let b = CellRef(parsing: other) { return .range(min(a, b), max(a, b)) }
                return .constant(.failure(.badReference))
            }
            return .cell(a)
        case let token: throw .unexpected(token ?? .end)
        }
    }
    private mutating func arguments() throws(Failure) -> [Formula] {
        var out: [Formula] = []
        if lexer.peek() == .symbol(")") { _ = lexer.next(); return out }
        func more(_ lexer: inout Lexer) -> Bool { if lexer.peek() == .symbol(",") { _ = lexer.next(); return true }; return false }
        repeat { out.append(try expression(0)) } while more(&lexer)
        try expect(")")
        return out
    }
    private mutating func expect(_ c: Character) throws(Failure) { let token = lexer.next() ?? .end; if token != .symbol(c) { throw .unexpected(token) } }
}

final class Sheet {
    struct Cell { var formula: Formula?; var value: Value = .empty; var users: Set<CellRef> = [] }
    typealias Function = (_ sheet: Sheet, _ args: [Formula]) -> Value
    private var cells: [CellRef: Cell] = [:]
    private var functions: [String: Function] = [:]
    var onChange: ((CellRef, _ old: Value, _ new: Value) -> Void)?
    lazy var stats = (reads: 0, writes: 0)
    private(set) var generation = 0 { didSet { if generation % 100 == 0 { stats = (0, 0) } } }

    init() {
        functions["SUM"] = { sheet, args in sheet.fold(args, 0, +) }
        functions["MAX"] = { $0.fold($1, -.infinity) { Swift.max($0, $1) } }
        functions["COUNT"] = { sheet, args in .number(Double(args.lazy.map { sheet.values(of: $0).count }.reduce(0, +))) }
        functions["IF"] = { [unowned self] _, args in
            guard args.count == 3, let test = evaluate(args[0]).asNumber else { return .failure(.type) }
            return evaluate(args[test != 0 ? 1 : 2])
        }
        functions["ROOT"] = { s, a in a.first.flatMap { s.evaluate($0).asNumber }.map { .number(√$0) } ?? .failure(.type) }
    }
    subscript(ref: CellRef) -> Value { get { stats.reads += 1; return cells[ref]?.value ?? .empty } set { set(ref, nil, newValue) } }
    subscript(name: String, default fallback: @autoclosure () -> Value = .empty) -> Value { CellRef(parsing: name).map { self[$0] } ?? fallback() }
    func enter(_ text: String, at ref: CellRef) throws(Parser.Failure) {
        guard text.hasPrefix("=") else { self[ref] = .text(text); return }
        var parser = Parser(lexer: Lexer(String(text.dropFirst())))
        set(ref, try parser.parse(), .empty)
    }
    private func set(_ ref: CellRef, _ formula: Formula?, _ value: Value) {
        for old in cells[ref]?.formula?.references ?? [] { cells[old]?.users.remove(ref) }
        cells[ref, default: Cell()].formula = formula
        formula?.references.forEach { cells[$0, default: .init()].users.insert(ref) }
        stats.writes += 1
        generation &+= 1
        update(from: ref, value)
    }
    private func update(from start: CellRef, _ value: Value) {
        var order: [CellRef] = [], state: [CellRef: Bool] = [:], cyclic = false
        func walk(_ at: CellRef) {
            if let isDone = state[at] { if !isDone { cyclic = true }; return }
            state[at] = false
            for user in (cells[at]?.users ?? []).sorted() { walk(user) }
            state[at] = true
            order.append(at)
        }
        walk(start)
        for ref in order.reversed() {
            let old = cells[ref]?.value ?? .empty
            let new: Value = if cyclic { .failure(.cycle) } else if let f = cells[ref]?.formula { evaluate(f) } else if ref == start { value } else { old }
            guard old != new else { continue }
            cells[ref]?.value = new
            onChange?(ref, old, new)
        }
    }
    func values(of f: Formula) -> [Value] {
        guard case let .range(a, b) = f else { return [evaluate(f)] }
        return (a.row...b.row).flatMap { row in (min(a.column, b.column)...max(a.column, b.column)).map { self[CellRef($0, row)] } }
    }
    private func fold(_ args: [Formula], _ start: Double, _ join: (Double, Double) -> Double) -> Value {
        var sum = start
        for value in args.flatMap(values(of:)) {
            guard let x = value.asNumber else { if case .failure = value { return value }; continue }
            sum = join(sum, x)
        }
        return .number(sum)
    }
    func evaluate(_ f: Formula) -> Value {
        switch f {
        case .constant(let v): return v
        case .cell(let c): return self[c]
        case .range: return .failure(.type)
        case .unary(op: .minus, let f): return evaluate(f).asNumber.map { .number(-$0) } ?? .failure(.type)
        case .unary(op: .not, let f): return evaluate(f).asNumber.map { Value.flag($0 == 0) } ?? .failure(.type)
        case .call(let name, let args): return functions[name]?(self, args) ?? .failure(.badReference)
        case .binary(let a, op: .concat, let b): return .text("\(evaluate(a))\(evaluate(b))")
        case .binary(let a, .equal, let b): return .flag(evaluate(a) == evaluate(b))
        case let .binary(a, op, b):
            guard let x = evaluate(a).asNumber, let y = evaluate(b).asNumber else { return .failure(.type) }
            switch (op, y) {
            case (.divide, 0): return .failure(.divide)
            case (.divide, _): return .number(x / y)
            case (.add, _): return .number(x + y)
            case (.subtract, _): return .number(x - y)
            default: return .number(x * y)
            }
        }
    }
}
extension Value: CustomStringConvertible {
    var description: String {
        switch self {
        case .empty: ""
        case .number(let x) where x == x.rounded(.towardZero) && abs(x) < 1e15: "\(Int(x))"
        case .number(let x): "\(Int(x)).\(Int((abs(x) * 100).rounded()) % 100)"
        case .text(let s): s
        case .flag(let b): b ? "TRUE" : "FALSE"
        case .failure(let p): "#" + p.rawValue.uppercased()
        }
    }
}
func columnWidths(_ rows: [[Value]]) -> [Int] {
    rows.reduce(into: []) { widths, row in
        for (i, v) in row.enumerated() { let n = v.description.count; if i < widths.count { widths[i] = max(widths[i], n) } else { widths.append(n) } }
    }
}
func table(_ rows: [[Value]], separator: String = " | ") -> String {
    let widths = columnWidths(rows)
    return rows.map { row in zip(row, widths).map { v, w in v.description + String(repeating: " ", count: w - v.description.count) }.joined(separator: separator) }.joined(separator: "\n")
}
func show(_ parts: String...) { for p in parts { print(p) } }
func run() {
    let sheet = Sheet()
    var changes: [(CellRef, Value)] = []
    sheet.onChange = { ref, _, new in changes.append((ref, new)) }
    let a1 = CellRef(0, 0), b1 = CellRef(1, 0), c1 = CellRef(parsing: "C1")!
    sheet[a1] = 4
    sheet[b1] = 2.5
    do {
        try sheet.enter("=SUM(A1:B1) * 2 - ROOT(A1)", at: c1)
        try sheet.enter("=(", at: a1)
    } catch .unexpected(let token) where token == .end { show("end") }
    catch { show("other") }
    let order = [a1, c1, b1].sorted { ($0 <=> $1) == .less } |> { $0.map(\.description) }
    show(order.joined(separator: ","), sheet["C1"].description, sheet["zz", default: .flag(true)].description)
    show(table([["a", 1, true], [sheet[c1], .failure(.cycle)]]))
    show("\(changes.count)", changes.last.map { "\($0.0)=\($0.1)" } ?? "none")
}
