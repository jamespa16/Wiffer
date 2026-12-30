// The FileCheck in silopt_filecheck.swift, tested by itself.

func stTestFileCheck(_ t: Tests) {
    t.section("FileCheck")
    func run(_ checks: String, _ output: String, _ configure: (inout StFileCheck.Options) -> Void = { _ in }) -> String {
        var o = StFileCheck.Options()
        configure(&o)
        return StFileCheck(Array(checks.utf8), o).run(Array(output.utf8)) ?? "ok"
    }
    func good(_ checks: String, _ output: String, _ label: String, _ configure: (inout StFileCheck.Options) -> Void = { _ in }) {
        t.equal(run(checks, output, configure), "ok", label)
    }
    func bad(_ checks: String, _ output: String, _ label: String, _ why: String, _ configure: (inout StFileCheck.Options) -> Void = { _ in }) {
        let r = run(checks, output, configure)
        t.check(r != "ok" && soptContains(r, why), label, r)
    }
    good("// CHECK: b\n// CHECK: d", "a\nb\nc\nd\n", "in order")
    bad("// CHECK: d\n// CHECK: b", "a\nb\nc\nd\n", "not in order", "not found")
    good("// CHECK:   a  b", "a \t b", "blanks")
    bad("no directives", "a", "no checks", "no check lines")
    bad("// CHECK: a", "", "no output", "empty")
    good("// CHECK-NOT: a", "", "no output allowed") { $0.allowEmpty = true }
    good("XCHECK: z\nMY-CHECK: z\n// CHECK: a", "a", "a prefix is a whole word")
    good("// CHECK: a\n// OTHER: q\n// FOO: b", "a\nb", "several prefixes") { $0.prefixes = ["CHECK", "FOO"] }

    good("// CHECK: a\n// CHECK-NEXT: b", "a\nb", "next")
    bad("// CHECK: a\n// CHECK-NEXT: b", "a\nx\nb", "next but one", "next line")
    bad("// CHECK: a\n// CHECK-NEXT: b", "a b\nb", "next finds the same line first", "same line")
    good("// CHECK: a\n// CHECK-SAME: b", "a x b", "same")
    bad("// CHECK: a\n// CHECK-SAME: b", "a\nb", "same on another line", "not on the same")
    good("// CHECK: a\n// CHECK-EMPTY:\n// CHECK-NEXT: b", "a\n\nb", "empty")
    bad("// CHECK: a\n// CHECK-EMPTY:", "a\nb", "not empty", "not empty")
    good("// CHECK-COUNT-3: x\n// CHECK-NOT: x", "x\nx x", "count")
    bad("// CHECK-COUNT-3: x", "x\nx", "count too few", "not found")

    good("// CHECK: a\n// CHECK-NOT: b\n// CHECK: c", "b\na\nc\nb", "not, between")
    bad("// CHECK: a\n// CHECK-NOT: b\n// CHECK: c", "a\nb\nc", "not, found", "must not")
    bad("// CHECK: a\n// CHECK-NOT: b", "a\nc\nb", "not, to the end", "must not")
    bad("// CHECK: a", "a\nwarning", "implicit not", "must not") { $0.implicitNot = ["warning"] }

    good("// CHECK-DAG: b\n// CHECK-DAG: a\n// CHECK: c", "a\nb\nc", "dag")
    bad("// CHECK-DAG: a\n// CHECK-DAG: a", "a\nb", "dag matches don't overlap", "not found")
    bad("// CHECK-DAG: c\n// CHECK: a", "a\nc", "after a dag", "not found")

    good("// CHECK-LABEL: f\n// CHECK: x\n// CHECK-LABEL: g\n// CHECK: x", "f\nx\ng\nx", "labels")
    bad("// CHECK-LABEL: f\n// CHECK: y\n// CHECK-LABEL: g", "f\nx\ng\ny", "a label ends the search", "not found")
    bad("// CHECK-LABEL: f\n// CHECK-NOT: x\n// CHECK-LABEL: g", "f\nx\ng", "not, up to a label", "must not")
    good("// CHECK-LABEL: f\n// CHECK-NOT: x\n// CHECK-LABEL: g", "f\ng\nx", "not, after a label")

    good("// CHECK: %{{[0-9]+}} = {{a|ab}}c", "%12 = abc", "regular expressions")
    good("// CHECK: x{{(foo|bar)*}}y{{$}}", "xfoobary", "groups")
    bad("// CHECK: {{^}}b", "ab", "anchors", "not found")
    good("// CHECK: {{a{2,3}}}b", "caaab", "repeat")
    good("// CHECK: {{[]a]+}} {{[^b-d]}} {{[[:alnum:]_]+}}", "a]a e x_1", "brackets")
    good("// CHECK: a{{.*}}b\n// CHECK-NOT: b", "a b b b", "the longest match")
    good("// CHECK: a{{x|xy}}\n// CHECK-NOT: y", "axy", "the longest alternative")
    good("// CHECK: [[A:%[0-9]+]] = f\n// CHECK: g [[A]],", "%3 = f\ng %2, g %3,", "variables")
    bad("// CHECK: [[A:%[0-9]+]] = f\n// CHECK: g [[A]],", "%3 = f\ng %2,", "a variable's value", "not found")
    good("// CHECK: [[A:.]] + [[A]]", "a + b + b", "a variable on its own line")
    good("// CHECK: [[A:a]]\n// CHECK: [[A:b]]\n// CHECK: [[A]]!", "a b b!", "a variable set again")
    bad("// CHECK: [[UNKNOWN]]", "UNKNOWN", "an unknown variable", "not found")
    good("// CHECK: bb[[#N:]], [[#]], [[#N+1]]", "bb7, 99, 8", "numbers from the same line are not used") { $0.defines = [("#N", "7")] }
    good("// CHECK: a.b(c)*[0] {{x}}", "a.b(c)*[0] x", "text is no expression")
    bad("// CHECK: a.b", "axb", "a dot is a dot", "not found")
    good("// CHECK: {{.*}}[[X:[a-z]+]]{{.*}}", String(repeating: "ab ", count: 2000), "long lines")
    good("// CHECK: foo", " foo ", "full lines") { $0.matchFullLines = true }
    bad("// CHECK: foo", "foo x", "not the full line", "not found") { $0.matchFullLines = true }
    t.check(StRegex([.regex(Array("(a".utf8))]) == nil && StRegex([.regex(Array("*".utf8))]) == nil, "wrong expressions")
    t.check(StRegex([.regex(Array(String(repeating: "(", count: 5000).utf8))]) == nil, "deep expressions")
}
