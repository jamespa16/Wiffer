// test262 execution runner (ROADMAP Phase 9D).
//
// Runs the test/built-ins, test/annexB/built-ins, test/language and
// test/annexB/language tests of the pinned test262 commit (fetched by
// lib/js/tools/fetch_test262.sh into build/test262; without it the run is
// skipped, not failed). Each test runs in a fresh realm: harness assert.js
// and sta.js, the test's `includes`, then the test itself, once sloppy and
// once strict unless a flag says otherwise (strict = the whole concatenation
// behind a "use strict" directive, as the official runner does). A
// `$262` host object gives evalScript, gc, global, detachArrayBuffer and
// clearKeptObjects, createRealm (T8) and agent (T9, jstest262_agent.swift:
// worker threads for the Atomics tests). A per-test budget
// (interruptHandler: CPU time, and wall time for agents) makes a hang a
// failure.
//
// Results, per directory (test/<a>/<b>, annexB one level deeper):
//   build/hosttest/test262-results.txt    pass fail skip milliseconds per directory,
//                                         then skip reasons
//   build/hosttest/test262-failures.txt   path: [mode] message
//   build/hosttest/test262-features.txt   pass fail skip milliseconds per feature tag
// The run fails on any gated failure or skip, and if a gated directory's pass
// count differs from its total in lib/js/tests/test262-floor.txt (T13: strict
// floors, below); intl402 directories fail only below their floor.
//
// Modes (environment):
//   (default, --hosttest)  a fixed deterministic sample: every 16th test of
//                          each directory (sorted by path). Floors: the
//                          "sample" column.
//   WIFFER_TEST262=full    every test (./run.sh --test262). Floors: "full".
//   WIFFER_TEST262_FILTER=substr   only paths containing substr (no floor
//                          check; for working on one directory).
//   WIFFER_TEST262_STRIDE=n        sample stride (default 16).
//   WIFFER_TEST262_GC=1            every test under gcEveryAllocation (with
//                          a FILTER, to chase a GC stress difference).
//   WIFFER_TEST262_JOBS=n          worker processes (default: one per CPU;
//                          1 = in-process). See "Parallel run" below.
//   WIFFER_TEST262_STAGING=only    test/staging alone, report only
//                          (./run.sh --test262-staging; T13): results in
//                          build/hosttest/test262-staging-*.txt.
//
// Floors: gated rows hold totals (T13), changed only by a pin bump
// (JS_ROADMAP T13, "Bumping the pin"). intl402 rows are raised as Intl lands:
// run `./run.sh --test262` and `./run.sh --hosttest js`, and copy each
// directory's pass count from build/hosttest/test262-results.txt into the
// matching column. Never lower a floor without saying why in the commit.
//
// Async tests (flags: async) need the microtask queue: `jsTest262DrainJobs`
// (jstest262_core.swift) runs the realm's pending jobs.

// T13: the per-test runner (JSTest262Runner, the `$262` host object,
// metadata, module resolution) is in jstest262_core.swift, shared with the
// in-OS `/bin/js test262` run. This is its host: files and clocks from
// host.h, and `$262.agent` threads (jstest262_agent.swift).

/// The hosttest JSTest262Host: repository paths, CPU-time budget.
let jsTest262HostServices = JSTest262Host(
    readFile: { (path: String) -> [UInt8]? in hostReadFile(path) },
    cpuMillis: { hostMillis() },
    wallMillis: { host_wall_millis() },
    monotonicMs: { host_monotonic_ms() },
    sleepMs: { (ms: Double) in host_sleep_ms(ms) },
    epochMs: {
        var tv = timeval()
        _ = gettimeofday(&tv, nil)
        return Double(tv.tv_sec) * 1000 + Double(tv.tv_usec / 1000)
    },
    testRoot: "build/test262/test/",
    harnessDir: "build/test262/harness/",
    intlData: { hostReadFile("rootfs/share/intl.dat") })   // T12: CLDR + tzdata

/// The current variant's agents ($262.agent.start), if any.
final class JSTest262AgentSlot {
    var hub: JSTest262AgentHub? = nil
}

/// A runner with the host's `$262.agent` (T9: start, broadcast, getReport).
func jsTest262HostRunner() -> JSTest262Runner {
    let runner = JSTest262Runner(host: jsTest262HostServices)
    let slot = JSTest262AgentSlot()
    runner.endVariant = {
        slot.hub?.stopAll()
        slot.hub = nil
    }
    runner.installAgent = { (runner: JSTest262Runner, realm: JSRealm, agent: JSValue) in
        let b = runner.budget
        realm.defineMethod(agent, "start", length: 1) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            let src = realm.heap.swiftString(try realm.toStringValue(args[0]))
            if slot.hub == nil { slot.hub = JSTest262AgentHub(wallDeadline: b.wallDeadline) }
            if !slot.hub!.start(src) { throw realm.throwError(.error, "$262.agent.start: cannot start a thread") }
            return .undefined
        }
        realm.defineMethod(agent, "broadcast", length: 2) { [unowned(unsafe) runner] (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            guard let block = realm.sharedArrayBufferBlock(args[0]) else {
                throw realm.throwTypeError("$262.agent.broadcast needs a SharedArrayBuffer")
            }
            let num: Double? = args[1].isUndefined ? nil : try realm.toNumber(args[1])
            guard let hub = slot.hub else { return .undefined }
            if !hub.broadcast(block, num, giveUp: { runner.overBudget() }) {
                realm.heap.requestTermination(.interrupted)
                throw JSThrow()
            }
            return .undefined
        }
        realm.defineMethod(agent, "getReport", length: 0) { (realm: JSRealm, args: JSArgs) throws(JSThrow) -> JSValue in
            guard let r = slot.hub?.takeReport() else { return .null }
            return realm.heap.newString(r)
        }
    }
    return runner
}

