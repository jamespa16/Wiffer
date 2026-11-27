// The test262 execution runner's skip lists (Phase 9D), in one place.
// A skipped test is not counted as a failure, so keep these honest: when a
// phase lands a feature, delete its tag here, run `./run.sh --test262`, and
// raise the floors (see jstest262_run.swift).

/// `features:` tags whose tests are skipped.
let jsTest262RunSkipFeatures: [String] = [
    // Planned in JS_ROADMAP: T9 agents/shared memory, T11 Temporal,
    // T12 host hooks/decorators and T10 proper tail calls.
    "Atomics", "SharedArrayBuffer", "Atomics.waitAsync", "Atomics.pause",
    "Temporal", "IsHTMLDDA", "tail-call-optimization",
    "decorators",
    // host-gc-required: only test/staging (ungated) uses it at the pinned
    // commit; 14 of its 15 tests pass, sm/regress/regress-1507322-deep-weakmap
    // times out (GC cost of a deep WeakMap chain, not a realm issue).
    "host-gc-required", "Intl", "Intl.Locale", "Intl-enumeration", "intl-normative-optional",
    "canonical-tz",
    // Not implemented yet: delete the tag when the phase lands.
]

/// Source substrings that need a `$262` feature the embedding API cannot
/// give yet; the test is skipped with that reason. (`$262.agent` needs
/// threads.)
let jsTest262RunSkipSource: [(needle: String, reason: String)] = [
    ("$262.agent", "$262.agent"),
    ("$262.IsHTMLDDA", "IsHTMLDDA"),
]

// Unicode sweeps are not skipped or given blanket budget overrides: measured
// full-range buildString takes 85ms, property matching about 7ms per sweep
// under -Osize (2026-11-25); both fit the normal 4s variant budget.
