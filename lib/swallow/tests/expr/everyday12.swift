// A path tracer's math, a config parser with result types, and an event system.
struct Vec: Equatable { var x, y, z: Float
    init(_ x: Float, _ y: Float, _ z: Float) { self.x = x; self.y = y; self.z = z }
    init(all v: Float) { self.init(v, v, v) }
    static let up = Vec(0, 1, 0), zero = Self(all: 0)
    static func + (a: Vec, b: Vec) -> Vec { .init(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: Vec, b: Vec) -> Vec { .init(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (a: Vec, k: Float) -> Vec { .init(a.x * k, a.y * k, a.z * k) }
    static func * (k: Float, a: Vec) -> Vec { a * k }
    static prefix func - (a: Vec) -> Vec { a * -1 }
    static func += (a: inout Vec, b: Vec) { a = a + b }
    static func *= (a: inout Vec, k: Float) { a = k * a }
    func dot(_ o: Vec) -> Float { x * o.x + y * o.y + z * o.z }
    func cross(_ o: Vec) -> Vec { .init(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x) }
    var length: Float { dot(self).squareRoot() }
    var unit: Vec { self * (1 / max(length, .leastNormalMagnitude)) }
    subscript(_ axis: Int) -> Float { get { axis == 0 ? x : axis == 1 ? y : z } set { switch axis { case 0: x = newValue; case 1: y = newValue; default: z = newValue } } }
}
struct Ray { var origin: Vec, direction: Vec; func at(_ t: Float) -> Vec { origin + t * direction } }
struct Hit { var t: Float, normal: Vec, material: any Material; var point = Vec.zero }
protocol Hittable { func hit(_ r: Ray, in range: ClosedRange<Float>) -> Hit?; var bounds: (low: Vec, high: Vec) { get } }
protocol Material: AnyObject { func scatter(_ r: Ray, _ h: Hit, using g: inout some RandomNumberGenerator) -> (ray: Ray, tint: Vec)?; var glow: Vec { get } }
extension Material { var glow: Vec { .zero } }
struct LCG: RandomNumberGenerator { var s: UInt64 = 42; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s } }
extension RandomNumberGenerator {
    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func inSphere() -> Vec { while true { let p = Vec(unit(), unit(), unit()) * 2 - Vec(all: 1); if p.dot(p) < 1 { return p } } }
}
final class Matte: Material { let tint: Vec; init(_ tint: Vec) { self.tint = tint }
    func scatter(_ r: Ray, _ h: Hit, using g: inout some RandomNumberGenerator) -> (ray: Ray, tint: Vec)? { (Ray(origin: h.point, direction: h.normal + g.inSphere().unit), tint) } }
final class Metal: Material { let tint: Vec, fuzz: Float; init(_ tint: Vec, fuzz: Float = 0) { (self.tint, self.fuzz) = (tint, min(fuzz, 1)) }
    func scatter<G: RandomNumberGenerator>(_ r: Ray, _ h: Hit, using g: inout G) -> (ray: Ray, tint: Vec)? {
        let d = r.direction.unit, out = d - 2 * d.dot(h.normal) * h.normal + fuzz * g.inSphere()
        return out.dot(h.normal) > 0 ? (.init(origin: h.point, direction: out), tint) : nil
    } }
final class Lamp: Material { var glow: Vec; init(_ g: Vec) { glow = g }; func scatter(_: Ray, _: Hit, using _: inout some RandomNumberGenerator) -> (ray: Ray, tint: Vec)? { nil } }
struct Sphere: Hittable { let center: Vec, radius: Float; unowned let material: any Material
    var bounds: (low: Vec, high: Vec) { (center - Vec(all: radius), center + Vec(all: radius)) }
    func hit(_ r: Ray, in range: ClosedRange<Float>) -> Hit? {
        let oc = r.origin - center, a = r.direction.dot(r.direction), b = oc.dot(r.direction), c = oc.dot(oc) - radius * radius
        let d = b * b - a * c
        guard d > 0 else { return nil }
        for t in [(-b - d.squareRoot()) / a, (-b + d.squareRoot()) / a] where range ~= t { let p = r.at(t); return Hit(t: t, normal: (p - center) * (1 / radius), material: material, point: p) }
        return nil
    } }
indirect enum Tree { case leaf(any Hittable), node(low: Vec, high: Vec, Tree, Tree)
    init?(_ list: [any Hittable], axis: Int = 0) {
        switch list.count {
        case 0: return nil
        case 1: self = .leaf(list[0])
        default:
            let sorted = list.sorted { $0.bounds.low[axis] < $1.bounds.low[axis] }, half = sorted.count / 2
            guard let a = Tree(Array(sorted[..<half]), axis: (axis + 1) % 3), let b = Tree(.init(sorted[half...]), axis: (axis + 1) % 3) else { return nil }
            let (la, ha) = a.bounds, (lb, hb) = b.bounds
            var low = la, high = ha
            for i in 0..<3 { low[i] = min(la[i], lb[i]); high[i] = max(ha[i], hb[i]) }
            self = .node(low: low, high: high, a, b)
        }
    } }
extension Tree: Hittable {
    var bounds: (low: Vec, high: Vec) { switch self { case .leaf(let h): h.bounds; case let .node(low, high, _, _): (low, high) } }
    func hit(_ r: Ray, in range: ClosedRange<Float>) -> Hit? {
        guard case .node(let low, let high, let a, let b) = self else { if case .leaf(let h) = self { return h.hit(r, in: range) } else { return nil } }
        var (from, to) = (range.lowerBound, range.upperBound)
        for i in 0..<3 {
            let k = 1 / r.direction[i]; var t0 = (low[i] - r.origin[i]) * k, t1 = (high[i] - r.origin[i]) * k
            if k < 0 { swap(&t0, &t1) }
            from = Swift.max(from, t0); to = Swift.min(to, t1)
            if to <= from { return nil }
        }
        let first = a.hit(r, in: range)
        return b.hit(r, in: range.lowerBound...(first?.t ?? range.upperBound)) ?? first
    } }
func color<G>(_ r: Ray, _ world: some Hittable, _ depth: Int = 8, _ g: inout G) -> Vec where G: RandomNumberGenerator {
    guard depth > 0 else { return .zero }
    guard let h = world.hit(r, in: 0.001 ... .infinity) else { let t = (r.direction.unit.y + 1) / 2; return (1 - t) * Vec(all: 1) + t * Vec(0.5, 0.7, 1) }
    guard let (next, tint) = h.material.scatter(r, h, using: &g) else { return h.material.glow }
    let c = color(next, world, depth - 1, &g)
    return h.material.glow + Vec(c.x * tint.x, c.y * tint.y, c.z * tint.z)
}

enum Setting: Equatable { case int(Int), string(String), bool(Bool), list([Setting]) }
struct SyntaxError: Error { let line: Int; let what: What; enum What { case missingValue, badList(at: Int), unknown(String) } }
typealias Parsed<T> = Result<T, SyntaxError>
struct Config {
    private var values: [String: Setting] = [:]
    static func parse(_ text: String) -> Parsed<Config> {
        var out = Config()
        for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !line.isEmpty && line.first != "#" {
            let parts = line.split(separator: "=", maxSplits: 1).map { trim($0) }
            guard parts.count == 2 else { return .failure(.init(line: n + 1, what: .missingValue)) }
            switch setting(parts[1], n + 1) { case .success(let v): out.values[parts[0]] = v; case .failure(let e): return .failure(e) }
        }
        return .success(out)
    }
    private static func trim(_ s: Substring) -> String { String(s.drop { $0 == " " }.reversed().drop(while: { $0 == " " }).reversed()) }
    private static func setting(_ s: String, _ line: Int) -> Parsed<Setting> {
        if let n = Int(s) { return .success(.int(n)) }
        if ["true", "false"].contains(s) { return .success(.bool(s == "true")) }
        if s.hasPrefix("[") {
            guard s.last == "]" else { return .failure(SyntaxError(line: line, what: .badList(at: s.count))) }
            return s.dropFirst().dropLast().split(separator: ",").reduce(.success([])) { (all: Parsed<[Setting]>, part) in
                all.flatMap { list in setting(trim(part), line).map { list + [$0] } }
            }.map(Setting.list)
        }
        return s.allSatisfy { $0 != "=" } ? .success(.string(s)) : .failure(.init(line: line, what: .unknown(s)))
    }
    subscript<T>(_ key: Key<T>) -> T { values[key.name].flatMap(key.read) ?? key.fallback }
    struct Key<T> { let name: String, fallback: T, read: (Setting) -> T? }
}
extension Config.Key where T == Int { init(_ name: String, _ fallback: Int) { self.init(name: name, fallback: fallback) { if case .int(let n) = $0 { n } else { nil } } } }
extension Config.Key<Bool> { init(flag name: String) { self.init(name: name, fallback: false) { $0 == .bool(true) } } }
extension Config.Key { static func list<U>(_ name: String, of one: @escaping (Setting) -> U?) -> Self where T == [U] { .init(name: name, fallback: []) { guard case .list(let l) = $0 else { return nil }; return l.compactMap(one) } } }
func render(_ text: String) throws(SyntaxError) -> [UInt8] {
    let config = try Config.parse(text).get()
    let width = config[.init("width", 8)], samples = config[Config.Key("samples", 1)], sizes = config[.list("sizes") { if case .int(let n) = $0 { Float(n) } else { nil } }]
    let glass = Metal(Vec(0.9, 0.9, 0.9), fuzz: 0.1), lamp = Lamp(.up), matte = Matte(.init(all: 0.5))
    let materials: [any Material] = [glass, lamp, matte]
    var world: [any Hittable] = sizes.enumerated().map { i, r in Sphere(center: Vec(Float(i), 0, -2), radius: r / 10, material: materials[i % materials.count]) }
    world.append(Sphere(center: -100 * .up, radius: 99.5, material: matte))
    guard let tree = Tree(world) else { return [] }
    var g = LCG(), out: [UInt8] = []
    out.reserveCapacity(width * width * 3)
    for y in stride(from: width - 1, through: 0, by: -1) {
        for x in 0..<width {
            var sum = Vec.zero
            for _ in 0..<samples {
                let u = (Float(x) + g.unit()) / Float(width), v = (Float(y) + g.unit()) / Float(width)
                sum += color(Ray(origin: .zero, direction: Vec(u * 2 - 1, v * 2 - 1, -1)), tree, 8, &g)
            }
            sum *= 1 / Float(samples)
            if config[.init(flag: "gray")] { sum = Vec(all: sum.dot(Vec(all: 1)) / 3) }
            for i in 0..<3 { out.append(UInt8(clamping: Int(sum[i].squareRoot() * 255))) }
        }
    }
    return out
}