func jsTest262DirKey(_ path: String) -> String {
    // build/test262/test/<a>/<b>[/<c>/...]; annexB gets one more level.
    let c = path.split(separator: "/")
    if c.count < 5 { return "?" }
    if c[3] == "harness" { return "harness" }
    var key = String(c[3]) + "/" + String(c[4])
    if (c[3] == "annexB" || c[3] == "staging") && c.count > 6 { key += "/" + String(c[5]) }
    return key
}

func jsTest262Env(_ name: String) -> String? {
    guard let p = getenv(name) else { return nil }
    return String(cString: p)
}

/// Roadmap ownership of every currently skipped feature/host hook.
func jsTest262SkipPhase(_ reason: String) -> String {
    let feature = reason.hasPrefix("feature ") ? String(reason.dropFirst(8)) : reason
    switch feature {
    case "iterator-helpers", "legacy-regexp", "uint8array-base64", "upsert", "joint-iteration", "iterator-sequencing", "Math.sumPrecise", "immutable-arraybuffer", "RegExp.escape", "Error.isError", "regexp-modifiers", "regexp-duplicate-named-groups", "json-parse-with-source", "nonextensible-applies-to-private": return "T5"
    case "Array.fromAsync", "explicit-resource-management", "await-dictionary", "Symbol.dispose", "Symbol.asyncDispose", "async": return "T6"
    case "import-attributes", "import-assertions", "json-modules", "source-phase-imports", "source-phase-imports-module-source", "import-defer", "import-text", "import-bytes", "$262.AbstractModuleSource", "AbstractModuleSource": return "T7"
    case "cross-realm", "ShadowRealm", "$262.createRealm": return "T8"
    case "Atomics", "SharedArrayBuffer", "Atomics.waitAsync", "Atomics.pause", "$262.agent": return "T9"
    case "tail-call-optimization": return "T10"
    case "Temporal": return "T11"
    case "IsHTMLDDA", "$262.IsHTMLDDA", "decorators", "Intl", "Intl.Locale", "Intl-enumeration", "intl-normative-optional", "canonical-tz": return "T12"
    default: return "unassigned"
    }
}

/// `dir full sample skip-ceiling` lines. Legacy three-column rows remain readable.
/// The full ceiling also bounds any sample, without assuming a uniform skip distribution.
func jsTest262ReadFloors() -> [String: (full: Int, sample: Int, skipCeiling: Int?)] {
    var out: [String: (full: Int, sample: Int, skipCeiling: Int?)] = [:]
    guard let bytes = hostReadFile("lib/js/tests/test262-floor.txt") else { return out }
    for line in String(decoding: bytes, as: UTF8.self).split(separator: "\n") {
        if line.hasPrefix("#") { continue }
        let f = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if f.count >= 3, let a = Int(f[1]), let b = Int(f[2]) {
            out[String(f[0])] = (a, b, f.count >= 4 ? Int(f[3]) : nil)
        }
    }
    return out
}

