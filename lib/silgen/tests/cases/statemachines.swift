// An enum of states in a class, typed throws, Result.
final class Task2 { enum State { case idle, running(progress: Int), done(Result<String, Err>) }; enum Err: Error { case fail(code: Int) }; private(set) var state: State = .idle { didSet { log.append("\(oldName)") } }; var log: [String] = []; var oldName = ""; static var all: [Task2] = []
 var isDone: Bool { if case .done = state { true } else { false } }
 func step() { switch state { case .idle: state = .running(progress: 0); case .running(progress: let p) where p >= 100: state = .done(.success("ok")); case .running(var p): p += 50; state = .running(progress: p); case .done(.failure(.fail(code: 3...))): break; case .done: return }; Self.all.append(self) }
 func value() throws(Err) -> String { guard case .done(let r) = state else { throw .fail(code: 1) }; return try r.get() } }
func a() -> String { let t = Task2(); while !t.isDone { t.step() }; return (try? t.value()) ?? t.log.joined() }
func b(_ r: Result<Int, Task2.Err>) -> Int { switch r { case .success(let v): v; case .failure(let e): switch e { case .fail(let c): c } } }
func c(_ r: Result<Int, Task2.Err>) -> Result<String, Task2.Err> { r.map { "\($0)" }.flatMap { $0.isEmpty ? .failure(.fail(code: 0)) : .success($0) } }
