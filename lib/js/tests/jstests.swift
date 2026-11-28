// Host tests for lib/js. Each part of the engine has its own test file;
// this is the single entry point hosttest.sh calls.

func libTests(_ t: Tests) {
    // WIFFER_JS_BENCH=1: only the benchmarks, at full scale (jsbench_tests.swift).
    if jsTest262Env("WIFFER_JS_BENCH") != nil { jsBenchTests(t); return }
    // WIFFER_TEST262_ONLY=1: only the test262 run (for working on one area).
    if jsTest262Env("WIFFER_TEST262_ONLY") != nil { jsTest262RunTests(t); return }
    jsParserTests(t)
    jsCoreTests(t)
    jsDateTests(t)
    jsRegExpTests(t)
    jsVMTests(t)
    jsVM2Tests(t)
    jsBuiltins2Tests(t)
    jsBuiltins1Tests(t)
    jsEmbedTests(t)
    jsHostTests(t)
    jsBuiltins3Tests(t)
    jsBuiltins4Tests(t)
    jsBenchTests(t)
    jsPerf9JTests(t)
    jsFuzz9JTests(t)
    jsTemporalTests(t)
    jsSharedMemoryTests(t)
    jsTailCallTests(t)
    jsT12Tests(t)
    jsIntlT12Tests(t)
    jsIntlDTFTests(t)   // T12 Intl part 2a
    jsIntlT12bTests(t)   // T12 Intl part 2b
    jsTest262RunTests(t)
}