func jsTest262RunTests(_ t: Tests) {
    t.section("test262 run")
    jsTest262RunnerSelfTests(t)
    t.section("test262 run")
    guard t.readFileIfPresent("build/test262/LICENSE") != nil, t.readFileIfPresent("build/test262/harness/assert.js") != nil else {
        print("note js: build/test262 absent, test262 execution run skipped (lib/js/tools/fetch_test262.sh)")
        return
    }
    let full = jsTest262Env("WIFFER_TEST262") == "full"
    let filter = jsTest262Env("WIFFER_TEST262_FILTER")
    let stride = max(1, Int(jsTest262Env("WIFFER_TEST262_STRIDE") ?? "16") ?? 16)
    var roots = "build/test262/test/built-ins build/test262/test/annexB build/test262/test/language build/test262/test/intl402 build/test262/test/harness"
    if jsTest262Env("WIFFER_TEST262_STAGING") == "1" { roots += " build/test262/test/staging" }
    // T13: WIFFER_TEST262_STAGING=only (./run.sh --test262-staging) runs
    // test/staging alone and only reports: its own result files, no floors,
    // no GC stress, never a failed check.
    let stagingOnly = jsTest262Env("WIFFER_TEST262_STAGING") == "only"
    if stagingOnly { roots = "build/test262/test/staging" }
    let outPrefix = stagingOnly ? "build/hosttest/test262-staging" : "build/hosttest/test262"
    let files = jsTestShellLines("find " + roots + " -name '*.js' | LC_ALL=C sort")
    let jobs = jsTest262Jobs()
    var dirs: [String: JSTest262Dir] = [:]
    var skipReasons: [String: Int] = [:]
    var features: [String: JSTest262Dir] = [:]
    var phaseSkips: [String: Int] = [:]
    var trackedFailureReasons: [String: Int] = [:]
    var failures: [UInt8] = []
    var seen: [String: Int] = [:]
    var sampled: [String] = []   // passing tests, for the GC stress rerun
    let start = host_wall_millis()
    var selected: [(path: String, idx: Int)] = []
    for path in files {
        if jsTestHas(path, "_FIXTURE") { continue }
        if let f = filter, !jsTestHas(path, f) { continue }
        let key = jsTest262DirKey(path)
        let idx = seen[key] ?? 0
        seen[key] = idx + 1
        if !full && idx % stride != 0 { continue }
        selected.append((path, idx))
    }
    let outcomes = jsTest262RunAll(selected.map { $0.path }, gcStress: false, jobs: jobs, t)
    // Merged in path order, so the reports don't depend on scheduling.
    for (i, item) in selected.enumerated() {
        let path = item.path, idx = item.idx
        let key = jsTest262DirKey(path)
        let o = outcomes[i]
        if !o.readable {
            var d = dirs[key] ?? JSTest262Dir()
            d.fail += 1
            dirs[key] = d
            failures += Array("\(path): \(o.message)\n".utf8)
            continue
        }
        let r = JSTest262Result(status: o.status, message: o.message)
        let testMilliseconds = o.milliseconds
        let scope = path.hasPrefix("build/test262/test/intl402/") ? "intl402" : (path.hasPrefix("build/test262/test/staging/") ? "staging" : "gate")
        for tag in o.features {
            let featureKey = scope + " " + tag
            var f = features[featureKey] ?? JSTest262Dir()
            switch r.status {
            case .pass: f.pass += 1
            case .fail: f.fail += 1
            case .skip: f.skip += 1
            }
            f.milliseconds += testMilliseconds
            features[featureKey] = f
        }
        var d = dirs[key] ?? JSTest262Dir()
        switch r.status {
        case .pass:
            d.pass += 1
            // T2 keeps explicit environment/reference/iterator cases in
            // the stress pass in addition to the directory-wide sample.
            let t2Stress = ["cptn-catch-empty-continue.js", "cptn-normal.js",
                            "scope-catch-block-lex-open.js", "scope-head-lex-close.js",
                            "left-hand-side-property-reference-topropertykey-once-add.js",
                            "keyed-destructuring-property-reference-target-evaluation-order-with-bindings.js"]
            let t3Stress = ["multiple-definitions-computed-symbol-names.js",
                            "regular-definitions-computed-names.js",
                            "private-static-method-visible-to-direct-eval.js",
                            "arrow-body-derived-cls-direct-eval-contains-superproperty-2.js",
                            "method-class-expression.js", "class-expression.js"]
            // T4: built-in tail cases (Error stack slot, proxy-aware JSON and
            // Array paths, async-from-sync close, super base order).
            let t4Stress = ["Error/prototype/stack/setter-delete-round-trip.js",
                            "Error/prototype/stack/getter-error-instance.js",
                            "AsyncFromSyncIteratorPrototype/next/for-await-next-rejected-promise-close.js",
                            "AsyncFromSyncIteratorPrototype/throw/throw-result-poisoned-wrapper.js",
                            "JSON/parse/reviver-object-get-prop-from-prototype.js",
                            "JSON/stringify/value-object-proxy.js",
                            "Array/length/define-own-prop-length-coercion-order.js",
                            "Array/prototype/splice/create-species-length-exceeding-integer-limit.js",
                            "Promise/try/avoids-wrap.js",
                            "TypedArray/prototype/slice/speciesctor-return-same-buffer-with-offset.js",
                            "ThrowTypeError/unique-per-realm-non-simple.js",
                            "Math/f16round/value-conversion.js",
                            "super/prop-expr-getsuperbase-before-topropertykey-putvalue-compound-assign.js"]
            // T5: iterator helpers, zip/concat, RegExp additions, small built-ins.
            let t5Stress = ["Iterator/prototype/flatMap/iterator-return-method-throws.js",
                            "Iterator/prototype/map/exhaustion-does-not-call-return.js",
                            "Iterator/zip/basic-shortest.js", "Iterator/zipKeyed/basic-strict.js",
                            "Iterator/concat/many-arguments.js",
                            "RegExp/regexp-modifiers/add-ignoreCase.js",
                            "RegExp/named-groups/duplicate-names-match-indices.js",
                            "RegExp/property-escapes/generated/strings/RGI_Emoji.js",
                            "annexB/built-ins/RegExp/legacy-accessors/index/this-subclass-constructor.js",
                            "JSON/parse/reviver-context-source-object-literal.js",
                            "Math/sumPrecise/sum.js", "Uint8Array/fromBase64/results.js",
                            "Map/prototype/getOrInsertComputed/overwrites-mutation-from-callbackfn.js",
                            "ArrayBuffer/prototype/sliceToImmutable/this-grows.js"]
            // T6: using / await using, the disposable stacks, fromAsync, allKeyed.
            let t6Stress = ["statements/using/throws-suppressederror-if-multiple-errors-during-disposal.js",
                            "statements/await-using/initializer-Symbol.asyncDispose-called-at-end-of-each-iteration-of-forofstatement.js",
                            "statements/await-using/puts-initializer-on-top-of-disposableresourcestack-subsequent-usings.js",
                            "DisposableStack/prototype/move/returns-new-disposablestack-that-contains-moved-resources.js",
                            "AsyncDisposableStack/prototype/disposeAsync/rejects-with-suppressederror-if-multiple-errors-during-disposal.js",
                            "AsyncIteratorPrototype/Symbol.asyncDispose/return-val.js",
                            "Array/fromAsync/mapfn-async-throws-close-sync-iterator.js",
                            "Array/fromAsync/asyncitems-arraylike-promise.js",
                            "Promise/allKeyed/key-order-preserved.js", "Promise/allSettledKeyed/resolved-all-mixed.js"]
            // T7: import attributes and JSON/text/bytes modules, import defer,
            // source-phase imports, namespace internals, rejection order.
            let t7Stress = ["import/import-defer/evaluation-triggers/trigger-exported-string-get.js",
                            "import/import-defer/deferred-namespace-object/exotic-object-behavior.js",
                            "import/import-defer/evaluation-top-level-await/flattening-order/main.js",
                            "dynamic-import/import-defer/sync-dependency-of-deferred-async-module/main.js",
                            "import/import-defer/errors/get-other-while-dep-evaluating-async/main.js",
                            "import/import-attributes/json-idempotency.js", "import/import-attributes/text-self.js",
                            "import/import-bytes/bytes-from-png.js",
                            "dynamic-import/import-attributes/2nd-param-with-enumeration.js",
                            "module-code/namespace/internals/define-own-property.js",
                            "dynamic-import/namespace/await-ns-prop-descs.js",
                            "module-code/ambiguous-export-bindings/namespace-unambiguous-if-import-source-and-export.js",
                            "module-code/top-level-await/rejection-order.js",
                            "module-code/source-phase-import/import-source.js",
                            "AbstractModuleSource/prototype/Symbol.toStringTag.js"]
            // T8: realms (createRealm, cross-realm prototypes and errors, ShadowRealm).
            let t8Stress = ["Function/internals/Call/class-ctor-realm.js",
                            "Array/prototype/map/create-proto-from-ctor-realm-array.js",
                            "GeneratorFunction/proto-from-ctor-realm-prototype.js",
                            "Proxy/get-fn-realm-recursive.js",
                            "Symbol/for/cross-realm.js",
                            "ShadowRealm/prototype/evaluate/wrapped-function-multiple-different-realms-nested.js",
                            "ShadowRealm/prototype/evaluate/throws-error-from-ctor-realm.js",
                            "ShadowRealm/prototype/importValue/import-value.js",
                            "ShadowRealm/WrappedFunction/length-throws-typeerror.js"]
            // T11: Temporal option bags (Proxy-observed order), relative
            // rounding, parsing, zoned arithmetic, toTemporalInstant.
            let t11Stress = ["Temporal/Duration/prototype/round/order-of-operations.js",
                             "Temporal/Duration/prototype/round/relativeto-balances-up-differently-depending-on-relative-date.js",
                             "Temporal/Duration/prototype/total/order-of-operations.js",
                             "Temporal/ZonedDateTime/from/order-of-operations.js",
                             "Temporal/ZonedDateTime/prototype/since/argument-string-multiple-time-zone.js",
                             "Temporal/PlainDateTime/prototype/until/round-cross-unit-boundary.js",
                             "Temporal/PlainDate/prototype/until/exact-multiple-of-larger-unit.js",
                             "Temporal/Instant/prototype/toString/order-of-operations.js",
                             "Temporal/PlainYearMonth/from/order-of-operations.js",
                             "Date/prototype/toTemporalInstant/this-value-valid-date.js"]
            // T9: SharedArrayBuffer, atomics, waitAsync, and agent tests
            // (threads: the worker agents run without GC stress).
            let t9Stress = ["Atomics/add/good-views.js", "Atomics/compareExchange/bigint/good-views.js",
                            "Atomics/notify/notify-in-order.js", "Atomics/notify/retrieve-length-before-index-coercion-non-shared-resize-to-zero.js",
                            "Atomics/wait/no-spurious-wakeup-on-store.js", "Atomics/wait/waiterlist-order-of-operations-is-fifo.js",
                            "Atomics/waitAsync/returns-result-object-value-is-promise-resolves-to-ok.js",
                            "Atomics/waitAsync/returns-result-object-value-is-promise-resolves-to-timed-out.js",
                            "Atomics/waitAsync/bigint/no-spurious-wakeup-on-xor.js",
                            "SharedArrayBuffer/prototype/grow/grow-larger-size.js",
                            "SharedArrayBuffer/prototype/slice/species-returns-larger-arraybuffer.js",
                            "TypedArrayConstructors/ctors/buffer-arg/use-default-proto-if-custom-proto-is-not-object-sab.js",
                            "SharedArrayBuffer/proto-from-ctor-realm.js"]
            // T10: tail calls (frame replacement under a GC per allocation).
            let t10Stress = ["expressions/call/tco-member-args.js",
                             "expressions/call/tco-non-eval-function-dynamic.js",
                             "expressions/tagged-template/tco-call.js",
                             "statements/try/tco-catch.js",
                             "statements/try/tco-finally.js",
                             "statements/for/tco-let-body.js",
                             "Proxy/revocable/tco-fn-realm.js"]
            // T12: [[IsHTMLDDA]] (typeof, ??, GetMethod, IteratorClose),
            // decorators and auto-accessors.
            let t12Stress = ["annexB/language/expressions/typeof/emulates-undefined.js",
                             "annexB/language/expressions/coalesce/emulates-undefined.js",
                             "annexB/built-ins/String/prototype/replace/custom-replacer-emulates-undefined.js",
                             "annexB/language/statements/for-of/iterator-close-return-emulates-undefined-throws-when-called.js",
                             "statements/class/decorator/syntax/valid/class-element-decorator-call-expr-identifier-reference.js",
                             "statements/class/decorator/syntax/class-valid/decorator-member-expr-private-identifier.js",
                             "expressions/class/decorator/syntax/valid/decorator-call-expr-identifier-reference.js",
                             "statements/class/elements/field-definition-accessor-no-line-terminator.js",
                             // T12 Intl part 1: tags, Intl.Locale, IANA zones.
                             "intl402/Intl/getCanonicalLocales/complex-region-subtag-replacement.js",
                             "intl402/Intl/getCanonicalLocales/transformed-ext-canonical.js",
                             "intl402/Locale/constructor-options-canonicalized.js",
                             "intl402/Locale/likely-subtags.js",
                             "intl402/Locale/prototype/getWeekInfo/region-priority.js",
                             "intl402/DateTimeFormat/timezone-case-insensitive.js",
                             "intl402/Temporal/ZonedDateTime/links.js",
                             "intl402/Temporal/ZonedDateTime/prototype/getTimeZoneTransition/specific-tzdb-values.js",
                             // T12 Intl part 2a: DateTimeFormat, Temporal formatting, gregory.
                             "intl402/DateTimeFormat/prototype/formatRangeToParts/en-US.js",
                             "intl402/DateTimeFormat/prototype/formatToParts/dayPeriod-long-en.js",
                             "intl402/DateTimeFormat/prototype/format/temporal-objects-no-time-clip.js",
                             "intl402/DateTimeFormat/prototype/resolvedOptions/hourCycle-default.js",
                             "intl402/DateTimeFormat/intl-legacy-constructed-symbol-on-unwrap.js",
                             "intl402/Temporal/ZonedDateTime/prototype/toLocaleString/options-timeZoneName-affects-instance-time-zone.js",
                             "intl402/Temporal/PlainYearMonth/prototype/with/mutually-exclusive-fields-gregory.js",
                             "intl402/Temporal/PlainDate/prototype/until/basic-gregory.js",
                             // T12 Intl part 2b: formatters, Segmenter, Collator.
                             "intl402/NumberFormat/prototype/format/format-rounding-increment-25.js",
                             "intl402/NumberFormat/prototype/formatRangeToParts/en-US.js",
                             "intl402/NumberFormat/prototype/formatToParts/notation-compact-ja-JP.js",
                             "intl402/PluralRules/prototype/selectRange/default-en-us.js",
                             "intl402/DurationFormat/prototype/format/style-digital-en.js",
                             "intl402/DurationFormat/prototype/formatToParts/formatToParts-style-long-en.js",
                             "intl402/Segmenter/prototype/segment/containing/breakable-input.js",
                             "intl402/DisplayNames/prototype/of/type-language-valid.js",
                             "intl402/Collator/usage-de.js",
                             "intl402/ListFormat/prototype/formatToParts/es-es-long.js"]
            if idx % (stride * 8) == 0 || (t2Stress + t3Stress + t4Stress + t5Stress + t6Stress + t7Stress + t8Stress + t9Stress + t10Stress + t11Stress + t12Stress).contains(where: { path.hasSuffix($0) }) { sampled.append(path) }
        case .fail:
            d.fail += 1
            failures += Array("\(path): \(r.message)\n".utf8)
            if scope == "intl402" {
                let why = o.skipReason.isEmpty ? "conformance (see test262-failures.txt)" : o.skipReason
                trackedFailureReasons[why, default: 0] += 1
            }
        case .skip:
            d.skip += 1
            skipReasons[scope + " " + r.message, default: 0] += 1
            if scope == "gate" { phaseSkips[jsTest262SkipPhase(r.message), default: 0] += 1 }
        }
        d.milliseconds += testMilliseconds
        dirs[key] = d
    }
    let elapsed = host_wall_millis() - start

    // Report.
    let mode = (full ? "full" : "sample 1/\(stride)") + ", \(jobs) jobs"
    var text = "# test262 execution: \(mode), \(elapsed) ms\n# dir pass fail skip milliseconds\n"
    var tp = 0, tf = 0, ts = 0
    var tracked = JSTest262Dir(), staging = JSTest262Dir()
    for (k, d) in dirs.sorted(by: { $0.key < $1.key }) {
        text += "\(k) \(d.pass) \(d.fail) \(d.skip) \(d.milliseconds)\n"
        if k == "intl402" || k.hasPrefix("intl402/") {
            tracked.pass += d.pass; tracked.fail += d.fail; tracked.skip += d.skip
        } else if k == "staging" || k.hasPrefix("staging/") {
            staging.pass += d.pass; staging.fail += d.fail; staging.skip += d.skip
        } else {
            tp += d.pass; tf += d.fail; ts += d.skip
        }
    }
    text += "TOTAL \(tp) \(tf) \(ts)\n"
    text += "TRACKED \(tracked.pass) \(tracked.fail) \(tracked.skip)\n"
    text += "STAGING \(staging.pass) \(staging.fail) \(staging.skip)\n# skip reasons\n"
    for (k, n) in skipReasons.sorted(by: { $0.value > $1.value }) { text += "# \(n) \(k)\n" }
    text += "# gated skips by roadmap phase\n"
    for (phase, n) in phaseSkips.sorted(by: { $0.key < $1.key }) { text += "# \(phase) \(n)\n" }
    text += "# intl402 failure reasons (unsupported features are failures, not skips)\n"
    for (reason, n) in trackedFailureReasons.sorted(by: { $0.key < $1.key }) { text += "# \(n) \(reason)\n" }
    _ = hostWriteFile(outPrefix + "-results.txt", Array(text.utf8))
    _ = hostWriteFile(outPrefix + "-failures.txt", failures)
    var featureText = "# test262 features: \(mode); tests may have multiple tags\n# scope feature pass fail skip milliseconds\n"
    for (tag, f) in features.sorted(by: { $0.key < $1.key }) {
        featureText += "\(tag) \(f.pass) \(f.fail) \(f.skip) \(f.milliseconds)\n"
    }
    _ = hostWriteFile(outPrefix + "-features.txt", Array(featureText.utf8))
    if stagingOnly {
        print("test262 staging (report only): \(staging.pass) passed, \(staging.fail) failed, \(staging.skip) skipped, \(elapsed) ms (\(outPrefix)-results.txt)")
        return
    }
    print("test262 intl402: \(tracked.pass) passed, \(tracked.fail) failed, \(tracked.skip) skipped")
    print("test262 run (\(mode)): \(tp) passed, \(tf) failed, \(ts) skipped, \(elapsed) ms (build/hosttest/test262-results.txt)")

    // T13 strict floors {
    // The gate is strict: every gated directory (all but intl402/ and
    // staging/) must pass every test it runs, with no failure and no skip,
    // in any run. In the full run and the default 1/16 sample its pass
    // count must also equal its total in test262-floor.txt, so a test that
    // appears or disappears (a pin bump) fails the run until the file is
    // updated. intl402 keeps ordinary floors and skip ceilings.
    if filter == nil {
        let floors = jsTest262ReadFloors()
        let exact = full || stride == 16
        let isGated = { (k: String) -> Bool in !k.hasPrefix("intl402") && !k.hasPrefix("staging") }
        t.check(tf == 0 && ts == 0, "test262 gate: 0 failed, 0 skipped", "\(tf) failed, \(ts) skipped")
        for (k, d) in dirs.sorted(by: { $0.key < $1.key }) where isGated(k) {
            if d.fail != 0 || d.skip != 0 { t.check(false, "test262 \(k): \(d.fail) failed, \(d.skip) skipped (the gate allows none)") }
            if exact && floors[k] == nil { t.check(false, "test262 \(k): \(d.pass) tests, not in test262-floor.txt") }
        }
        for (k, fl) in floors.sorted(by: { $0.key < $1.key }) {
            let got = k == "TOTAL" ? tp : (dirs[k]?.pass ?? 0)
            if isGated(k) {
                let total = full ? fl.full : fl.sample
                if exact { t.check(got == total, "test262 \(k): pass \(got) == total \(total)") }
                continue
            }
            let floor = full ? fl.full : fl.sample
            if floor > 0 { t.check(got >= floor, "test262 \(k): pass \(got) >= floor \(floor)") }
            if let ceiling = fl.skipCeiling {
                let skipped = dirs[k]?.skip ?? 0
                t.check(skipped <= ceiling, "test262 \(k): skip \(skipped) <= ceiling \(ceiling)")
            }
        }
    }
    // } T13 strict floors

    // GC stress over a small sample: a passing test must keep passing.
    if filter == nil && !sampled.isEmpty {
        // The URI code-point sweeps take about a minute each with a GC per
        // allocation; they still run in the normal pass above.
        let stress = sampled.filter { path in
            let parts = path.split(separator: "/")
            return !(parts.contains("decodeURI") || parts.contains("decodeURIComponent") || parts.contains("encodeURI") || parts.contains("encodeURIComponent"))
        }
        var diff = 0
        let s0 = host_wall_millis()
        let stressOutcomes = jsTest262RunAll(stress, gcStress: true, jobs: jobs, t)
        for (i, path) in stress.enumerated() {
            let o = stressOutcomes[i]
            if !o.readable { continue }
            if o.milliseconds > 2000 { print("test262 gc stress: slow \(path) \(o.milliseconds) ms") }
            if o.status != .pass {
                diff += 1
                print("FAIL test262 gcEveryAllocation \(path): \(o.message)")
            }
        }
        print("test262 gc stress: \(sampled.count) tests, \(diff) differ, \(host_wall_millis() - s0) ms")
        t.check(diff == 0, "test262 sample unchanged under gcEveryAllocation", "\(diff) differ")
    }
}

