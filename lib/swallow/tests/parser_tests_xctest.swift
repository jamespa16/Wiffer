// A small XCTest stand-in for swift-syntax's parser tests, which
// tools/swallow/parsertests/generate.py copies from vendor/swift-syntax/Tests
// and registers (Embedded Swift has no reflection to find them with). Only
// what those tests use. The tests run in forked workers, so a trap in the
// parser costs one test, not the run.

/// The base class. As in XCTest, every test method gets a fresh instance.
class XCTestCase {
    required init() {}
}

/// Thrown by XCTSkip/XCTSkipIf; the runner counts the test as skipped.
struct XCTSkip: Error {
    var reason: String
    init(_ reason: String = "") { self.reason = reason }
}

struct SwlPTUnwrapError: Error {}

// MARK: Assertions

func XCTFail(_ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    SwlPT.fail(message.isEmpty ? "failed" : message, file, line)
}

func XCTSkipIf(_ condition: Bool, _ message: String = "") throws {
    if condition { throw XCTSkip(message) }
}

func swlPTAssert(_ ok: Bool, _ what: String, _ message: () -> String, _ file: StaticString, _ line: UInt) {
    if ok { return }
    let m = message()
    XCTFail(m.isEmpty ? what : "\(what): \(m)", file: file, line: line)
}

func XCTAssert(_ v: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
               file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(try v(), message(), file: file, line: line)
}

func XCTAssertTrue(_ v: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
                   file: StaticString = #filePath, line: UInt = #line) {
    do { swlPTAssert(try v(), "expected true", message, file, line) } catch { XCTFail("threw", file: file, line: line) }
}

func XCTAssertFalse(_ v: @autoclosure () throws -> Bool, _ message: @autoclosure () -> String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
    do { swlPTAssert(!(try v()), "expected false", message, file, line) } catch { XCTFail("threw", file: file, line: line) }
}

func XCTAssertNil<T>(_ v: @autoclosure () throws -> T?, _ message: @autoclosure () -> String = "",
                     file: StaticString = #filePath, line: UInt = #line) {
    do { swlPTAssert(try v() == nil, "expected nil", message, file, line) } catch { XCTFail("threw", file: file, line: line) }
}

func XCTAssertNotNil<T>(_ v: @autoclosure () throws -> T?, _ message: @autoclosure () -> String = "",
                        file: StaticString = #filePath, line: UInt = #line) {
    do { swlPTAssert(try v() != nil, "expected a value, got nil", message, file, line) } catch { XCTFail("threw", file: file, line: line) }
}

func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ message: @autoclosure () -> String = "",
                                  file: StaticString = #filePath, line: UInt = #line) {
    swlPTAssert(a == b, "values differ", message, file, line)
}

func XCTAssertEqual(_ a: String, _ b: String, _ message: @autoclosure () -> String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
    swlPTAssert(a == b, "got \"\(a)\", want \"\(b)\"", message, file, line)
}

func XCTAssertEqual(_ a: Int, _ b: Int, _ message: @autoclosure () -> String = "",
                    file: StaticString = #filePath, line: UInt = #line) {
    swlPTAssert(a == b, "got \(a), want \(b)", message, file, line)
}

func XCTAssertGreaterThan(_ a: Int, _ b: Int, _ message: @autoclosure () -> String = "",
                          file: StaticString = #filePath, line: UInt = #line) {
    swlPTAssert(a > b, "\(a) is not greater than \(b)", message, file, line)
}

func XCTAssertLessThanOrEqual(_ a: Int, _ b: Int, _ message: @autoclosure () -> String = "",
                              file: StaticString = #filePath, line: UInt = #line) {
    swlPTAssert(a <= b, "\(a) is not at most \(b)", message, file, line)
}

func XCTAssertThrowsError<T>(_ v: @autoclosure () throws -> T, _ message: @autoclosure () -> String = "",
                             file: StaticString = #filePath, line: UInt = #line) {
    do { _ = try v(); swlPTAssert(false, "did not throw", message, file, line) } catch {}
}

func XCTUnwrap<T>(_ v: @autoclosure () throws -> T?, _ message: @autoclosure () -> String = "",
                  file: StaticString = #filePath, line: UInt = #line) throws -> T {
    if let v = try v() { return v }
    swlPTAssert(false, "unexpected nil", message, file, line)
    throw SwlPTUnwrapError()
}

// MARK: Runner

func swlPTEnv(_ name: String) -> String? {
    guard let p = getenv(name) else { return nil }
    let s = String(cString: p)
    return s.isEmpty ? nil : s
}

/// Runs the generated registry (swlPTRegistry). Environment:
///   WIFFER_PARSERTESTS=<text>     only tests whose Class.method contains it
///   WIFFER_PARSERTESTS_MUTATE=0   without the mutation tests (each token of each
///                                 input removed or inserted in turn, which must
///                                 round-trip and not trap)
///   WIFFER_PARSERTESTS_JOBS=n     worker processes (default 1); 0 runs in this
///                                 process, for a debugger
final class SwlPT {
    nonisolated(unsafe) static var current: SwlPT! = nil

    static let mutate = swlPTEnv("WIFFER_PARSERTESTS_MUTATE") != "0"