// MARK: Parallel run
//
// Tests are independent (each variant gets a fresh realm), so the run forks
// WIFFER_TEST262_JOBS worker processes (default: one per CPU; 1 runs
// in-process, for a debugger). Each has its own JSTest262Runner and takes the
// next test index from a counter shared across fork, writing one line per test
// to build/hosttest/test262-worker-<n>.txt; the parent merges them in path
// order. Processes, not threads: the engine and the Embedded runtime assume
// one thread, and the per-test budget (hostMillis) is per-process CPU time.
// A worker that dies (crash, runaway guard) costs only the test it was on:
// that test fails the run by name, and a new worker picks up the rest.

/// One test's result as a worker reports it.
struct JSTest262Outcome {
    var readable = true
    var status = JSTest262Status.fail
    var milliseconds = 0
    /// For a failing intl402 test: the skip reason it would have had.
    var skipReason = ""
    var features: [String] = []
    var message = ""
}

func jsTest262Jobs() -> Int {
    if let s = jsTest262Env("WIFFER_TEST262_JOBS"), let n = Int(s), n >= 1 { return n }
    return Int(host_ncpu())
}

/// Tabs and newlines out of a worker-file field (and back).
func jsTest262Escape(_ s: String) -> String {
    var out: [UInt8] = []
    for b in s.utf8 {
        switch b {
        case 0x5C: out += [0x5C, 0x5C]
        case 0x0A: out += [0x5C, 0x6E]
        case 0x09: out += [0x5C, 0x74]
        case 0x0D: out += [0x5C, 0x72]
        default: out.append(b)
        }
    }
    return String(decoding: out, as: UTF8.self)
}

func jsTest262Unescape<S: Sequence>(_ s: S) -> String where S.Element == UInt8 {
    var out: [UInt8] = []
    var esc = false
    for b in s {
        if esc {
            switch b {
            case 0x6E: out.append(0x0A)
            case 0x74: out.append(0x09)
            case 0x72: out.append(0x0D)
            default: out.append(b)
            }
            esc = false
        } else if b == 0x5C {
            esc = true
        } else {
            out.append(b)
        }
    }
    return String(decoding: out, as: UTF8.self)
}

/// A worker: run tests until the shared counter passes the end, appending
/// `index status ms skipReason features message` lines (tab-separated) to
/// `out`, flushed per test so a crash loses only the test in flight.
func jsTest262Work(_ paths: [String], gcStress: Bool, counter: UnsafeMutablePointer<Int>, out: String) {
    guard let f = fopen(out, "wb") else { return }
    defer { fclose(f) }
    let runner = jsTest262HostRunner()
    runner.gcStress = gcStress || jsTest262Env("WIFFER_TEST262_GC") != nil
    while true {
        let i = host_counter_next(counter)
        if i >= paths.count { break }
        let path = paths[i]
        var line: String
        if let src = hostReadFile(path) {
            let meta = jsTest262Meta(src)
            let t0 = hostMillis()
            let r = runner.run(path: path, src: src, meta: meta)
            let ms = hostMillis() - t0
            let status = r.status == .pass ? "p" : (r.status == .fail ? "f" : "s")
            var why = ""
            if r.status == .fail && path.hasPrefix("build/test262/test/intl402/") { why = runner.skipReason(meta, src) ?? "" }
            var tags: [String] = []
            for tag in meta.features where !tags.contains(tag) { tags.append(tag) }
            line = "\(i)\t\(status)\t\(ms)\t\(jsTest262Escape(why))\t\(tags.joined(separator: ","))\t\(jsTest262Escape(r.message))\n"
        } else {
            line = "\(i)\tr\t0\t\t\tcannot read test file\n"
        }
        let bytes = Array(line.utf8)
        _ = bytes.withUnsafeBytes { fwrite($0.baseAddress, 1, bytes.count, f) }
        fflush(f)
    }
}