    // Shared with the forked workers.
    let next, passed, failed, skipped, mutations: UnsafeMutablePointer<Int>
    /// The test a worker is in (one slot per worker), for reporting a trap.
    var running: [UnsafeMutablePointer<Int>] = []

    let filter = swlPTEnv("WIFFER_PARSERTESTS")
    var className = ""
    var testName = ""
    var failures = 0
    /// Keep failure messages in `captured` instead of printing them.
    var capturing = false
    var captured = ""
    /// Counts registered tests as the registry goes by; `claimed` is the one
    /// this worker runs next.
    var index = 0
    var claimed = 0
    var slot = -1
    /// Set in the parent to look up a test's name by index.
    var naming = -1
    var named = ""

    init() {
        next = host_shared_counter(); passed = host_shared_counter()
        failed = host_shared_counter(); skipped = host_shared_counter()
        mutations = host_shared_counter()
    }

    static func fail(_ message: String, _ file: StaticString, _ line: UInt) {
        guard let r = current else { return }
        r.failures += 1
        if r.capturing { r.captured += message + "\n"; return }
        print("FAIL swallow: \(r.className).\(r.testName) \(file):\(line): \(message)")
    }

    /// True if this worker should run the test that is being registered.
    private func claim(_ name: String) -> Bool {
        defer { index += 1 }
        if naming >= 0 {
            if index == naming { named = "\(className).\(name)" }
            return false
        }
        if index != claimed { return false }
        claimed = host_counter_next(next)
        testName = name
        if let f = filter, !swlPTContains("\(className).\(name)", f) { return false }
        running[slot].pointee = index
        return true
    }

    func test(_ name: String, _ body: () throws -> Void) {
        guard claim(name) else { return }
        failures = 0
        var skipReason: String? = nil
        do { try body() } catch let s as XCTSkip { skipReason = s.reason } catch {
            SwlPT.fail("threw an error", "", 0)
        }
        if failures > 0 { _ = host_counter_next(failed) }
        else if let skipReason { countSkip(skipReason) }
        else { _ = host_counter_next(passed) }
        if failures > 0 { fflush(nil) }
    }

    /// A test on the checked-in skip list (tools/swallow/parsertests/skip.txt).
    func skip(_ name: String, _ reason: String) {
        if claim(name) { countSkip(reason) }
    }

    private func countSkip(_ reason: String) {
        _ = host_counter_next(skipped)
        print("SKIP swallow: \(className).\(testName): \(reason)")
    }

    private func work(_ slot: Int) -> Never {
        host_guard_start() // the parent's watchdog thread isn't in the child
        self.slot = slot; index = 0
        claimed = host_counter_next(next)
        swlPTRegistry(self)
        running[slot].pointee = -1
        fflush(nil)
        host_exit_now(0)
        fatalError()
    }

    func run(_ t: Tests) {
        SwlPT.current = self
        let start = host_wall_millis()
        swlPTTestAssertions(self, t)
        var jobs = 1
        if let s = swlPTEnv("WIFFER_PARSERTESTS_JOBS"), let n = Int(s), n > 0 { jobs = min(n, 64) }
        var workers: [Int32: Int] = [:]
        func spawn(_ slot: Int) {
            let pid = host_fork()
            if pid == 0 { work(slot) }
            if pid < 0 { t.check(false, "fork"); return }
            workers[pid] = slot
        }
        if swlPTEnv("WIFFER_PARSERTESTS_JOBS") == "0" {
            running.append(host_shared_counter())
            slot = 0
            claimed = host_counter_next(next)
            swlPTRegistry(self)
            jobs = 0
        }
        for i in 0..<jobs {
            running.append(host_shared_counter())
            running[i].pointee = -1
        }
        for i in 0..<jobs { spawn(i) }
        while !workers.isEmpty {
            var code: Int32 = 0
            let pid = host_wait_any(&code)
            if pid < 0 { break }
            guard let slot = workers.removeValue(forKey: pid) else { continue }
            if code == 0 { continue }
            // A trap (or the watchdog). Blame the test it was in, carry on.
            naming = running[slot].pointee; index = 0; named = "before the first test"
            swlPTRegistry(self)
            _ = host_counter_next(failed)
            print("FAIL swallow: \(named): the test process died (status \(code))")
            let crashedAtStart = naming < 0
            naming = -1
            running[slot].pointee = -1
            if !crashedAtStart { spawn(slot) }
        }
        t.passed += passed.pointee
        t.failed += failed.pointee
        let total = passed.pointee + failed.pointee + skipped.pointee
        if filter == nil {
            t.check(total == swlPTTestCount, "every registered test ran", "\(total) of \(swlPTTestCount)")
        }
        print("swallow parser tests: \(total) tests, \(passed.pointee) passed, \(failed.pointee) failed, "
            + "\(skipped.pointee) skipped; \(mutations.pointee) mutated inputs (\(host_wall_millis() - start) ms)")
    }
}

func swlPTContains(_ s: String, _ t: String) -> Bool { swlPTFind(Array(s.utf8), Array(t.utf8), 0) != nil }

func swlPTFind(_ s: [UInt8], _ t: [UInt8], _ from: Int) -> Int? {
    var i = from
    while i + t.count <= s.count {
        if s[i..<(i + t.count)].elementsEqual(t) { return i }
        i += 1
    }
    return nil
}