/// Run `paths` across `jobs` workers; outcomes in the order of `paths`.
func jsTest262RunAll(_ paths: [String], gcStress: Bool, jobs: Int, _ t: Tests) -> [JSTest262Outcome] {
    if paths.isEmpty { return [] }
    guard let counter = host_shared_counter() else {
        t.check(false, "test262 shared counter (mmap)")
        return paths.map { _ in JSTest262Outcome(readable: false, message: "not run: no shared counter") }
    }
    defer { host_shared_counter_free(counter) }
    var outFiles: [String] = []
    var deaths: [Int32] = []
    if jobs <= 1 {
        outFiles.append("build/hosttest/test262-worker-0.txt")
        jsTest262Work(paths, gcStress: gcStress, counter: counter, out: outFiles[0])
    } else {
        var live = 0
        func spawn() -> Bool {
            let out = "build/hosttest/test262-worker-\(outFiles.count).txt"
            outFiles.append(out)
            let pid = host_fork()
            if pid == 0 {
                host_guard_start()   // the parent's watchdog thread isn't forked
                jsTest262Work(paths, gcStress: gcStress, counter: counter, out: out)
                host_exit_now(0)
            }
            if pid < 0 { return false }
            live += 1
            return true
        }
        for _ in 0..<min(jobs, paths.count) where !spawn() { break }
        if live == 0 {
            // No fork: run here rather than not at all.
            outFiles.append("build/hosttest/test262-worker-\(outFiles.count).txt")
            jsTest262Work(paths, gcStress: gcStress, counter: counter, out: outFiles[outFiles.count - 1])
        }
        while live > 0 {
            var code: Int32 = 0
            if host_wait_any(&code) < 0 { break }
            live -= 1
            if code != 0 {
                deaths.append(code)
                if host_counter_load(counter) < paths.count { _ = spawn() }
            }
        }
    }
    var outcomes: [JSTest262Outcome?] = Array(repeating: nil, count: paths.count)
    for file in outFiles {
        guard let bytes = hostReadFile(file) else { continue }
        _ = remove(file)
        for line in bytes.split(separator: 0x0A) {
            let fields = line.split(separator: 0x09, maxSplits: 5, omittingEmptySubsequences: false)
            guard fields.count == 6, let i = Int(String(decoding: fields[0], as: UTF8.self)), i >= 0, i < paths.count else { continue }
            var o = JSTest262Outcome()
            switch fields[1].first {
            case 0x70: o.status = .pass
            case 0x73: o.status = .skip
            case 0x72: o.readable = false
            default: o.status = .fail
            }
            o.milliseconds = Int(String(decoding: fields[2], as: UTF8.self)) ?? 0
            o.skipReason = jsTest262Unescape(fields[3])
            o.features = fields[4].split(separator: 0x2C).map { String(decoding: $0, as: UTF8.self) }
            o.message = jsTest262Unescape(fields[5])
            outcomes[i] = o
        }
    }
    let why = deaths.isEmpty ? "worker died" : "worker died, exit status " + deaths.map { "\($0)" }.joined(separator: "/")
    var result: [JSTest262Outcome] = []
    for (i, o) in outcomes.enumerated() {
        if let o = o { result.append(o); continue }
        t.check(false, "test262 \(paths[i])\(gcStress ? " (gcEveryAllocation)" : ""): \(why) while running it")
        result.append(JSTest262Outcome(readable: true, status: .fail, message: why))
    }
    return result
}

/// Construct the harness's Test262Error so unsupported host hooks are explicit.
func jsTest262NotYet(_ realm: JSRealm, _ phase: String) -> JSThrow {
    do throws(JSThrow) {
        let ctor = try realm.getV(realm.global, realm.heap.key("Test262Error"))
        if realm.heap.isCallable(ctor) {
            let message = realm.heap.newString("not yet: " + phase)
            let root = realm.heap.root(message)
            defer { realm.heap.popRoots(to: root.slot) }
            return realm.throwValue(try realm.construct(ctor, args: [message]))
        }
    } catch { return error }
    // Raw tests have no harness constructor.
    let value = realm.makeError(.error, "not yet: " + phase)
    let root = realm.heap.root(value)
    realm.defineValue(value, "name", realm.heap.newString("Test262Error"), [.writable, .configurable])
    let thrown = realm.throwValue(value)
    realm.heap.popRoots(to: root.slot)
    return thrown
}

/// Runner regressions independent of the fetched corpus.
func jsTest262RunnerSelfTests(_ t: Tests) {
    t.section("test262 runner selftests")
    let runner = jsTest262HostRunner()
    func check(_ name: String, _ source: String, _ pass: Bool = true) {
        let bytes = Array(source.utf8)
        let result = runner.run(path: "build/hosttest/test262-runner-selftest.js", src: bytes, meta: jsTest262Meta(bytes))
        t.check((result.status == .pass) == pass, "test262 runner " + name, result.message)
    }
    for separator in ["\r", "\r\n", "\n"] {
        let header = ["/*---", "includes: [nativeFunctionMatcher.js]", "negative:", "  phase: runtime", "  type: TypeError", "---*/"].joined(separator: separator)
        let meta = jsTest262Meta(Array(header.utf8))
        t.check(meta.includes == ["nativeFunctionMatcher.js"] && meta.negativePhase == "runtime" && meta.negativeType == "TypeError", "test262 metadata line terminators")
    }
    check("CR metadata includes harness", "/*---\rincludes: [nativeFunctionMatcher.js]\r---*/\rassertToStringOrNativeFunction(function f(){}, 'function f(){}');")
    check("raw has no harness or strict prefix", "/*---\nflags: [raw]\n---*/\nif (typeof assert !== 'undefined' || (function(){return this})() === undefined) throw 1;")
    // The fixture is intentionally invalid module syntax: import() must reject
    // with SyntaxError from the compiler, rather than a missing-loader error.
    _ = hostWriteFile("build/hosttest/test262-runner-bad_FIXTURE.js", Array("export const = ;".utf8))
    check("script dynamic import syntax error", "/*---\nflags: [async, raw]\n---*/\nimport('./test262-runner-bad_FIXTURE.js').then(function(){print('Test262:AsyncTestFailure')}, function(e){print(e instanceof SyntaxError ? 'Test262:AsyncTestComplete' : 'Test262:AsyncTestFailure')});")
    check("resolution does not execute", "/*---\nflags: [module, raw]\nnegative:\n  phase: resolution\n  type: SyntaxError\n---*/\nthrow new SyntaxError('runtime must not satisfy resolution');", false)
    _ = hostWriteFile("build/hosttest/test262-runner-good_FIXTURE.js", Array("export const value = 42;".utf8))
    check("script dynamic import", "/*---\nflags: [async, raw]\n---*/\nimport('./test262-runner-good_FIXTURE.js').then(function(m){print(m.value === 42 ? 'Test262:AsyncTestComplete' : 'Test262:AsyncTestFailure')}, function(){print('Test262:AsyncTestFailure')});")
    check("eval dynamic import", "/*---\nflags: [async, raw]\n---*/\neval(\"import('./test262-runner-good_FIXTURE.js').then(function(m){print(m.value === 42 ? 'Test262:AsyncTestComplete' : 'Test262:AsyncTestFailure')})\");")
    check("missing export resolution", "/*---\nflags: [module, raw]\nnegative:\n  phase: resolution\n  type: SyntaxError\n---*/\nimport {missing} from './test262-runner-good_FIXTURE.js'; throw 1;")
    check("parse negative", "/*---\nflags: [raw]\nnegative:\n  phase: parse\n  type: SyntaxError\n---*/\nvar = ;")
    check("parse negative cannot match runtime", "/*---\nflags: [raw]\nnegative:\n  phase: parse\n  type: SyntaxError\n---*/\nthrow new SyntaxError();", false)
    check("runtime negative cannot match parse", "/*---\nflags: [raw]\nnegative:\n  phase: runtime\n  type: SyntaxError\n---*/\nvar = ;", false)
    check("error message cannot spoof type", "/*---\nflags: [raw]\nnegative:\n  phase: runtime\n  type: SyntaxError\n---*/\nthrow new TypeError('SyntaxError');", false)
    check("non-deterministic still fails", "/*---\nflags: [raw, non-deterministic]\n---*/\nthrow 1;", false)
    check("host clock advances", "/*---\nflags: [raw]\n---*/\nvar before = Date.now(); while(Date.now() === before) {}")
    check("CanBlock false", "/*---\nflags: [raw, CanBlockIsFalse]\n---*/")
    t.check(!runner.canBlock, "test262 main host agent cannot block")
    check("CanBlock true", "/*---\nflags: [raw, CanBlockIsTrue]\n---*/")
    t.check(runner.canBlock, "test262 blocking host agent selected")
    // T9: one worker waits on a SharedArrayBuffer, the main agent notifies it.
    check("agent wait and notify", "/*---\nflags: [raw, CanBlockIsTrue]\n---*/\nvar sab = new SharedArrayBuffer(8), ia = new Int32Array(sab);\n$262.agent.start('$262.agent.receiveBroadcast(function (sab) { var ia = new Int32Array(sab); Atomics.add(ia, 1, 1); $262.agent.report(Atomics.wait(ia, 0, 0, 10000)); $262.agent.leaving(); });');\n$262.agent.broadcast(sab);\nwhile (Atomics.load(ia, 1) !== 1) {}\nwhile (Atomics.notify(ia, 0, 1) === 0) $262.agent.sleep(1);\nvar r; while ((r = $262.agent.getReport()) === null) $262.agent.sleep(1);\nif (r !== 'ok') throw new Error(r);")
    check("agent timeout and waitAsync", "/*---\nflags: [raw, CanBlockIsFalse]\n---*/\nvar sab = new SharedArrayBuffer(8), ia = new Int32Array(sab);\n$262.agent.start('$262.agent.receiveBroadcast(async function (sab) { var ia = new Int32Array(sab); $262.agent.report(Atomics.wait(ia, 0, 0, 10)); Atomics.add(ia, 1, 1); $262.agent.report(await Atomics.waitAsync(ia, 0, 0).value); });');\n$262.agent.broadcast(sab);\nvar r; while ((r = $262.agent.getReport()) === null) $262.agent.sleep(1);\nif (r !== 'timed-out') throw new Error(r);\nwhile (Atomics.load(ia, 1) !== 1) {}\nwhile (Atomics.notify(ia, 0) === 0) $262.agent.sleep(1);\nwhile ((r = $262.agent.getReport()) === null) $262.agent.sleep(1);\nif (r !== 'ok') throw new Error(r);\ntry { Atomics.wait(ia, 0, 0, 0); throw 1; } catch (e) { if (!(e instanceof TypeError)) throw e; }")
    let hookSource = Array("/*---\nflags: [raw]\n---*/\nvar r = $262.createRealm(); if (r.global === globalThis || r.evalScript('this') !== r.global || r.global.Array === Array || !(r.evalScript('[]') instanceof r.global.Array) || r.createRealm().global === r.global) throw 2;".utf8)
    let hookResult = runner.runVariant(jsTest262Meta(hookSource), hookSource, strict: false, path: "<host hooks>")
    t.check(hookResult.status == .pass, "test262 createRealm and future hooks", hookResult.message)
    var slow = JSTest262Meta()
    slow.includes = ["regExpUtils.js"]
    t.check(runner.skipReason(slow, []) == nil, "test262 code point sweeps run without a skip")
    t.check(jsTest262Meta(Array("/*---\nflags: [CanBlockIsFalse, non-deterministic]\n---*/".utf8)).flags == ["CanBlockIsFalse", "non-deterministic"], "test262 host flags preserved")
}
